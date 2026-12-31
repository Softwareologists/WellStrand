"""Stage 2: Content determination — signal-to-noise filtering and clinical gating.

Pure Python with zero ML dependencies, mirroring WellStrand's future
`content_planner.dart`. Consumes Stage 1 normalized observations/vitals and
emits `ReportContentPlan` / `VisitContentPlan` containing ONLY selected items.
"""

from __future__ import annotations

from datetime import date
from typing import Any

from narrative.clinical_rules import (
    EXTREME_HIGH_HDL_MG_DL,
    from_canonical_value,
    is_hdl,
    normalize_unit,
    parse_numeric_bound,
    to_canonical_value,
)
from narrative.nlg.cause_registry import (
    MedlinePlusIndex,
    load_medlineplus_index,
)
from narrative.nlg.normalizer import (
    are_units_canonically_comparable,
    context_key,
    is_abnormal_vital,
    metric_dedup_key,
    normalize_home_metric,
    normalize_in_range_trend,
    normalize_observation,
    normalize_visit_change,
    parse_fact_date,
    parse_period_end_date,
)
from narrative.nlg.schema import (
    AroundContextItem,
    BetweenVisitMetric,
    CauseId,
    ClinicalPolarity,
    Hba1cDiscordance,
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    NormalizedObservation,
    ObservationSourceKind,
    RangeKind,
    ReportContentPlan,
    Severity,
    TrackingGap,
    VisitContentPlan,
)

_RETEST_AFTER_DAYS = 90
_NOTABLE_SHIFT_MIN_REL = 0.30
_NOTABLE_SHIFT_MIN_SPAN_FRAC = 0.45
_NOTABLE_SHIFT_MAX_EDGE_FRAC = 0.15
_TREND_MIDRANGE_SAFE_EDGE_FRAC = 0.25


def _is_notable_in_range_shift(obs: NormalizedObservation) -> bool:
    """Return True if a normal repeat moved substantially toward & within 15% of its limit.

    Uses span-fraction (>=45% of span) for paired ranges so narrow-span analytes
    (Na, Ca, K, Hgb) can fire, and relative change (>=30%) for one-sided ranges.
    """
    if obs.severity != Severity.NORMAL or obs.improved_to_normal or obs.is_qualitative:
        return False
    pr = obs.parsed_range
    if obs.previous_value is None or pr.kind == RangeKind.NONE:
        return False
    prev_raw, p_kind = parse_numeric_bound(obs.previous_value)
    curr_raw, c_kind = parse_numeric_bound(obs.value)
    if prev_raw is None or curr_raw is None or p_kind != "exact" or c_kind != "exact" or prev_raw <= 0:
        return False

    code = obs.canonical_code
    name_l = obs.name.lower()
    prev_canon, curr_canon, comparable = are_units_canonically_comparable(
        code, name_l, prev_raw, obs.previous_unit, curr_raw, obs.unit
    )
    if not comparable or prev_canon <= 0:
        return False
    # Convert values into the reference range's unit (defaults to current unit when range omits one).
    target_unit = pr.unit or obs.unit
    if target_unit and obs.previous_unit and normalize_unit(obs.previous_unit) != normalize_unit(target_unit):
        prev_in_rng, p_ok = from_canonical_value(code, name_l, prev_canon, target_unit.lower())
        if not p_ok:
            return False
    else:
        prev_in_rng = prev_raw
    if target_unit and obs.unit and normalize_unit(obs.unit) != normalize_unit(target_unit):
        curr_in_rng, c_ok = from_canonical_value(code, name_l, curr_canon, target_unit.lower())
        if not c_ok:
            return False
    else:
        curr_in_rng = curr_raw

    high_only = obs.polarity == ClinicalPolarity.HIGH_ONLY
    low_only = obs.polarity == ClinicalPolarity.LOW_ONLY

    if pr.kind == RangeKind.PAIR and pr.low is not None and pr.high is not None:
        lo, hi = pr.low, pr.high
        span = hi - lo
        if span <= 0:
            return False
        if abs(curr_in_rng - prev_in_rng) / span < _NOTABLE_SHIFT_MIN_SPAN_FRAC:
            return False
        if curr_in_rng < prev_in_rng and not high_only and lo <= curr_in_rng and (curr_in_rng - lo) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * span:
            return True
        if curr_in_rng > prev_in_rng and not low_only and curr_in_rng <= hi and (hi - curr_in_rng) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * span:
            return True
        return False

    if prev_in_rng == 0 or abs(curr_in_rng - prev_in_rng) / abs(prev_in_rng) < _NOTABLE_SHIFT_MIN_REL:
        return False

    if pr.kind == RangeKind.UPPER and pr.high is not None and not low_only:
        hi = pr.high
        return hi > 0 and curr_in_rng > prev_in_rng and curr_in_rng <= hi and (hi - curr_in_rng) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * hi

    if pr.kind == RangeKind.LOWER and pr.low is not None and not high_only:
        lo = pr.low
        return lo > 0 and curr_in_rng < prev_in_rng and lo <= curr_in_rng and (curr_in_rng - lo) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * lo

    return False


def _filter_around_context(
    raw_items: list[Any],
    flagged_obs: list[NormalizedObservation],
    *,
    has_critical: bool,
) -> tuple[AroundContextItem, ...]:
    """Keep only abnormal vitals or relevant confounders (e.g., cycle_day for CBC/urine blood).

    Suppresses context entirely on all-normal reports (no abnormal lab to elaborate on)
    and on critical reports (do not dilute urgent findings).
    """
    if has_critical or not flagged_obs:
        return ()
    items = [AroundContextItem.from_dict(x) for x in raw_items if isinstance(x, dict)]
    if not items:
        return ()
    allow_cycle_day = any(
        (
            CauseId.HEMATOLOGIC_CELLS in obs.candidate_causes
            or CauseId.IRON_STUDIES in obs.candidate_causes
            or obs.canonical_code == "5794-3"
            or "urine blood" in obs.name.lower()
        )
        for obs in flagged_obs
    )
    return tuple(
        it
        for it in items
        if is_abnormal_vital(it) or (allow_cycle_day and context_key(it.label) == "cycle_day")
    )


def _is_favorable_or_midrange_trend(trend: InRangeTrend) -> bool:
    """Drop favorable one-sided drifts AND two-sided drifts settling safely toward mid-range."""
    d = trend.direction.strip().lower()
    code = trend.canonical_code.strip()
    name_l = trend.test.strip().lower()
    if d == "down" and trend.polarity == ClinicalPolarity.HIGH_ONLY:
        return True
    if d == "up" and trend.polarity == ClinicalPolarity.LOW_ONLY:
        if is_hdl(code, name_l):
            # Fail safe: only drop upward HDL when upper-bounded <= 100 mg/dL.
            if not trend.points:
                return False
            latest_pt = trend.points[-1]
            latest_val, kind = parse_numeric_bound(latest_pt.value)
            if latest_val is None or kind not in {"exact", "lt", "lte"}:
                return False
            latest_unit = (latest_pt.unit or trend.unit).strip().lower()
            canon_hdl, compat = to_canonical_value(code, name_l, latest_val, latest_unit)
            if not compat:
                return False
            return canon_hdl <= EXTREME_HIGH_HDL_MG_DL
        return True

    # Two-sided trends moving toward the reference midpoint on the same side of midpoint
    # and ending >25% away from the target limit. Never suppress midpoint-crossing swings
    # or adverse moves on one-sided analytes.
    pr = trend.parsed_range
    if (
        trend.polarity == ClinicalPolarity.TWO_SIDED
        and d in {"up", "down"}
        and pr.kind == RangeKind.PAIR
        and pr.low is not None
        and pr.high is not None
        and len(trend.points) >= 2
    ):
        lo, hi = pr.low, pr.high
        span = hi - lo
        if span > 0:
            p_raw, p_kind = parse_numeric_bound(trend.points[0].value)
            c_raw, c_kind = parse_numeric_bound(trend.points[-1].value)
            if p_raw is not None and c_raw is not None and p_kind == "exact" and c_kind == "exact":
                p_unit = (trend.points[0].unit or trend.unit).strip()
                c_unit = (trend.points[-1].unit or trend.unit).strip()
                p_canon, c_canon, comparable = are_units_canonically_comparable(
                    code, name_l, p_raw, p_unit, c_raw, c_unit
                )
                if not comparable:
                    return False
                target_unit = pr.unit or c_unit
                if target_unit and p_unit and normalize_unit(p_unit) != normalize_unit(target_unit):
                    p_val, p_ok = from_canonical_value(code, name_l, p_canon, target_unit.lower())
                    if not p_ok:
                        return False
                else:
                    p_val = p_raw
                if target_unit and c_unit and normalize_unit(c_unit) != normalize_unit(target_unit):
                    c_val, c_ok = from_canonical_value(code, name_l, c_canon, target_unit.lower())
                    if not c_ok:
                        return False
                else:
                    c_val = c_raw
                mid = (lo + hi) / 2.0
                same_side = (p_val - mid) * (c_val - mid) >= 0
                moving_toward_mid = abs(c_val - mid) < abs(p_val - mid)
                if same_side and moving_toward_mid:
                    edge_dist = (hi - c_val) if d == "up" else (c_val - lo)
                    if edge_dist > _TREND_MIDRANGE_SAFE_EDGE_FRAC * span:
                        return True
    return False


def _expand_bp_coverage(keys: set[str]) -> set[str]:
    """Generic 'bp' covers 'diastolic_bp' for cross-section dedup."""
    if "bp" in keys:
        return keys | {"diastolic_bp"}
    return keys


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
    normal_candidates: list[NormalizedObservation] = []
    normal_count = 0
    unknown_count = 0
    has_prior = False

    for raw in raw_results:
        obs = normalize_observation(raw, source_kind=ObservationSourceKind.REPORT, mp_index=idx)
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
                normal_candidates.append(obs)
        else:
            unknown_count += 1

    notable_shifts = (
        ()
        if critical
        else tuple(obs for obs in normal_candidates if _is_notable_in_range_shift(obs))
    )

    # Stage 2 rule: suppress non-actionable notes when actionable abnormal labs exist.
    selected_non_actionable: tuple[NormalizedObservation, ...] = (
        () if (critical or outside) else tuple(non_actionable)
    )

    around = _filter_around_context(
        list(facts.get("aroundThisTest", ())),
        [*outside, *notable_shifts],
        has_critical=bool(critical),
    )

    return ReportContentPlan(
        total_count=total_count,
        normal_count=normal_count,
        unknown_count=unknown_count,
        has_prior_results=has_prior,
        critical_observations=tuple(critical),
        outside_observations=tuple(outside),
        non_actionable_observations=selected_non_actionable,
        improved_to_normal=tuple(improved),
        around_context=around,
        notable_in_range_shifts=notable_shifts,
    )


def determine_visit_content(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    today: date | None = None,
) -> VisitContentPlan:
    """Stage 2: separate actionable visit changes/unretested and filter low-signal noise."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    effective_today = today if today is not None else parse_period_end_date(facts.get("period"))
    raw_changes = list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ()))

    critical: list[NormalizedObservation] = []
    outside: list[NormalizedObservation] = []
    non_actionable_count = 0
    change_keys: set[str] = set()

    for raw in raw_changes:
        obs = normalize_visit_change(raw, mp_index=idx)
        if obs.canonical_code:
            change_keys.add(f"c:{obs.canonical_code}")
        if obs.name:
            change_keys.add(f"n:{obs.name.lower()}")
        if obs.severity == Severity.CRITICAL:
            critical.append(obs)
        elif obs.severity == Severity.OUTSIDE:
            outside.append(obs)
        elif obs.severity == Severity.NON_ACTIONABLE:
            non_actionable_count += 1

    unretested: list[NormalizedObservation] = []
    seen_unret: set[str] = set()
    for raw_u in facts.get("unretested", ()):
        obs_u = normalize_observation(raw_u, source_kind=ObservationSourceKind.VISIT_UNRETESTED, mp_index=idx)
        if obs_u.severity == Severity.NON_ACTIONABLE:
            non_actionable_count += 1
            continue
        if obs_u.severity not in {Severity.CRITICAL, Severity.OUTSIDE}:
            continue
        code_k = f"c:{obs_u.canonical_code}" if obs_u.canonical_code else ""
        name_k = f"n:{obs_u.name.lower()}" if obs_u.name else ""
        if (code_k and code_k in change_keys) or (name_k and name_k in change_keys):
            continue
        if (code_k and code_k in seen_unret) or (name_k and name_k in seen_unret):
            continue
        # Never suppress CRITICAL unretested labs via the 90-day routine retest window.
        if obs_u.severity != Severity.CRITICAL and effective_today is not None and obs_u.date:
            parsed_d = parse_fact_date(obs_u.date)
            if parsed_d is not None and (effective_today - parsed_d).days <= _RETEST_AFTER_DAYS:
                continue
        if code_k:
            seen_unret.add(code_k)
        if name_k:
            seen_unret.add(name_k)
        unretested.append(obs_u)

    has_critical_labs = bool(critical) or any(u.severity == Severity.CRITICAL for u in unretested)
    has_actionable_labs = bool(critical or outside or unretested)
    has_non_actionable_only_labs = (non_actionable_count > 0) and not has_actionable_labs

    raw_hba1c = facts.get("hba1c") if isinstance(facts.get("hba1c"), dict) else None
    hba1c = (
        Hba1cDiscordance.from_dict(raw_hba1c)
        if raw_hba1c is not None and raw_hba1c.get("exceedsMargin", True) is not False
        else None
    )

    trends_filtered = (
        ()
        if has_critical_labs
        else tuple(
            trend
            for raw_t in facts.get("inRangeTrends", ())
            if isinstance(raw_t, dict)
            and not _is_favorable_or_midrange_trend(trend := normalize_in_range_trend(raw_t))
        )
    )

    all_home_changes = tuple(
        normalize_home_metric(HomeMetricChange.from_dict(h))
        for h in facts.get("homeMetricChanges", ())
        if isinstance(h, dict)
    )
    if has_critical_labs:
        home_changes = tuple(h for h in all_home_changes if h.is_clinically_salient and h.is_high_acuity_vital)
    elif has_actionable_labs:
        home_changes = tuple(
            h
            for h in all_home_changes
            if h.is_clinically_salient and h.polarity != HomeMetricPolarity.BENIGN_IMPROVEMENT
        )
    else:
        home_changes = all_home_changes

    all_home_keys = _expand_bp_coverage({metric_dedup_key(h.metric) for h in all_home_changes})
    raw_between_keys = {
        metric_dedup_key(str(b.get("metric", "")))
        for b in facts.get("betweenVisits", ())
        if isinstance(b, dict)
    }
    is_quiet_visit = (
        not has_actionable_labs
        and hba1c is None
        and not trends_filtered
        and not home_changes
    )
    between_filtered = (
        tuple(
            BetweenVisitMetric.from_dict(b)
            for b in facts.get("betweenVisits", ())
            if isinstance(b, dict) and metric_dedup_key(str(b.get("metric", ""))) not in all_home_keys
        )
        if is_quiet_visit
        else ()
    )
    covered_metric_keys = _expand_bp_coverage(all_home_keys | raw_between_keys)
    gaps_filtered = (
        ()
        if has_critical_labs
        else tuple(
            TrackingGap.from_dict(g)
            for g in facts.get("notRecordedRecently", ())
            if isinstance(g, dict) and metric_dedup_key(str(g.get("metric", ""))) not in covered_metric_keys
        )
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
        has_non_actionable_only_labs=has_non_actionable_only_labs,
    )
