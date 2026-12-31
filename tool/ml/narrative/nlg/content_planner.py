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
    _RANGE_LOWER_RE,
    _RANGE_PAIR_RE,
    _RANGE_UPPER_RE,
    _is_high_only,
    _is_low_only,
    is_hdl,
    parse_numeric_bound,
    to_canonical_value,
)
from narrative.nlg.cause_registry import (
    MedlinePlusIndex,
    load_medlineplus_index,
)
from narrative.nlg.normalizer import (
    _are_units_canonically_comparable,
    context_key,
    is_abnormal_vital,
    metric_dedup_key,
    normalize_home_metric,
    normalize_observation,
    normalize_visit_change,
    parse_fact_date,
    parse_period_end_date,
)
from narrative.nlg.schema import (
    AroundContextItem,
    BetweenVisitMetric,
    CauseId,
    Hba1cDiscordance,
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    NormalizedObservation,
    ObservationSourceKind,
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
    if obs.previous_value is None or not obs.range_text:
        return False
    prev_raw, p_kind = parse_numeric_bound(obs.previous_value)
    curr_raw, c_kind = parse_numeric_bound(obs.value)
    if prev_raw is None or curr_raw is None or p_kind != "exact" or c_kind != "exact" or prev_raw <= 0:
        return False

    code = obs.canonical_code
    name_l = obs.name.lower()
    prev, curr, comparable = _are_units_canonically_comparable(
        code, name_l, prev_raw, obs.previous_unit, curr_raw, obs.unit
    )
    if not comparable or prev <= 0:
        return False
    # Range text is authored in current unit; convert prev into current unit when needed.
    if obs.previous_unit and obs.unit and obs.previous_unit.strip().lower() != obs.unit.strip().lower():
        c_one, c_ok = to_canonical_value(code, name_l, 1.0, obs.unit.lower())
        if not c_ok or c_one == 0.0:
            return False
        prev_in_curr = prev / c_one
        curr_in_curr = curr_raw
    else:
        prev_in_curr = prev_raw
        curr_in_curr = curr_raw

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
        if abs(curr_in_curr - prev_in_curr) / span < _NOTABLE_SHIFT_MIN_SPAN_FRAC:
            return False
        if curr_in_curr < prev_in_curr and not high_only and lo <= curr_in_curr and (curr_in_curr - lo) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * span:
            return True
        if curr_in_curr > prev_in_curr and not low_only and curr_in_curr <= hi and (hi - curr_in_curr) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * span:
            return True
        return False

    if abs(curr_in_curr - prev_in_curr) / abs(prev_in_curr) < _NOTABLE_SHIFT_MIN_REL:
        return False

    m_up = _RANGE_UPPER_RE.match(rng)
    if m_up and not low_only:
        hi = float(m_up.group(2).replace(",", ""))
        return hi > 0 and curr_in_curr > prev_in_curr and curr_in_curr <= hi and (hi - curr_in_curr) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * hi

    m_lo = _RANGE_LOWER_RE.match(rng)
    if m_lo and not high_only:
        lo = float(m_lo.group(2).replace(",", ""))
        return lo > 0 and curr_in_curr < prev_in_curr and lo <= curr_in_curr and (curr_in_curr - lo) <= _NOTABLE_SHIFT_MAX_EDGE_FRAC * lo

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
    if d == "down" and _is_high_only(code, name_l):
        return True
    if d == "up" and _is_low_only(code, name_l):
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

    # Two-sided trends moving toward the reference midpoint and ending >25% away from the target limit.
    if d in {"up", "down"} and trend.range_text and len(trend.points) >= 2:
        m_pair = _RANGE_PAIR_RE.match(trend.range_text.strip())
        if m_pair:
            lo = float(m_pair.group(1).replace(",", ""))
            hi = float(m_pair.group(2).replace(",", ""))
            span = hi - lo
            if span > 0:
                p_val, p_kind = parse_numeric_bound(trend.points[0].value)
                c_val, c_kind = parse_numeric_bound(trend.points[-1].value)
                if p_val is not None and c_val is not None and p_kind == "exact" and c_kind == "exact":
                    mid = (lo + hi) / 2.0
                    moving_toward_mid = abs(c_val - mid) < abs(p_val - mid)
                    if moving_toward_mid:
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
    notable_shifts: list[NormalizedObservation] = []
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
            elif not critical and _is_notable_in_range_shift(obs):
                notable_shifts.append(obs)
        else:
            unknown_count += 1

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
        notable_in_range_shifts=tuple(notable_shifts),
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

    unretested: list[NormalizedObservation] = []
    seen_unret: set[str] = set()
    for raw_u in facts.get("unretested", ()):
        obs_u = normalize_observation(raw_u, source_kind=ObservationSourceKind.VISIT_UNRETESTED, mp_index=idx)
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
            and not _is_favorable_or_midrange_trend(trend := InRangeTrend.from_dict(raw_t))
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
    covered_metric_keys = _expand_bp_coverage(
        all_home_keys | {metric_dedup_key(b.metric) for b in between_filtered}
    )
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
    )
