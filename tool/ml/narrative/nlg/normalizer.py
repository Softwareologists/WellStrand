"""Stage 1: Observation & vital normalization.

Pure Python with zero ML dependencies, mirroring WellStrand's `ReportFacts` /
`VisitFacts` normalization layer. Content determination lives in `content_planner.py`.
"""

from __future__ import annotations

import re
from dataclasses import replace
from datetime import date, datetime
from typing import Any

from narrative.clinical_rules import (
    classify_result_triage_detail,
    compare_value_to_range,
    from_canonical_value,
    is_hdl,
    is_value_in_range,
    normalize_unit,
    parse_numeric_bound,
    parse_reference_range_raw,
    resolve_clinical_polarity,
    to_canonical_value,
)
from narrative.nlg.cause_registry import (
    MedlinePlusIndex,
    load_medlineplus_index,
    resolve_candidate_causes,
    resolve_cbc_lineage,
)
from narrative.nlg.schema import (
    AroundContextItem,
    BoundKind,
    ChangeDirection,
    ClinicalPolarity,
    Direction,
    HomeMetricChange,
    HomeMetricKind,
    HomeMetricPolarity,
    InRangeTrend,
    NonActionableReason,
    NormalizedObservation,
    ObservationSourceKind,
    ParsedRange,
    RangeKind,
    Severity,
    TrajectoryKind,
)

_FIRST_NUM_RE = re.compile(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?")
_BP_PAIR_RE = re.compile(r"(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)")
_PERIOD_SPLIT_RE = re.compile(r"\s*(?:–|—|\bto\b|\s-\s)\s*", re.IGNORECASE)
_PERIOD_YEAR_DASH_RE = re.compile(r"(?<=\d{4})\s*-\s*")

_HBA1C_CODES: frozenset[str] = frozenset({"4548-4", "17856-6"})
_BLOOD_GLUCOSE_CODES: frozenset[str] = frozenset({"2345-7", "2339-0", "1558-6", "41653-7"})

_MONTH_MAP = {
    "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
    "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6,
    "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
    "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
}


def parse_fact_date(raw: str) -> date | None:
    t = raw.strip().replace(",", "")
    if not t:
        return None
    try:
        return datetime.strptime(t, "%Y-%m-%d").date()
    except ValueError:
        pass
    m = re.match(r"^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$", t)
    if m and m.group(2).lower() in _MONTH_MAP:
        try:
            return date(int(m.group(3)), _MONTH_MAP[m.group(2).lower()], int(m.group(1)))
        except ValueError:
            return None
    m = re.match(r"^([A-Za-z]+)\s+(\d{1,2})\s+(\d{4})$", t)
    if m and m.group(1).lower() in _MONTH_MAP:
        try:
            return date(int(m.group(3)), _MONTH_MAP[m.group(1).lower()], int(m.group(2)))
        except ValueError:
            return None
    return None


def parse_period_end_date(period: Any) -> date | None:
    """Parse the end date of a visit period dict or range string as fallback for `today`."""
    if isinstance(period, dict):
        end_raw = period.get("end")
        return parse_fact_date(str(end_raw)) if end_raw else None
    if not isinstance(period, str):
        return None
    text = period.strip()
    if not text:
        return None
    direct = parse_fact_date(text)
    if direct is not None:
        return direct
    parts = [p.strip() for p in _PERIOD_SPLIT_RE.split(text) if p.strip()]
    if len(parts) >= 2:
        parsed = parse_fact_date(parts[-1])
        if parsed is not None:
            return parsed
    parts = [p.strip() for p in _PERIOD_YEAR_DASH_RE.split(text) if p.strip()]
    if len(parts) >= 2:
        return parse_fact_date(parts[-1])
    return None


def _extract_float(raw: str) -> float | None:
    m = _FIRST_NUM_RE.search(raw)
    if not m:
        return None
    try:
        return float(m.group(0).replace(",", ""))
    except ValueError:
        return None


def metric_dedup_key(raw_name: str) -> str:
    n = raw_name.strip().lower()
    if "step" in n:
        return "steps"
    if "sleep" in n:
        return "sleep"
    if "weight" in n:
        return "weight"
    if "resting heart" in n or n == "heart rate":
        return "rhr"
    if "exercise" in n:
        return "exercise"
    if "diastolic" in n:
        return "diastolic_bp"
    if "blood pressure" in n or "systolic" in n or re.search(r"\bbp\b", n):
        return "bp"
    return n


def context_key(raw_label: str) -> str:
    n = raw_label.strip().lower()
    if "cycle day" in n or n == "cycle":
        return "cycle_day"
    if "rhr" in n:
        return "rhr"
    key = metric_dedup_key(raw_label)
    return "bp" if key == "diastolic_bp" else key


def is_abnormal_vital(item: AroundContextItem) -> bool:
    """Conservative vital thresholds shared across report context and visit vitals."""
    key = metric_dedup_key(item.label)
    val = item.value.strip()
    if not val:
        return False
    if key in {"bp", "diastolic_bp"}:
        m_pair = _BP_PAIR_RE.search(val)
        if m_pair:
            sys_v, dia_v = float(m_pair.group(1)), float(m_pair.group(2))
            return sys_v >= 140.0 or dia_v >= 90.0 or sys_v < 90.0 or dia_v < 60.0
        num = _extract_float(val)
        if num is None:
            return False
        if key == "diastolic_bp":
            return num >= 90.0 or num < 60.0
        return num >= 140.0 or num < 90.0
    num = _extract_float(val)
    if num is None:
        return False
    if key == "rhr":
        return num >= 100.0 or num < 50.0
    if key == "sleep":
        hrs = num / 60.0 if "min" in val.lower() else num
        return hrs < 6.0 or hrs > 10.0
    if key == "steps":
        return num < 3000.0
    return False


def _sleep_to_hours(value: float, unit: str, raw_text: str) -> float:
    u = (unit or raw_text).strip().lower()
    if "min" in u:
        return value / 60.0
    return value


def _direction_from_delta(delta: float) -> ChangeDirection:
    if delta > 0:
        return ChangeDirection.UP
    if delta < 0:
        return ChangeDirection.DOWN
    return ChangeDirection.SAME


_HOME_METRIC_KIND_MAP: dict[str, HomeMetricKind] = {
    "bp": HomeMetricKind.BLOOD_PRESSURE,
    "diastolic_bp": HomeMetricKind.DIASTOLIC_BP,
    "rhr": HomeMetricKind.RESTING_HR,
    "weight": HomeMetricKind.WEIGHT,
    "sleep": HomeMetricKind.SLEEP,
    "steps": HomeMetricKind.STEPS,
    "exercise": HomeMetricKind.EXERCISE,
}


def resolve_home_metric_kind(raw_name: str) -> HomeMetricKind:
    return _HOME_METRIC_KIND_MAP.get(metric_dedup_key(raw_name), HomeMetricKind.OTHER)


def parse_reference_range(range_text: str) -> ParsedRange:
    kind_s, low, high, inclusive, unit = parse_reference_range_raw(range_text)
    return ParsedRange(
        kind=RangeKind(kind_s),
        low=low,
        high=high,
        inclusive=inclusive,
        unit=unit,
    )


def compute_trajectory(
    *,
    severity: Severity,
    direction: Direction,
    change_direction: ChangeDirection,
    previous_value: str | None,
    previous_was_out_of_range: bool,
    improved_to_normal: bool,
    value: str,
    unit: str,
    previous_unit: str,
    is_qualitative: bool,
) -> TrajectoryKind:
    if severity == Severity.NORMAL:
        return TrajectoryKind.IMPROVED_TO_NORMAL if improved_to_normal else TrajectoryKind.NONE
    if severity not in {Severity.CRITICAL, Severity.OUTSIDE}:
        return TrajectoryKind.NONE
    if previous_value is None:
        return TrajectoryKind.NEWLY_ABNORMAL
    if is_qualitative:
        return (
            TrajectoryKind.NEWLY_ABNORMAL
            if previous_value.strip().lower() != value.strip().lower()
            else TrajectoryKind.PERSISTENT
        )
    same_unit = not previous_unit or not unit or normalize_unit(previous_unit) == normalize_unit(unit)
    same_val = (same_unit and previous_value.strip() == value.strip()) or (
        change_direction == ChangeDirection.SAME
    )
    if same_val and previous_was_out_of_range:
        return TrajectoryKind.PERSISTENT
    aligned = (
        (direction == Direction.HIGH and change_direction == ChangeDirection.UP)
        or (direction == Direction.LOW and change_direction == ChangeDirection.DOWN)
    )
    if aligned:
        return TrajectoryKind.WORSENING
    partial_improve = (
        (direction == Direction.HIGH and change_direction == ChangeDirection.DOWN)
        or (direction == Direction.LOW and change_direction == ChangeDirection.UP)
    )
    if partial_improve and (severity == Severity.CRITICAL or previous_was_out_of_range):
        return TrajectoryKind.PARTIAL_IMPROVEMENT
    if previous_was_out_of_range:
        return TrajectoryKind.PERSISTENT
    return TrajectoryKind.NEWLY_ABNORMAL


def normalize_in_range_trend(raw: dict[str, Any]) -> InRangeTrend:
    """Stage 1: normalize an in-range trend with parsed range and clinical polarity."""
    trend = InRangeTrend.from_dict(raw)
    code = trend.canonical_code.strip()
    name_l = trend.test.strip().lower()
    return replace(
        trend,
        parsed_range=parse_reference_range(trend.range_text),
        polarity=ClinicalPolarity(resolve_clinical_polarity(code, name_l)),
    )


def normalize_home_metric(item: HomeMetricChange) -> HomeMetricChange:
    """Stage 1: classify home metric direction, polarity, salience, and acuity tier."""
    key = metric_dedup_key(item.metric)
    metric_kind = _HOME_METRIC_KIND_MAP.get(key, HomeMetricKind.OTHER)
    item = replace(item, metric_kind=metric_kind)
    high_acuity = key in {"bp", "diastolic_bp", "weight", "rhr"}

    if key == "bp" and ("/" in item.current_average or "/" in item.previous_average):
        m_curr = _BP_PAIR_RE.search(item.current_average)
        if m_curr is None:
            return replace(item, is_high_acuity_vital=high_acuity)
        c_sys, c_dia = float(m_curr.group(1)), float(m_curr.group(2))
        m_prev = _BP_PAIR_RE.search(item.previous_average)
        if m_prev is not None:
            p_sys, p_dia = float(m_prev.group(1)), float(m_prev.group(2))
            d_sys = c_sys - p_sys
            d_dia = c_dia - p_dia
            if (d_sys > 0 and d_dia < 0) or (d_sys < 0 and d_dia > 0):
                chg_dir = ChangeDirection.SAME
            else:
                chg_dir = _direction_from_delta(d_sys if d_sys != 0 else d_dia)
            steep_sys_drop = (p_sys < 140.0 and d_sys <= -20.0) or (d_sys <= -15.0 and c_sys < 100.0)
            steep_dia_drop = (p_dia < 90.0 and d_dia <= -15.0) or (d_dia <= -10.0 and c_dia < 70.0)
            if (
                c_sys >= 140.0 or c_dia >= 90.0
                or c_sys < 90.0 or c_dia < 60.0
                or d_sys >= 15.0 or d_dia >= 10.0
                or steep_sys_drop or steep_dia_drop
            ):
                return replace(
                    item,
                    polarity=HomeMetricPolarity.ADVERSE,
                    is_clinically_salient=True,
                    direction=chg_dir,
                    is_high_acuity_vital=high_acuity,
                )
            was_elevated = p_sys >= 140.0 or p_dia >= 90.0
            improved_any = (p_sys >= 140.0 and d_sys < 0) or (p_dia >= 90.0 and d_dia < 0)
            if was_elevated and improved_any and d_sys <= 0 and d_dia <= 0:
                return replace(
                    item,
                    polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT,
                    is_clinically_salient=False,
                    direction=chg_dir,
                    is_high_acuity_vital=high_acuity,
                )
            return replace(item, direction=chg_dir, is_high_acuity_vital=high_acuity)
        if c_sys >= 140.0 or c_dia >= 90.0 or c_sys < 90.0 or c_dia < 60.0:
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=True,
                is_high_acuity_vital=high_acuity,
            )
        return replace(item, is_high_acuity_vital=high_acuity)

    prev = _extract_float(item.previous_average)
    curr = _extract_float(item.current_average)
    if prev is None or curr is None:
        return replace(item, is_high_acuity_vital=high_acuity)

    delta = curr - prev
    chg_dir = _direction_from_delta(delta)
    rel = abs(delta) / abs(prev) if prev > 0 else 0.0

    if key in {"steps", "exercise"}:
        if delta > 0:
            return replace(
                item,
                polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT,
                is_clinically_salient=False,
                direction=chg_dir,
                is_high_acuity_vital=False,
            )
        if delta < 0:
            salient = rel >= 0.25 or (key == "steps" and curr < 3000.0)
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=salient,
                direction=chg_dir,
                is_high_acuity_vital=False,
            )
        return replace(item, direction=chg_dir, is_high_acuity_vital=False)

    if key == "sleep":
        prev_hrs = _sleep_to_hours(prev, item.unit, item.previous_average)
        curr_hrs = _sleep_to_hours(curr, item.unit, item.current_average)
        d_hrs = curr_hrs - prev_hrs
        if d_hrs > 0:
            if curr_hrs <= 10.0:
                return replace(
                    item,
                    polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT,
                    is_clinically_salient=False,
                    direction=chg_dir,
                    is_high_acuity_vital=False,
                )
            if d_hrs >= 1.0:
                return replace(
                    item,
                    polarity=HomeMetricPolarity.ADVERSE,
                    is_clinically_salient=True,
                    direction=chg_dir,
                    is_high_acuity_vital=False,
                )
            return replace(item, direction=chg_dir, is_high_acuity_vital=False)
        if d_hrs < 0:
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=(curr_hrs < 6.0 or abs(d_hrs) >= 1.0),
                direction=chg_dir,
                is_high_acuity_vital=False,
            )
        return replace(item, direction=chg_dir, is_high_acuity_vital=False)

    if key == "diastolic_bp":
        steep_drop = (prev < 90.0 and delta <= -15.0) or (prev < 90.0 and delta <= -10.0 and curr < 70.0)
        if curr >= 90.0 or delta >= 10.0 or curr < 60.0 or steep_drop:
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=True,
                direction=chg_dir,
                is_high_acuity_vital=True,
            )
        if prev >= 90.0 and delta < 0 and curr >= 60.0:
            return replace(
                item,
                polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT,
                is_clinically_salient=False,
                direction=chg_dir,
                is_high_acuity_vital=True,
            )
        return replace(item, direction=chg_dir, is_high_acuity_vital=True)

    if key == "bp":
        steep_drop = (prev < 140.0 and delta <= -20.0) or (prev < 140.0 and delta <= -15.0 and curr < 100.0)
        if curr >= 140.0 or delta >= 15.0 or curr < 90.0 or steep_drop:
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=True,
                direction=chg_dir,
                is_high_acuity_vital=True,
            )
        if prev >= 140.0 and delta < 0 and curr >= 90.0:
            return replace(
                item,
                polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT,
                is_clinically_salient=False,
                direction=chg_dir,
                is_high_acuity_vital=True,
            )
        return replace(item, direction=chg_dir, is_high_acuity_vital=True)

    if key == "rhr":
        steep_drop = prev < 90.0 and delta <= -10.0 and curr < 60.0
        if delta >= 10.0 or curr >= 100.0 or curr < 50.0 or steep_drop:
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=True,
                direction=chg_dir,
                is_high_acuity_vital=True,
            )
        if prev >= 90.0 and delta < 0 and curr >= 50.0:
            return replace(
                item,
                polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT,
                is_clinically_salient=False,
                direction=chg_dir,
                is_high_acuity_vital=True,
            )
        return replace(item, direction=chg_dir, is_high_acuity_vital=True)

    if key == "weight" and rel >= 0.05:
        polarity = HomeMetricPolarity.ADVERSE if delta > 0 else HomeMetricPolarity.NEUTRAL
        return replace(
            item,
            polarity=polarity,
            is_clinically_salient=True,
            direction=chg_dir,
            is_high_acuity_vital=True,
        )

    return replace(item, direction=chg_dir, is_high_acuity_vital=high_acuity)


def _bound_interval(val: float, kind: BoundKind | str) -> tuple[float, bool, float, bool]:
    """Map a parsed bound to (lo, lo_inc, hi, hi_inc) over [-inf, +inf]."""
    inf = float("inf")
    if kind == "lt":
        return (-inf, False, val, False)
    if kind == "lte":
        return (-inf, False, val, True)
    if kind == "gt":
        return (val, False, inf, False)
    if kind == "gte":
        return (val, True, inf, False)
    return (val, True, val, True)


def _compare_bounds(pv: float, p_kind: BoundKind | str, cv: float, c_kind: BoundKind | str) -> int | None:
    """Return 1 if curr > prev guaranteed, -1 if curr < prev guaranteed, else None."""
    p_lo, p_lo_inc, p_hi, p_hi_inc = _bound_interval(pv, p_kind)
    c_lo, c_lo_inc, c_hi, c_hi_inc = _bound_interval(cv, c_kind)
    if c_lo > p_hi or (c_lo == p_hi and (not c_lo_inc or not p_hi_inc)):
        return 1
    if c_hi < p_lo or (c_hi == p_lo and (not c_hi_inc or not p_lo_inc)):
        return -1
    return None


def are_units_canonically_comparable(
    canonical_code: str,
    name_lower: str,
    prev_val: float,
    prev_unit: str,
    curr_val: float,
    curr_unit: str,
) -> tuple[float, float, bool]:
    """Return (prev_canonical, curr_canonical, comparable)."""
    if not prev_unit and not curr_unit:
        return prev_val, curr_val, True
    if not prev_unit or not curr_unit:
        return prev_val, curr_val, False
    if normalize_unit(prev_unit) == normalize_unit(curr_unit):
        return prev_val, curr_val, True
    p_c, p_ok = to_canonical_value(canonical_code, name_lower, prev_val, prev_unit.lower())
    c_c, c_ok = to_canonical_value(canonical_code, name_lower, curr_val, curr_unit.lower())
    if p_ok and c_ok:
        return p_c, c_c, True
    return prev_val, curr_val, False


_are_units_canonically_comparable = are_units_canonically_comparable


def _assess_previous_triage(
    prev: dict[str, Any] | None,
    range_text: str,
    current_unit: str,
    *,
    previous_unit: str | None = None,
    test_name: str = "",
    canonical_code: str = "",
) -> tuple[bool, Severity, str]:
    """Return (was_actionable_oor, previous_severity, previous_date)."""
    if not isinstance(prev, dict):
        return False, Severity.UNKNOWN, ""
    prev_status = str(prev.get("status", "unknown")).strip().lower()
    prev_date = str(prev.get("date", "")).strip()
    raw_prev_unit = str(prev.get("unit", "")).strip() if previous_unit is None else previous_unit
    effective_unit = raw_prev_unit
    same_unit = (
        normalize_unit(raw_prev_unit) == normalize_unit(current_unit)
        if (raw_prev_unit or current_unit)
        else True
    )
    prev_range = str(prev.get("range", "")).strip()
    if not prev_range and range_text:
        if same_unit:
            prev_range = range_text
        elif raw_prev_unit and current_unit:
            # Convert previous reading into current unit if both convert canonically.
            pv_num, pv_kind = parse_numeric_bound(prev.get("value"))
            if pv_num is not None:
                name_l = test_name.strip().lower()
                p_c, p_ok = to_canonical_value(canonical_code, name_l, pv_num, raw_prev_unit.lower())
                if p_ok:
                    prev_probe_val, c_ok = from_canonical_value(canonical_code, name_l, p_c, current_unit.lower())
                else:
                    prev_probe_val, c_ok = pv_num, False
                if p_ok and c_ok:
                    prefix = {"lt": "<", "lte": "<=", "gt": ">", "gte": ">="}.get(pv_kind, "")
                    prev_probe: dict[str, Any] = {
                        "test": test_name,
                        "canonicalCode": canonical_code,
                        "value": f"{prefix}{prev_probe_val}",
                        "unit": current_unit,
                        "range": range_text,
                        "status": prev_status or "unknown",
                    }
                    prev_tier, _ = classify_result_triage_detail(prev_probe)
                    prev_sev = _triage_to_severity(prev_tier)
                    return prev_tier in {"critical", "actionable"}, prev_sev, prev_date

    prev_probe = {
        "test": test_name,
        "canonicalCode": canonical_code,
        "value": prev.get("value", ""),
        "unit": effective_unit,
        "range": prev_range,
        "status": prev_status or "unknown",
    }
    prev_tier, _ = classify_result_triage_detail(prev_probe)
    prev_sev = _triage_to_severity(prev_tier)
    return prev_tier in {"critical", "actionable"}, prev_sev, prev_date


def _triage_to_severity(tier: str) -> Severity:
    if tier == "critical":
        return Severity.CRITICAL
    if tier == "actionable":
        return Severity.OUTSIDE
    if tier == "non_actionable_side":
        return Severity.NON_ACTIONABLE
    if tier == "normal":
        return Severity.NORMAL
    return Severity.UNKNOWN


def _resolve_non_actionable_reason(
    severity: Severity,
    canonical_code: str,
    name_lower: str,
    direction: Direction,
    status: str,
) -> NonActionableReason:
    if severity != Severity.NON_ACTIONABLE:
        return NonActionableReason.NONE
    s = status.strip().lower()
    if is_hdl(canonical_code, name_lower) and (direction == Direction.HIGH or s == "high"):
        return NonActionableReason.PROTECTIVE_HIGH_HDL
    is_creat = (
        canonical_code in {"2160-0", "38483-4"}
        or ("creatinine" in name_lower and "ratio" not in name_lower and "urine" not in name_lower)
    )
    if is_creat and (direction == Direction.LOW or s == "low"):
        return NonActionableReason.LOW_CREATININE
    return NonActionableReason.NON_ACTIONABLE_SIDE


def _status_to_direction(
    status: str,
    severity: Severity,
    *,
    value: str,
    range_text: str,
    unit: str = "",
    code: str = "",
    name_lower: str = "",
    is_qualitative: bool,
    critical_side: str | None = None,
) -> Direction:
    if severity == Severity.CRITICAL and critical_side in {"high", "low"}:
        return Direction.HIGH if critical_side == "high" else Direction.LOW
    s = status.strip().lower()
    if s in {"high", "criticalhigh", "critical_high"}:
        return Direction.HIGH
    if s in {"low", "criticallow", "critical_low"}:
        return Direction.LOW
    if s == "normal":
        return Direction.NORMAL
    if not is_qualitative and range_text and (severity == Severity.CRITICAL or s in {"", "unknown"}):
        inferred = compare_value_to_range(value, range_text, unit=unit, code=code, name_lower=name_lower)
        if inferred == "high":
            return Direction.HIGH
        if inferred == "low":
            return Direction.LOW
        if s in {"", "unknown"} and is_value_in_range(value, range_text, unit=unit, code=code, name_lower=name_lower) is True:
            return Direction.NORMAL
    if severity in {Severity.CRITICAL, Severity.OUTSIDE}:
        return Direction.ABNORMAL
    return Direction.NORMAL


def _is_qualitative_value(value: str) -> bool:
    return parse_numeric_bound(value)[0] is None


def _is_hba1c_metric(code: str, name_lower: str) -> bool:
    return code in _HBA1C_CODES or "a1c" in name_lower


def _is_blood_glucose_metric(code: str, name_lower: str) -> bool:
    if "urine" in name_lower:
        return False
    return code in _BLOOD_GLUCOSE_CODES or "glucose" in name_lower


def _resolve_change_direction(
    raw_change: dict[str, Any] | None,
    *,
    canonical_code: str,
    name_lower: str,
    is_qualitative: bool,
    improved_to_normal: bool,
    severity: Severity,
    value: str,
    previous_value: str | None,
    unit: str,
    previous_unit: str,
) -> ChangeDirection:
    if improved_to_normal:
        return ChangeDirection.IMPROVED_TO_NORMAL
    if previous_value is not None:
        if not is_qualitative:
            pv, p_kind = parse_numeric_bound(previous_value)
            cv, c_kind = parse_numeric_bound(value)
            if pv is not None and cv is not None:
                p_cmp, c_cmp, comparable = _are_units_canonically_comparable(
                    canonical_code, name_lower, pv, previous_unit, cv, unit
                )
                if comparable:
                    cmp = _compare_bounds(p_cmp, p_kind, c_cmp, c_kind)
                    if cmp == 1:
                        return ChangeDirection.UP
                    if cmp == -1:
                        return ChangeDirection.DOWN
                    return ChangeDirection.SAME
        same_unit = (
            normalize_unit(previous_unit) == normalize_unit(unit)
            if (previous_unit or unit)
            else True
        )
        if same_unit and isinstance(raw_change, dict):
            d = str(raw_change.get("direction", "")).strip().lower()
            if d == "up":
                return ChangeDirection.UP
            if d == "down":
                return ChangeDirection.DOWN
    if (
        is_qualitative
        and previous_value is not None
        and previous_value.lower() != value.lower()
        and severity in {Severity.CRITICAL, Severity.OUTSIDE}
    ):
        return ChangeDirection.NEW_ABNORMAL
    return ChangeDirection.SAME


def normalize_observation(
    item: dict[str, Any],
    *,
    source_kind: ObservationSourceKind | str = ObservationSourceKind.REPORT,
    mp_index: MedlinePlusIndex | None = None,
    change_context: tuple[str, ...] = (),
) -> NormalizedObservation:
    """Stage 1: emit an atomic NormalizedObservation from a raw result fact."""
    name = str(item.get("test", "")).strip()
    canonical_code = str(item.get("canonicalCode", "")).strip()
    panel = str(item.get("panel") or "Other Results").strip()
    value = str(item.get("value", "")).strip()
    unit = str(item.get("unit", "")).strip()
    range_text = str(item.get("range", "")).strip()
    status = str(item.get("status", "unknown")).strip().lower()
    date_str = str(item.get("date", "")).strip()
    name_lower = name.lower()

    tier, critical_side = classify_result_triage_detail(item)
    severity = _triage_to_severity(tier)
    is_qual = _is_qualitative_value(value)
    direction = _status_to_direction(
        status,
        severity,
        value=value,
        range_text=range_text,
        unit=unit,
        code=canonical_code,
        name_lower=name_lower,
        is_qualitative=is_qual,
        critical_side=critical_side,
    )
    non_actionable_reason = _resolve_non_actionable_reason(
        severity, canonical_code, name_lower, direction, status
    )

    numeric_value: float | None = None
    value_bound_kind: BoundKind = BoundKind.EXACT
    canonical_value: float | None = None
    unit_compatible = False
    if not is_qual:
        numeric_value, raw_kind = parse_numeric_bound(value)
        value_bound_kind = BoundKind(raw_kind)
        if numeric_value is not None:
            canon_val, unit_compatible = to_canonical_value(
                canonical_code, name_lower, numeric_value, unit.lower()
            )
            if unit_compatible:
                canonical_value = canon_val

    prev = item.get("previous") if isinstance(item.get("previous"), dict) else None
    prev_val = str(prev["value"]).strip() if prev is not None and prev.get("value") is not None else None
    prev_unit = str(prev.get("unit", "")).strip() if prev is not None else ""
    if prev is not None and not prev_unit and prev_val is not None:
        prev_rng_unit = parse_reference_range(str(prev.get("range", "")).strip()).unit
        if prev_rng_unit:
            prev_unit = prev_rng_unit
        elif unit:
            prev_unit = unit

    prev_oor, prev_severity, prev_date = _assess_previous_triage(
        prev,
        range_text,
        unit,
        previous_unit=prev_unit,
        test_name=name,
        canonical_code=canonical_code,
    )
    improved = severity == Severity.NORMAL and prev_oor
    chg_dir = _resolve_change_direction(
        item.get("change") if isinstance(item.get("change"), dict) else None,
        canonical_code=canonical_code,
        name_lower=name_lower,
        is_qualitative=is_qual,
        improved_to_normal=improved,
        severity=severity,
        value=value,
        previous_value=prev_val,
        unit=unit,
        previous_unit=prev_unit,
    )

    candidate_causes = resolve_candidate_causes(
        canonical_code,
        name,
        panel,
        direction=direction,
        mp_index=mp_index,
    )
    parsed_range = parse_reference_range(range_text)
    polarity = ClinicalPolarity(resolve_clinical_polarity(canonical_code, name_lower))
    trajectory = compute_trajectory(
        severity=severity,
        direction=direction,
        change_direction=chg_dir,
        previous_value=prev_val,
        previous_was_out_of_range=prev_oor,
        improved_to_normal=improved,
        value=value,
        unit=unit,
        previous_unit=prev_unit,
        is_qualitative=is_qual,
    )
    src = ObservationSourceKind(source_kind) if isinstance(source_kind, str) else source_kind
    return NormalizedObservation(
        name=name,
        canonical_code=canonical_code,
        panel=panel,
        value=value,
        unit=unit,
        range_text=range_text,
        severity=severity,
        direction=direction,
        candidate_causes=candidate_causes,
        primary_cause=candidate_causes[0],
        previous_value=prev_val,
        previous_unit=prev_unit,
        previous_was_out_of_range=prev_oor,
        change_direction=chg_dir,
        is_qualitative=is_qual,
        improved_to_normal=improved,
        date=date_str,
        source_kind=src,
        non_actionable_reason=non_actionable_reason,
        numeric_value=numeric_value,
        value_bound_kind=value_bound_kind,
        canonical_value=canonical_value,
        unit_compatible=unit_compatible,
        previous_severity=prev_severity,
        previous_date=prev_date,
        raw_status=status,
        change_context=change_context,
        is_hba1c=_is_hba1c_metric(canonical_code, name_lower),
        is_blood_glucose=_is_blood_glucose_metric(canonical_code, name_lower),
        cbc_lineage=resolve_cbc_lineage(canonical_code, name),
        parsed_range=parsed_range,
        polarity=polarity,
        trajectory=trajectory,
    )


def normalize_visit_change(
    item: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> NormalizedObservation:
    """Stage 1: normalize a visit_prep change entry while preserving previous.unit and context."""
    latest = item.get("latest") or {}
    prev = item.get("previous") or {}
    prev_dict: dict[str, Any] = {
        "value": prev.get("value"),
        "date": prev.get("date"),
        "status": prev.get("status", "unknown"),
    }
    if prev.get("unit"):
        prev_dict["unit"] = prev.get("unit")
    if prev.get("range"):
        prev_dict["range"] = prev.get("range")
    raw_ctx = item.get("context")
    ctx_tuple = (
        tuple(str(c).strip() for c in raw_ctx if str(c).strip())
        if isinstance(raw_ctx, (list, tuple))
        else ()
    )
    probe = {
        "test": item.get("test", ""),
        "canonicalCode": item.get("canonicalCode", ""),
        "panel": item.get("panel", "Other Results"),
        "value": latest.get("value", ""),
        "unit": latest.get("unit", ""),
        "range": latest.get("range", item.get("range", "")),
        "status": latest.get("status", item.get("status", "unknown")),
        "date": latest.get("date", ""),
        "previous": prev_dict,
        "change": item.get("change"),
    }
    return normalize_observation(
        probe,
        source_kind=ObservationSourceKind.VISIT_CHANGE,
        mp_index=mp_index,
        change_context=ctx_tuple,
    )


_is_abnormal_vital = is_abnormal_vital
_metric_dedup_key = metric_dedup_key
_parse_period_end_date = parse_period_end_date
_classify_home_metric = normalize_home_metric
