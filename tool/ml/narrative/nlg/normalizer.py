"""Stages 1 & 2: Observation normalization and content determination."""

from __future__ import annotations

import re
from typing import Any

from narrative.clinical_rules import classify_result_triage
from narrative.nlg.cause_registry import MedlinePlusIndex, load_medlineplus_index, resolve_candidate_causes
from narrative.nlg.schema import (
    ChangeDirection,
    Direction,
    NormalizedObservation,
    ReportContentPlan,
    Severity,
    VisitContentPlan,
)
from narrative.planner import _is_previous_out_of_range

_NUM_VALUE_RE = re.compile(r"^\s*[-+]?\d+(?:,\d{3})*(?:\.\d+)?\s*$")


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


def _status_to_direction(status: str, severity: Severity) -> Direction:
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
    previous_value: str | None,
) -> tuple[ChangeDirection, str]:
    if improved_to_normal:
        amt = str((raw_change or {}).get("amount", "")).strip()
        return ChangeDirection.IMPROVED_TO_NORMAL, amt
    if isinstance(raw_change, dict):
        d = str(raw_change.get("direction", "")).strip().lower()
        amt = str(raw_change.get("amount", "")).strip()
        if d == "up":
            return ChangeDirection.UP, amt
        if d == "down":
            return ChangeDirection.DOWN, amt
    if is_qualitative and previous_value is not None and severity in {Severity.CRITICAL, Severity.OUTSIDE}:
        return ChangeDirection.NEW_ABNORMAL, ""
    return ChangeDirection.SAME, ""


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
    date = str(item.get("date", "")).strip()

    tier = classify_result_triage(item)
    severity = _triage_to_severity(tier)
    direction = _status_to_direction(status, severity)
    is_qual = _is_qualitative_value(value)

    prev = item.get("previous")
    prev_val = str(prev["value"]).strip() if isinstance(prev, dict) and prev.get("value") is not None else None
    prev_date = str(prev["date"]).strip() if isinstance(prev, dict) and prev.get("date") is not None else None

    improved = severity == Severity.NORMAL and _is_previous_out_of_range(item)
    chg_dir, chg_amt = _resolve_change_direction(
        item.get("change") if isinstance(item.get("change"), dict) else None,
        is_qualitative=is_qual,
        improved_to_normal=improved,
        severity=severity,
        previous_value=prev_val,
    )

    candidate_causes, page_id = resolve_candidate_causes(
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
        previous_date=prev_date,
        change_direction=chg_dir,
        change_amount=chg_amt,
        is_qualitative=is_qual,
        improved_to_normal=improved,
        medlineplus_page_id=page_id,
        context=tuple(str(c) for c in item.get("context", ())),
        date=date,
        source_kind=source_kind,
    )


def normalize_visit_change(
    item: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> NormalizedObservation:
    """Stage 1: normalize a visit_prep change entry into a NormalizedObservation."""
    latest = item.get("latest") or {}
    prev = item.get("previous") or {}
    probe = {
        "test": item.get("test", ""),
        "canonicalCode": item.get("canonicalCode", ""),
        "panel": item.get("panel", "Other Results"),
        "value": latest.get("value", ""),
        "unit": latest.get("unit", ""),
        "range": latest.get("range", item.get("range", "")),
        "status": latest.get("status", item.get("status", "unknown")),
        "date": latest.get("date", ""),
        "previous": {
            "value": prev.get("value"),
            "date": prev.get("date"),
            "status": prev.get("status", "unknown"),
        },
        "change": item.get("change"),
        "context": item.get("context", ()),
    }
    return normalize_observation(probe, source_kind="visit_change", mp_index=mp_index)


def determine_report_content(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> ReportContentPlan:
    """Stage 2: split abnormal vs normal, collapsing normal readings into a count."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    raw_results = list(facts.get("results", ()))
    total_count = int(facts.get("resultCount", len(raw_results)))

    critical: list[NormalizedObservation] = []
    outside: list[NormalizedObservation] = []
    non_actionable: list[NormalizedObservation] = []
    improved: list[NormalizedObservation] = []
    normal_count = 0

    for raw in raw_results:
        obs = normalize_observation(raw, source_kind="report", mp_index=idx)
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

    all_normal = len(critical) == 0 and len(outside) == 0
    around = tuple(dict(line) for line in list(facts.get("aroundThisTest", ()))[:4])

    return ReportContentPlan(
        report=str(facts.get("report", "Lab Report")),
        date=str(facts.get("date", "")),
        total_count=total_count,
        normal_count=normal_count,
        all_normal_flag=all_normal,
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
) -> VisitContentPlan:
    """Stage 2: separate actionable visit changes/unretested from normal ones."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    period = facts.get("period", {})
    raw_changes = list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ()))

    critical: list[NormalizedObservation] = []
    outside: list[NormalizedObservation] = []
    improved: list[NormalizedObservation] = []
    normal_count = 0

    for raw in raw_changes:
        obs = normalize_visit_change(raw, mp_index=idx)
        if obs.severity == Severity.CRITICAL:
            critical.append(obs)
        elif obs.severity == Severity.OUTSIDE:
            outside.append(obs)
        elif obs.severity == Severity.NORMAL:
            normal_count += 1
            if obs.improved_to_normal:
                improved.append(obs)

    unretested: list[NormalizedObservation] = []
    for raw_u in facts.get("unretested", ()):
        obs_u = normalize_observation(raw_u, source_kind="visit_unretested", mp_index=idx)
        if obs_u.severity in {Severity.CRITICAL, Severity.OUTSIDE}:
            unretested.append(obs_u)

    return VisitContentPlan(
        period_start=str(period.get("start", "")),
        period_end=str(period.get("end", "")),
        critical_changes=tuple(critical),
        outside_changes=tuple(outside),
        normal_changes_count=normal_count,
        improved_changes=tuple(improved),
        unretested=tuple(unretested),
        in_range_trends=tuple(dict(t) for t in list(facts.get("inRangeTrends", ()))[:3]),
        home_metric_changes=tuple(dict(h) for h in list(facts.get("homeMetricChanges", ()))[:3]),
        hba1c=dict(facts["hba1c"]) if isinstance(facts.get("hba1c"), dict) else None,
        between_visits=tuple(dict(b) for b in list(facts.get("betweenVisits", ()))[:4]),
        gaps=tuple(dict(g) for g in list(facts.get("notRecordedRecently", ()))[:2]),
    )
