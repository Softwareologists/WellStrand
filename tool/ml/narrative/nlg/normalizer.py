"""Stages 1 & 2: Observation normalization and content determination.

Pure Python with zero legacy planner/ML dependencies, mirroring Dart's
`ReportFacts` / `VisitFacts` domain contracts.
"""

from __future__ import annotations

import re
from datetime import date, datetime
from typing import Any

from narrative.clinical_rules import classify_result_triage_detail
from narrative.nlg.cause_registry import (
    MedlinePlusIndex,
    load_medlineplus_index,
    resolve_candidate_causes,
)
from narrative.nlg.schema import (
    ChangeDirection,
    Direction,
    NormalizedObservation,
    ReportContentPlan,
    Severity,
    VisitContentPlan,
)

_NUM_VALUE_RE = re.compile(r"^\s*[-+]?\d+(?:,\d{3})*(?:\.\d+)?\s*$")
_NUM_EXTRACT_RE = re.compile(r"[-+]?\d+(?:\.\d+)?")
# Supports ASCII and Dart MetricDisplayFormatter Unicode ranges (with optional trailing unit).
_RANGE_PAIR_RE = re.compile(
    r"^\s*([-+]?\d+(?:\.\d+)?)\s*(?:[-–]|to)\s*([-+]?\d+(?:\.\d+)?)(?:\s+.*)?$",
    re.IGNORECASE,
)
_RANGE_UPPER_RE = re.compile(r"^\s*(?:<|<=|≤)\s*([-+]?\d+(?:\.\d+)?)(?:\s+.*)?$")
_RANGE_LOWER_RE = re.compile(r"^\s*(?:>|>=|≥)\s*([-+]?\d+(?:\.\d+)?)(?:\s+.*)?$")
_RETEST_AFTER_DAYS = 90
_MONTH_MAP = {
    "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
    "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6,
    "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
    "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
}


def _norm_unit(raw: str) -> str:
    return raw.strip().lower().replace(" ", "").replace("µ", "u").replace("μ", "u").replace("²", "2")


def _parse_float(raw: Any) -> float | None:
    if raw is None:
        return None
    m = _NUM_EXTRACT_RE.search(str(raw).replace(",", ""))
    if not m:
        return None
    try:
        return float(m.group(0))
    except ValueError:
        return None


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


def _is_previous_out_of_range(
    prev: dict[str, Any] | None,
    range_text: str,
    current_unit: str,
) -> bool:
    """Determine if a prior reading was out of range without cross-unit comparison bugs."""
    if not isinstance(prev, dict):
        return False
    prev_status = str(prev.get("status", "")).strip().lower()
    if prev_status in {"low", "high", "abnormal", "criticallow", "criticalhigh", "critical_low", "critical_high", "critical"}:
        return True
    if prev_status == "normal":
        return False

    prev_unit = str(prev.get("unit", "")).strip()
    if prev_unit and current_unit and _norm_unit(prev_unit) != _norm_unit(current_unit):
        return False

    p_val = _parse_float(prev.get("value"))
    rng = range_text.strip()
    if p_val is None or not rng:
        return False

    m = _RANGE_PAIR_RE.match(rng)
    if m:
        low, high = float(m.group(1)), float(m.group(2))
        return p_val < low or p_val > high
    m_up = _RANGE_UPPER_RE.match(rng)
    if m_up:
        limit = float(m_up.group(1))
        return p_val > limit if rng.lstrip().startswith("≤") or rng.lstrip().startswith("<=") else p_val >= limit
    m_lo = _RANGE_LOWER_RE.match(rng)
    if m_lo:
        limit = float(m_lo.group(1))
        return p_val < limit if rng.lstrip().startswith("≥") or rng.lstrip().startswith(">=") else p_val <= limit
    return False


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


def _status_to_direction(
    status: str,
    severity: Severity,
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
    if previous_value is not None and (not previous_unit or not unit or _norm_unit(previous_unit) == _norm_unit(unit)):
        if isinstance(raw_change, dict):
            d = str(raw_change.get("direction", "")).strip().lower()
            if d == "up":
                return ChangeDirection.UP
            if d == "down":
                return ChangeDirection.DOWN
        if not is_qualitative:
            pv = _parse_float(previous_value)
            cv = _parse_float(value)
            if pv is not None and cv is not None:
                if cv > pv:
                    return ChangeDirection.UP
                if cv < pv:
                    return ChangeDirection.DOWN
    if is_qualitative and previous_value is not None and previous_value.lower() != value.lower() and severity in {Severity.CRITICAL, Severity.OUTSIDE}:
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

    tier, critical_side = classify_result_triage_detail(item)
    severity = _triage_to_severity(tier)
    direction = _status_to_direction(status, severity, critical_side=critical_side)
    is_qual = _is_qualitative_value(value)

    prev = item.get("previous") if isinstance(item.get("previous"), dict) else None
    prev_val = str(prev["value"]).strip() if prev is not None and prev.get("value") is not None else None
    prev_unit = str(prev.get("unit", "")).strip() if prev is not None else ""
    if prev is not None and not prev_unit and unit and prev_val is not None:
        # Assume matching unit only when caller omitted previous.unit (report_summary schema).
        prev_unit = unit

    prev_oor = _is_previous_out_of_range(prev, range_text, unit)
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
        canonical_code, name, panel, mp_index=mp_index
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
        context=tuple(str(c) for c in item.get("context", ())),
        source_kind=source_kind,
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
        "context": item.get("context", ()),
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

    # Keep up to 5 aroundThisTest context items (avoids silently dropping Cycle day).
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
        key = obs.canonical_code or obs.name.lower()
        if key:
            change_keys.add(key)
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
        key_u = obs_u.canonical_code or obs_u.name.lower()
        # Dart VisitFacts.forVisit can include changed out-of-range tests in unretested.
        if key_u in change_keys or key_u in seen_unret:
            continue
        if today is not None and obs_u.date:
            parsed_d = _parse_fact_date(obs_u.date)
            if parsed_d is not None and (today - parsed_d).days <= _RETEST_AFTER_DAYS:
                continue
        seen_unret.add(key_u)
        unretested.append(obs_u)

    raw_hba1c = facts.get("hba1c") if isinstance(facts.get("hba1c"), dict) else None
    # Match Dart question_templates.dart: gate HbA1c question on exceedsMargin.
    hba1c = dict(raw_hba1c) if raw_hba1c is not None and raw_hba1c.get("exceedsMargin", True) is not False else None

    return VisitContentPlan(
        critical_changes=tuple(critical),
        outside_changes=tuple(outside),
        unretested=tuple(unretested),
        in_range_trends=tuple(dict(t) for t in list(facts.get("inRangeTrends", ()))[:3]),
        home_metric_changes=tuple(dict(h) for h in list(facts.get("homeMetricChanges", ()))[:3]),
        hba1c=hba1c,
        between_visits=tuple(dict(b) for b in list(facts.get("betweenVisits", ()))[:4]),
        gaps=tuple(dict(g) for g in list(facts.get("notRecordedRecently", ()))[:2]),
    )
