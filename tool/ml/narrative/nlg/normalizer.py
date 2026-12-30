"""Stages 1 & 2: Observation normalization and content determination.

Pure Python with zero legacy planner/ML dependencies, mirroring WellStrand's
`ReportFacts` / `VisitFacts` domain contracts.
"""

from __future__ import annotations

import re
from datetime import date, datetime
from typing import Any

from narrative.clinical_rules import (
    BoundKind,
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
    ChangeDirection,
    Direction,
    NonActionableReason,
    NormalizedObservation,
    ReportContentPlan,
    Severity,
    VisitContentPlan,
)

# Allows censored lab numbers like ">15", "<0.01", "≤99".
_NUM_VALUE_RE = re.compile(r"^\s*(?:<=|>=|[<>≤≥])?\s*[-+]?\d+(?:,\d{3})*(?:\.\d+)?\s*$")
_RETEST_AFTER_DAYS = 90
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
        else:
            unknown_count += 1

    around = tuple(dict(line) for line in list(facts.get("aroundThisTest", ()))[:5])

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
    if "blood pressure" in n or "systolic" in n:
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
        if obs_u.severity != Severity.CRITICAL and today is not None and obs_u.date:
            parsed_d = _parse_fact_date(obs_u.date)
            if parsed_d is not None and (today - parsed_d).days <= _RETEST_AFTER_DAYS:
                continue
        if code_k:
            seen_unret.add(code_k)
        if name_k:
            seen_unret.add(name_k)
        unretested.append(obs_u)

    raw_hba1c = facts.get("hba1c") if isinstance(facts.get("hba1c"), dict) else None
    hba1c = dict(raw_hba1c) if raw_hba1c is not None and raw_hba1c.get("exceedsMargin", True) is not False else None

    home_changes = tuple(dict(h) for h in list(facts.get("homeMetricChanges", ()))[:3])
    home_metric_keys = {_metric_dedup_key(str(h.get("metric", ""))) for h in home_changes}
    # Deduplicate betweenVisits against homeMetricChanges to prevent contradictions.
    between_filtered = tuple(
        dict(b)
        for b in list(facts.get("betweenVisits", ()))
        if _metric_dedup_key(str(b.get("metric", ""))) not in home_metric_keys
    )[:4]

    return VisitContentPlan(
        critical_changes=tuple(critical),
        outside_changes=tuple(outside),
        unretested=tuple(unretested),
        in_range_trends=tuple(dict(t) for t in list(facts.get("inRangeTrends", ()))[:3]),
        home_metric_changes=home_changes,
        hba1c=hba1c,
        between_visits=between_filtered,
        gaps=tuple(dict(g) for g in list(facts.get("notRecordedRecently", ()))[:2]),
    )
