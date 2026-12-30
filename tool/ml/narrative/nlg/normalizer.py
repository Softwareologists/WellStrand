"""Stages 1 & 2: Observation normalization and content determination.

Pure Python with zero legacy planner/ML dependencies, mirroring WellStrand's
`ReportFacts` / `VisitFacts` domain contracts.
"""

from __future__ import annotations

import re
from dataclasses import replace
from datetime import date, datetime
from typing import Any

from narrative.clinical_rules import (
    EXTREME_HIGH_HDL_MG_DL,
    BoundKind,
    _RANGE_LOWER_RE,
    _RANGE_PAIR_RE,
    _RANGE_UPPER_RE,
    _crosses_high_strict,
    _is_high_only,
    _is_low_only,
    classify_result_triage_detail,
    compare_value_to_range,
    is_hdl,
    is_value_in_range,
    normalize_unit,
    parse_numeric_bound,
    to_canonical_value,
)
from narrative.nlg.cause_registry import (
    MedlinePlusIndex,
    load_medlineplus_index,
    resolve_candidate_causes,
)
from narrative.nlg.schema import (
    AroundContextItem,
    BetweenVisitMetric,
    CauseId,
    ChangeDirection,
    Direction,
    Hba1cDiscordance,
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    NonActionableReason,
    NormalizedObservation,
    ReportContentPlan,
    Severity,
    TrackingGap,
    VisitContentPlan,
)

# Allows censored lab numbers like ">15", "<0.01", "≤99".
_NUM_VALUE_RE = re.compile(r"^\s*(?:<=|>=|[<>≤≥])?\s*[-+]?\d+(?:,\d{3})*(?:\.\d+)?\s*$")
_FIRST_NUM_RE = re.compile(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?")
_BP_PAIR_RE = re.compile(r"(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)")
_PERIOD_SPLIT_RE = re.compile(r"\s*(?:–|—|\bto\b|\s-\s)\s*", re.IGNORECASE)
_PERIOD_YEAR_DASH_RE = re.compile(r"(?<=\d{4})\s*-\s*")
_RETEST_AFTER_DAYS = 90
_NOTABLE_SHIFT_MIN_REL = 0.30
_NOTABLE_SHIFT_MAX_EDGE_FRAC = 0.15

# Clinical context labels relevant to each flagged physiological domain.
# Unlisted routine context (e.g., cycle day on lipid/HbA1c panels) is omitted
# unless the reading itself crosses an abnormal-vital threshold.
_CAUSE_CONTEXT_KEYS: dict[CauseId, frozenset[str]] = {
    CauseId.GLYCEMIC_CONTROL: frozenset({"weight", "exercise", "steps", "sleep", "bp"}),
    CauseId.LIPID_METABOLISM: frozenset({"weight", "exercise", "steps", "sleep", "bp"}),
    CauseId.RENAL_FILTRATION: frozenset({"bp", "weight"}),
    CauseId.HEMATOLOGIC_CELLS: frozenset({"cycle_day", "sleep", "rhr"}),
    CauseId.IRON_STUDIES: frozenset({"cycle_day", "sleep", "rhr"}),
    CauseId.THYROID_REGULATION: frozenset({"rhr", "weight", "sleep"}),
    CauseId.HEPATIC_FUNCTION: frozenset({"weight", "sleep", "bp"}),
    CauseId.CARDIAC_MARKERS: frozenset({"bp", "rhr", "weight", "sleep", "exercise", "steps"}),
    CauseId.ELECTROLYTE_FLUID: frozenset({"bp", "rhr", "weight"}),
    CauseId.URINARY_FINDINGS: frozenset({"bp", "weight"}),
    CauseId.INFLAMMATION_MARKERS: frozenset({"sleep", "rhr", "steps"}),
    CauseId.METABOLIC_MARKERS: frozenset({"weight", "bp", "exercise", "steps"}),
}
_MONTH_MAP = {
    "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
    "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6,
    "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
    "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
}


def _parse_fact_date(raw: str) -> date | None:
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


def _parse_period_end_date(period: Any) -> date | None:
    """Parse the end date of a visit period dict or range string as fallback for `today`."""
    if isinstance(period, dict):
        end_raw = period.get("end")
        return _parse_fact_date(str(end_raw)) if end_raw else None
    if not isinstance(period, str):
        return None
    text = period.strip()
    if not text:
        return None
    direct = _parse_fact_date(text)
    if direct is not None:
        return direct
    parts = [p.strip() for p in _PERIOD_SPLIT_RE.split(text) if p.strip()]
    if len(parts) >= 2:
        parsed = _parse_fact_date(parts[-1])
        if parsed is not None:
            return parsed
    parts = [p.strip() for p in _PERIOD_YEAR_DASH_RE.split(text) if p.strip()]
    if len(parts) >= 2:
        return _parse_fact_date(parts[-1])
    return None


def _extract_float(raw: str) -> float | None:
    m = _FIRST_NUM_RE.search(raw)
    if not m:
        return None
    try:
        return float(m.group(0).replace(",", ""))
    except ValueError:
        return None


def _is_notable_in_range_shift(obs: NormalizedObservation) -> bool:
    """Return True if a normal repeat moved >=30% toward and within 15% of its actionable limit."""
    if obs.severity != Severity.NORMAL or obs.improved_to_normal or obs.is_qualitative:
        return False
    if obs.previous_value is None or not obs.range_text:
        return False
    same_unit = (
        normalize_unit(obs.previous_unit) == normalize_unit(obs.unit)
        if (obs.previous_unit or obs.unit)
        else True
    )
    if not same_unit:
        return False
    prev, p_kind = parse_numeric_bound(obs.previous_value)
    curr, c_kind = parse_numeric_bound(obs.value)
    if prev is None or curr is None or p_kind != "exact" or c_kind != "exact" or prev <= 0:
        return False
    if abs(curr - prev) / abs(prev) < _NOTABLE_SHIFT_MIN_REL:
        return False

    code = obs.canonical_code
    name_l = obs.name.lower()
    high_only = _is_high_only(code, name_l)
    low_only = _is_low_only(code, name_l)
    rng = obs.range_text.strip()

    m_pair = _RANGE_PAIR_RE.match(rng)
    if m_pair:
        lo = float(m_pair.group(1).replace(",", ""))
        hi = float(m_pair.group(2).replace(",", ""))
        span = hi - lo
        if span <= 0:
            return False
        if curr < prev and not high_only and lo <= curr and (curr - lo) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * span:
            return True
        if curr > prev and not low_only and curr <= hi and (hi - curr) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * span:
            return True
        return False

    m_up = _RANGE_UPPER_RE.match(rng)
    if m_up and not low_only:
        hi = float(m_up.group(2).replace(",", ""))
        return hi > 0 and curr > prev and curr <= hi and (hi - curr) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * hi

    m_lo = _RANGE_LOWER_RE.match(rng)
    if m_lo and not high_only:
        lo = float(m_lo.group(2).replace(",", ""))
        return lo > 0 and curr < prev and lo <= curr and (curr - lo) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * lo

    return False


def _context_key(raw_label: str) -> str:
    n = raw_label.strip().lower()
    if "cycle day" in n or n == "cycle":
        return "cycle_day"
    if "rhr" in n:
        return "rhr"
    key = _metric_dedup_key(raw_label)
    return "bp" if key == "diastolic_bp" else key


def _is_abnormal_vital(item: AroundContextItem) -> bool:
    """Conservative vital thresholds surfaced even on quiet reports or unrelated panels."""
    key = _metric_dedup_key(item.label)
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
        return hrs < 6.0
    if key == "steps":
        return num < 3000.0
    return False


def _filter_around_context(
    raw_items: list[Any],
    flagged_obs: list[NormalizedObservation],
) -> tuple[AroundContextItem, ...]:
    items = [AroundContextItem.from_dict(x) for x in raw_items if isinstance(x, dict)]
    if not items:
        return ()
    relevant_keys: set[str] = set()
    for obs in flagged_obs:
        for cid in obs.candidate_causes:
            relevant_keys.update(_CAUSE_CONTEXT_KEYS.get(cid, ()))
        # Menstrual cycle day is only relevant to urinalysis when urine blood is flagged.
        if obs.canonical_code == "5794-3" or "urine blood" in obs.name.lower():
            relevant_keys.add("cycle_day")
    return tuple(
        it for it in items if _is_abnormal_vital(it) or _context_key(it.label) in relevant_keys
    )


def _is_favorable_trend(trend: InRangeTrend) -> bool:
    """Drop in-range drifts moving in a clinically favorable direction."""
    d = trend.direction.strip().lower()
    code = trend.canonical_code.strip()
    name_l = trend.test.strip().lower()
    if d == "down" and _is_high_only(code, name_l):
        return True
    if d == "up" and _is_low_only(code, name_l):
        if is_hdl(code, name_l):
            # Fail safe: keep HDL upward trend if latest bound is missing, upper-bounded, or unit-incompatible.
            if not trend.points:
                return False
            latest_pt = trend.points[-1]
            latest_val, kind = parse_numeric_bound(latest_pt.value)
            if latest_val is None or kind not in {"exact", "gt", "gte"}:
                return False
            latest_unit = (latest_pt.unit or trend.unit).strip().lower()
            canon_hdl, compat = to_canonical_value(code, name_l, latest_val, latest_unit)
            if not compat:
                return False
            return not _crosses_high_strict(canon_hdl, kind, EXTREME_HIGH_HDL_MG_DL)
        return True
    return False


def _classify_home_metric(item: HomeMetricChange) -> HomeMetricChange:
    """Classify home metric direction/salience so quiet improvements don't distract from labs."""
    key = _metric_dedup_key(item.metric)
    if key == "bp" and ("/" in item.current_average or "/" in item.previous_average):
        m_curr = _BP_PAIR_RE.search(item.current_average)
        if m_curr is None:
            return item
        c_sys, c_dia = float(m_curr.group(1)), float(m_curr.group(2))
        m_prev = _BP_PAIR_RE.search(item.previous_average)
        if m_prev is not None:
            p_sys, p_dia = float(m_prev.group(1)), float(m_prev.group(2))
            d_sys = c_sys - p_sys
            d_dia = c_dia - p_dia
            if (
                c_sys >= 140.0 or c_dia >= 90.0
                or c_sys < 90.0 or c_dia < 60.0
                or d_sys >= 15.0 or d_dia >= 10.0
            ):
                return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=True)
            was_elevated = p_sys >= 140.0 or p_dia >= 90.0
            improved_any = (p_sys >= 140.0 and d_sys < 0) or (p_dia >= 90.0 and d_dia < 0)
            if was_elevated and improved_any and d_sys <= 0 and d_dia <= 0:
                return replace(item, polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT, is_clinically_salient=False)
            return item
        if c_sys >= 140.0 or c_dia >= 90.0 or c_sys < 90.0 or c_dia < 60.0:
            return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=True)
        return item

    prev = _extract_float(item.previous_average)
    curr = _extract_float(item.current_average)
    if prev is None or curr is None:
        return item

    delta = curr - prev
    rel = abs(delta) / abs(prev) if prev > 0 else 0.0

    if key in {"steps", "exercise"}:
        if delta > 0:
            return replace(item, polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT, is_clinically_salient=False)
        if delta < 0:
            salient = rel >= 0.25 or (key == "steps" and curr < 3000.0)
            return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=salient)
        return item

    if key == "sleep":
        if delta > 0:
            if curr <= 10.0:
                return replace(item, polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT, is_clinically_salient=False)
            return item
        if delta < 0:
            return replace(
                item,
                polarity=HomeMetricPolarity.ADVERSE,
                is_clinically_salient=(curr < 6.0 or abs(delta) >= 1.0),
            )
        return item

    if key == "diastolic_bp":
        if curr >= 90.0 or delta >= 10.0 or curr < 60.0:
            return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=True)
        if prev >= 90.0 and delta < 0 and curr >= 60.0:
            return replace(item, polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT, is_clinically_salient=False)
        return item

    if key == "bp":
        if curr >= 140.0 or delta >= 15.0 or curr < 90.0:
            return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=True)
        if prev >= 140.0 and delta < 0 and curr >= 90.0:
            return replace(item, polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT, is_clinically_salient=False)
        return item

    if key == "rhr":
        if delta >= 10.0 or curr >= 100.0 or curr < 50.0:
            return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=True)
        if prev >= 90.0 and delta < 0 and curr >= 50.0:
            return replace(item, polarity=HomeMetricPolarity.BENIGN_IMPROVEMENT, is_clinically_salient=False)
        return item

    if key == "weight" and rel >= 0.05:
        return replace(item, polarity=HomeMetricPolarity.ADVERSE, is_clinically_salient=True)

    return item


def _bound_interval(val: float, kind: BoundKind) -> tuple[float, bool, float, bool]:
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


def _compare_bounds(pv: float, p_kind: BoundKind, cv: float, c_kind: BoundKind) -> int | None:
    """Return 1 if curr > prev guaranteed, -1 if curr < prev guaranteed, else None."""
    p_lo, p_lo_inc, p_hi, p_hi_inc = _bound_interval(pv, p_kind)
    c_lo, c_lo_inc, c_hi, c_hi_inc = _bound_interval(cv, c_kind)
    if c_lo > p_hi or (c_lo == p_hi and (not c_lo_inc or not p_hi_inc)):
        return 1
    if c_hi < p_lo or (c_hi == p_lo and (not c_hi_inc or not p_lo_inc)):
        return -1
    return None


def _is_previous_out_of_range(
    prev: dict[str, Any] | None,
    range_text: str,
    current_unit: str,
    *,
    previous_unit: str | None = None,
    test_name: str = "",
    canonical_code: str = "",
) -> bool:
    """Determine if a prior reading was clinically actionable out-of-range."""
    if not isinstance(prev, dict):
        return False
    prev_status = str(prev.get("status", "unknown")).strip().lower()
    raw_prev_unit = str(prev.get("unit", "")).strip() if previous_unit is None else previous_unit
    effective_unit = raw_prev_unit
    same_unit = (
        normalize_unit(raw_prev_unit) == normalize_unit(current_unit)
        if (raw_prev_unit or current_unit)
        else True
    )
    prev_range = str(prev.get("range", "")).strip() or (range_text if same_unit else "")
    prev_probe: dict[str, Any] = {
        "test": test_name,
        "canonicalCode": canonical_code,
        "value": prev.get("value", ""),
        "unit": effective_unit,
        "range": prev_range,
        "status": prev_status or "unknown",
    }
    prev_tier, _ = classify_result_triage_detail(prev_probe)
    return prev_tier in {"critical", "actionable"}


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
    # Infer polarity from range when status is unknown/empty or unmapped critical.
    if not is_qualitative and range_text and (severity == Severity.CRITICAL or s in {"", "unknown"}):
        inferred = compare_value_to_range(value, range_text)
        if inferred == "high":
            return Direction.HIGH
        if inferred == "low":
            return Direction.LOW
        if s in {"", "unknown"} and is_value_in_range(value, range_text) is True:
            return Direction.NORMAL
    if severity in {Severity.CRITICAL, Severity.OUTSIDE}:
        return Direction.ABNORMAL
    return Direction.NORMAL


def _is_qualitative_value(value: str) -> bool:
    return not _NUM_VALUE_RE.match(value.strip())


def _resolve_change_direction(
    raw_change: dict[str, Any] | None,
    *,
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
    same_unit = (
        normalize_unit(previous_unit) == normalize_unit(unit)
        if (previous_unit or unit)
        else True
    )
    if previous_value is not None and same_unit:
        if not is_qualitative:
            pv, p_kind = parse_numeric_bound(previous_value)
            cv, c_kind = parse_numeric_bound(value)
            if pv is not None and cv is not None:
                cmp = _compare_bounds(pv, p_kind, cv, c_kind)
                if cmp == 1:
                    return ChangeDirection.UP
                if cmp == -1:
                    return ChangeDirection.DOWN
                return ChangeDirection.SAME
        if isinstance(raw_change, dict):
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
    source_kind: str = "report",
    mp_index: MedlinePlusIndex | None = None,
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
        is_qualitative=is_qual,
        critical_side=critical_side,
    )
    non_actionable_reason = _resolve_non_actionable_reason(
        severity, canonical_code, name_lower, direction, status
    )

    numeric_value: float | None = None
    value_bound_kind: BoundKind = "exact"
    canonical_value: float | None = None
    unit_compatible = False
    if not is_qual:
        numeric_value, value_bound_kind = parse_numeric_bound(value)
        if numeric_value is not None:
            canon_val, unit_compatible = to_canonical_value(
                canonical_code, name_lower, numeric_value, unit.lower()
            )
            if unit_compatible:
                canonical_value = canon_val

    prev = item.get("previous") if isinstance(item.get("previous"), dict) else None
    prev_val = str(prev["value"]).strip() if prev is not None and prev.get("value") is not None else None
    prev_unit = str(prev.get("unit", "")).strip() if prev is not None else ""
    # Report facts omit previous.unit when both draws share the current result's unit;
    # keep unit-bearing previous readings distinct from a unitless current value.
    if prev is not None and not prev_unit and unit and prev_val is not None:
        prev_unit = unit

    prev_oor = _is_previous_out_of_range(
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
        source_kind=source_kind,
        non_actionable_reason=non_actionable_reason,
        numeric_value=numeric_value,
        value_bound_kind=value_bound_kind,
        canonical_value=canonical_value,
        unit_compatible=unit_compatible,
    )


def normalize_visit_change(
    item: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> NormalizedObservation:
    """Stage 1: normalize a visit_prep change entry while preserving previous.unit."""
    latest = item.get("latest") or {}
    prev = item.get("previous") or {}
    prev_dict: dict[str, Any] = {
        "value": prev.get("value"),
        "date": prev.get("date"),
        "status": prev.get("status", "unknown"),
    }
    if prev.get("unit"):
        prev_dict["unit"] = prev.get("unit")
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
    return normalize_observation(probe, source_kind="visit_change", mp_index=mp_index)


def determine_report_content(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> ReportContentPlan:
    """Stage 2: split abnormal vs normal/unknown/non-actionable, collapsing normals."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    raw_results = list(facts.get("results", ()))
    total_count = int(facts.get("resultCount", len(raw_results)))

    critical: list[NormalizedObservation] = []
    outside: list[NormalizedObservation] = []
    non_actionable: list[NormalizedObservation] = []
    improved: list[NormalizedObservation] = []
    notable_shifts: list[NormalizedObservation] = []
    normal_count = 0
    unknown_count = 0
    has_prior = False

    for raw in raw_results:
        obs = normalize_observation(raw, source_kind="report", mp_index=idx)
        if obs.previous_value is not None:
            has_prior = True
        if obs.severity == Severity.CRITICAL:
            critical.append(obs)
        elif obs.severity == Severity.OUTSIDE:
            outside.append(obs)
        elif obs.severity == Severity.NON_ACTIONABLE:
            non_actionable.append(obs)
        elif obs.severity == Severity.NORMAL:
            normal_count += 1
            if obs.improved_to_normal:
                improved.append(obs)
            elif _is_notable_in_range_shift(obs):
                notable_shifts.append(obs)
        else:
            unknown_count += 1

    around = _filter_around_context(
        list(facts.get("aroundThisTest", ())),
        [*critical, *outside, *notable_shifts],
    )

    return ReportContentPlan(
        total_count=total_count,
        normal_count=normal_count,
        unknown_count=unknown_count,
        has_prior_results=has_prior,
        critical_observations=tuple(critical),
        outside_observations=tuple(outside),
        non_actionable_observations=tuple(non_actionable),
        improved_to_normal=tuple(improved),
        around_context=around,
        notable_in_range_shifts=tuple(notable_shifts),
    )


def _metric_dedup_key(raw_name: str) -> str:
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


def determine_visit_content(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    today: date | None = None,
) -> VisitContentPlan:
    """Stage 2: separate actionable visit changes/unretested and align with Dart contracts."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    effective_today = today if today is not None else _parse_period_end_date(facts.get("period"))
    raw_changes = list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ()))

    critical: list[NormalizedObservation] = []
    outside: list[NormalizedObservation] = []
    change_keys: set[str] = set()

    for raw in raw_changes:
        obs = normalize_visit_change(raw, mp_index=idx)
        # Register both canonical_code AND normalized name so code vs no-code entries dedup.
        if obs.canonical_code:
            change_keys.add(f"c:{obs.canonical_code}")
        if obs.name:
            change_keys.add(f"n:{obs.name.lower()}")
        if obs.severity == Severity.CRITICAL:
            critical.append(obs)
        elif obs.severity == Severity.OUTSIDE:
            outside.append(obs)

    unretested: list[NormalizedObservation] = []
    seen_unret: set[str] = set()
    for raw_u in facts.get("unretested", ()):
        obs_u = normalize_observation(raw_u, source_kind="visit_unretested", mp_index=idx)
        if obs_u.severity not in {Severity.CRITICAL, Severity.OUTSIDE}:
            continue
        code_k = f"c:{obs_u.canonical_code}" if obs_u.canonical_code else ""
        name_k = f"n:{obs_u.name.lower()}" if obs_u.name else ""
        if (code_k and code_k in change_keys) or (name_k and name_k in change_keys):
            continue
        if (code_k and code_k in seen_unret) or (name_k and name_k in seen_unret):
            continue
        # Never suppress CRITICAL unretested labs via the 90-day routine retest window!
        if obs_u.severity != Severity.CRITICAL and effective_today is not None and obs_u.date:
            parsed_d = _parse_fact_date(obs_u.date)
            if parsed_d is not None and (effective_today - parsed_d).days <= _RETEST_AFTER_DAYS:
                continue
        if code_k:
            seen_unret.add(code_k)
        if name_k:
            seen_unret.add(name_k)
        unretested.append(obs_u)

    raw_hba1c = facts.get("hba1c") if isinstance(facts.get("hba1c"), dict) else None
    hba1c = (
        Hba1cDiscordance.from_dict(raw_hba1c)
        if raw_hba1c is not None and raw_hba1c.get("exceedsMargin", True) is not False
        else None
    )

    trends_filtered = tuple(
        trend
        for raw_t in facts.get("inRangeTrends", ())
        if isinstance(raw_t, dict) and not _is_favorable_trend(trend := InRangeTrend.from_dict(raw_t))
    )

    all_home_changes = tuple(
        _classify_home_metric(HomeMetricChange.from_dict(h))
        for h in facts.get("homeMetricChanges", ())
        if isinstance(h, dict)
    )
    has_actionable_labs = bool(critical or outside or unretested)
    home_changes = tuple(
        h
        for h in all_home_changes
        if not (has_actionable_labs and h.polarity == HomeMetricPolarity.BENIGN_IMPROVEMENT)
    )

    all_home_keys = {_metric_dedup_key(h.metric) for h in all_home_changes}
    # Deduplicate betweenVisits against homeMetricChanges, and gaps against both.
    between_filtered = tuple(
        BetweenVisitMetric.from_dict(b)
        for b in facts.get("betweenVisits", ())
        if isinstance(b, dict) and _metric_dedup_key(str(b.get("metric", ""))) not in all_home_keys
    )
    covered_metric_keys = all_home_keys | {_metric_dedup_key(b.metric) for b in between_filtered}
    gaps_filtered = tuple(
        TrackingGap.from_dict(g)
        for g in facts.get("notRecordedRecently", ())
        if isinstance(g, dict) and _metric_dedup_key(str(g.get("metric", ""))) not in covered_metric_keys
    )

    return VisitContentPlan(
        critical_changes=tuple(critical),
        outside_changes=tuple(outside),
        unretested=tuple(unretested),
        in_range_trends=trends_filtered,
        home_metric_changes=home_changes,
        hba1c=hba1c,
        between_visits=between_filtered,
        gaps=gaps_filtered,
    )
