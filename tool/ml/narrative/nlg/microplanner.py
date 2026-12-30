"""Stage 3: Microplanning — strict (severity, cause) grouping, dedup & budgeting.

All content selection, slot allocation, summary-area deduplication, and
LengthBudget decisions happen here so Stage 4 is a pure, stateless realizer.
"""

from __future__ import annotations

import hashlib
from collections import defaultdict
from itertools import combinations
from typing import Any, Sequence

from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    MedlinePlusIndex,
    load_medlineplus_index,
    resolve_summary_area,
)
from narrative.nlg.schema import (
    CauseId,
    Direction,
    LengthBudget,
    NormalizedObservation,
    ObservationCluster,
    ReportContentPlan,
    ReportMicroPlan,
    Severity,
    SummaryArea,
    VisitContentPlan,
    VisitMicroPlan,
)

MAX_REPORT_HIGHLIGHTS = 5
MAX_VISIT_QUESTIONS = 4


def _stable_seed(parts: Sequence[str]) -> int:
    digest = hashlib.sha256("|".join(parts).encode("utf-8")).digest()
    return int.from_bytes(digest[:4], "big")


def _count_mp_correlated_pairs(
    obs_list: Sequence[NormalizedObservation],
    mp_index: MedlinePlusIndex,
) -> int:
    count = 0
    for a, b in combinations(obs_list, 2):
        if mp_index.are_correlated(a.canonical_code, b.canonical_code):
            count += 1
    return count


def _choose_budget(obs_list: Sequence[NormalizedObservation], *, is_visit: bool) -> LengthBudget:
    n = len(obs_list)
    has_high = any(o.direction == Direction.HIGH for o in obs_list)
    has_low = any(o.direction == Direction.LOW for o in obs_list)
    has_abn = any(o.direction not in {Direction.HIGH, Direction.LOW} for o in obs_list)
    buckets = int(has_high) + int(has_low) + int(has_abn)
    if is_visit and (n >= 3 or (buckets >= 2 and n >= 3)):
        return LengthBudget.COMPACT
    if not is_visit and n >= 4:
        return LengthBudget.COMPACT
    return LengthBudget.STANDARD


def _build_cluster(
    severity: Severity,
    cause_id: CauseId,
    claimed: Sequence[NormalizedObservation],
    *,
    mp_index: MedlinePlusIndex,
    source_kind: str,
    is_visit: bool = False,
) -> ObservationCluster:
    high_bucket = tuple(sorted((o for o in claimed if o.direction == Direction.HIGH), key=lambda o: o.name.lower()))
    low_bucket = tuple(sorted((o for o in claimed if o.direction == Direction.LOW), key=lambda o: o.name.lower()))
    abnormal_bucket = tuple(
        sorted(
            (o for o in claimed if o.direction not in {Direction.HIGH, Direction.LOW}),
            key=lambda o: o.name.lower(),
        )
    )
    mp_corr = _count_mp_correlated_pairs(claimed, mp_index) > 0
    budget = _choose_budget(claimed, is_visit=is_visit)
    return ObservationCluster(
        severity=severity,
        cause_id=cause_id,
        high_bucket=high_bucket,
        low_bucket=low_bucket,
        abnormal_bucket=abnormal_bucket,
        medlineplus_correlated=mp_corr,
        source_kind=source_kind,
        budget=budget,
    )


def cluster_by_severity_and_cause(
    observations: Sequence[NormalizedObservation],
    *,
    severity: Severity,
    source_kind: str = "report",
    mp_index: MedlinePlusIndex | None = None,
    is_visit: bool = False,
) -> tuple[ObservationCluster, ...]:
    """Greedy set-cover clustering within a single severity tier.

    Guarantees each observation is claimed at most once (Edge Case #1), keeps
    severities strictly isolated (Edge Case #2), and keeps unrelated
    `OTHER_CLINICAL` analytes as singletons (never merged together).
    """
    if not observations:
        return ()
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    typed_obs: list[NormalizedObservation] = []
    other_obs: list[NormalizedObservation] = []
    for obs in observations:
        if obs.candidate_causes == (CauseId.OTHER_CLINICAL,):
            other_obs.append(obs)
        else:
            typed_obs.append(obs)

    uncovered = list(typed_obs)
    clusters: list[ObservationCluster] = []

    while uncovered:
        candidate_ids = sorted(
            {cid for obs in uncovered for cid in obs.candidate_causes if cid != CauseId.OTHER_CLINICAL},
            key=lambda cid: CAUSE_REGISTRY[cid].priority,
        )
        if not candidate_ids:
            other_obs.extend(uncovered)
            break

        best_cause: CauseId | None = None
        best_score: tuple[int, int, int, int] | None = None
        best_claimed: list[NormalizedObservation] = []

        for cid in candidate_ids:
            claimed = [obs for obs in uncovered if cid in obs.candidate_causes]
            mp_pairs = _count_mp_correlated_pairs(claimed, idx)
            primary_matches = sum(1 for obs in claimed if obs.primary_cause == cid)
            score = (len(claimed), mp_pairs, primary_matches, -CAUSE_REGISTRY[cid].priority)
            if best_score is None or score > best_score:
                best_score = score
                best_cause = cid
                best_claimed = claimed

        assert best_cause is not None
        clusters.append(
            _build_cluster(severity, best_cause, best_claimed, mp_index=idx, source_kind=source_kind, is_visit=is_visit)
        )
        claimed_ids = {id(o) for o in best_claimed}
        uncovered = [o for o in uncovered if id(o) not in claimed_ids]

    # Emit each unmapped analyte as its own singleton unless sharing the exact same MedlinePlus page.
    other_by_page: dict[str, list[NormalizedObservation]] = defaultdict(list)
    standalone_others: list[NormalizedObservation] = []
    for obs in other_obs:
        pid = idx.page_id_for(obs.canonical_code) if obs.canonical_code else None
        if pid:
            other_by_page[pid].append(obs)
        else:
            standalone_others.append(obs)
    for group in other_by_page.values():
        clusters.append(
            _build_cluster(severity, CauseId.OTHER_CLINICAL, group, mp_index=idx, source_kind=source_kind, is_visit=is_visit)
        )
    for obs in sorted(standalone_others, key=lambda o: o.name.lower()):
        clusters.append(
            _build_cluster(severity, CauseId.OTHER_CLINICAL, [obs], mp_index=idx, source_kind=source_kind, is_visit=is_visit)
        )

    clusters.sort(
        key=lambda c: (
            -int(c.medlineplus_correlated),
            -len(c.all_observations),
            CAUSE_REGISTRY[c.cause_id].priority,
            c.all_observations[0].name.lower() if c.all_observations else "",
        )
    )
    return tuple(clusters)


def _aggregate_summary_areas(clusters: Sequence[ObservationCluster]) -> tuple[SummaryArea, ...]:
    """Deduplicate summary areas by CauseId before selecting labels (prevents duplicates)."""
    grouped: dict[CauseId, list[NormalizedObservation]] = {}
    order: list[CauseId] = []
    for c in clusters:
        if c.cause_id not in grouped:
            grouped[c.cause_id] = []
            order.append(c.cause_id)
        grouped[c.cause_id].extend(c.all_observations)
    return tuple(resolve_summary_area(cid, grouped[cid]) for cid in order)


def _group_around_context(
    around_context: Sequence[dict[str, Any]],
    *,
    slots_left: int,
) -> tuple[tuple[str, tuple[dict[str, Any], ...]], ...]:
    if slots_left <= 0 or not around_context:
        return ()
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for item in around_context:
        win = str(item.get("window", "")).strip()
        grouped[win].append(item)
    raw_groups = [(win, tuple(items)) for win, items in grouped.items()]
    if len(raw_groups) <= slots_left:
        return tuple(raw_groups)
    kept = list(raw_groups[: slots_left - 1])
    merged_items = tuple(it for _, items in raw_groups[slots_left - 1 :] for it in items)
    kept.append(("", merged_items))
    return tuple(kept)


def plan_report_clusters(
    content_plan: ReportContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> ReportMicroPlan:
    """Build report_summary microplan with Stage 3 owning all slot & length budgeting."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    critical_clusters = cluster_by_severity_and_cause(
        content_plan.critical_observations,
        severity=Severity.CRITICAL,
        source_kind="report",
        mp_index=idx,
    )
    outside_clusters = cluster_by_severity_and_cause(
        content_plan.outside_observations,
        severity=Severity.OUTSIDE,
        source_kind="report",
        mp_index=idx,
    )

    crit_areas = _aggregate_summary_areas(critical_clusters)
    out_areas_all = _aggregate_summary_areas(outside_clusters)
    has_extra_out = len(out_areas_all) > 4
    out_areas = out_areas_all[:4] if not has_extra_out else out_areas_all[:3]

    crit_dirs = {o.direction for c in critical_clusters for o in c.all_observations if o.direction in {Direction.HIGH, Direction.LOW}}
    crit_direction = next(iter(crit_dirs)) if len(crit_dirs) == 1 else None

    all_abn_obs = [o for c in (*critical_clusters, *outside_clusters) for o in c.all_observations]
    qual_only = bool(all_abn_obs) and all(o.is_qualitative for o in all_abn_obs)

    all_clusters = list(critical_clusters) + list(outside_clusters)
    overflow: tuple[ObservationCluster, ...] = ()
    if len(all_clusters) > MAX_REPORT_HIGHLIGHTS:
        keep_count = MAX_REPORT_HIGHLIGHTS - 1
        overflow = tuple(all_clusters[keep_count:])
        all_clusters = all_clusters[:keep_count]

    used_slots = len(all_clusters) + (1 if overflow else 0)

    non_act_notes: tuple[NormalizedObservation, ...] = ()
    if not all_clusters and not overflow and content_plan.non_actionable_observations:
        non_act_notes = content_plan.non_actionable_observations[:2]
        used_slots += len(non_act_notes)

    improved: tuple[NormalizedObservation, ...] = ()
    if content_plan.improved_to_normal and used_slots < MAX_REPORT_HIGHLIGHTS:
        improved = content_plan.improved_to_normal
        used_slots += 1

    slots_left = min(2, MAX_REPORT_HIGHLIGHTS - used_slots)
    # Keep slot 1 for "No abnormal markers were flagged." when report is all normal and around exists.
    if not all_clusters and not overflow and not non_act_notes and not improved and content_plan.around_context:
        slots_left = min(slots_left, MAX_REPORT_HIGHLIGHTS - 1)
    around_groups = _group_around_context(content_plan.around_context, slots_left=slots_left)

    seed = _stable_seed([f"{o.canonical_code or o.name}:{o.value}:{o.severity.value}" for o in all_abn_obs] or [str(content_plan.total_count)])

    return ReportMicroPlan(
        total_count=content_plan.total_count,
        normal_count=content_plan.normal_count,
        unknown_count=content_plan.unknown_count,
        has_prior_results=content_plan.has_prior_results,
        critical_areas=crit_areas,
        critical_direction=crit_direction,
        outside_areas=out_areas,
        has_extra_outside_areas=has_extra_out,
        qualitative_only_abnormal=qual_only,
        clusters=tuple(all_clusters),
        overflow_clusters=overflow,
        non_actionable_note_items=non_act_notes,
        improved_to_normal=improved,
        around_groups=around_groups,
        seed=seed,
    )


def plan_visit_clusters(
    content_plan: VisitContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> VisitMicroPlan:
    """Build visit_prep microplan with strictly <= 4 questions and full extra-slot fill."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    crit_clusters = cluster_by_severity_and_cause(
        content_plan.critical_changes,
        severity=Severity.CRITICAL,
        source_kind="visit_change",
        mp_index=idx,
        is_visit=True,
    )
    out_clusters = cluster_by_severity_and_cause(
        content_plan.outside_changes,
        severity=Severity.OUTSIDE,
        source_kind="visit_change",
        mp_index=idx,
        is_visit=True,
    )
    unret_crit = [u for u in content_plan.unretested if u.severity == Severity.CRITICAL]
    unret_out = [u for u in content_plan.unretested if u.severity == Severity.OUTSIDE]
    unret_crit_clusters = cluster_by_severity_and_cause(
        unret_crit, severity=Severity.CRITICAL, source_kind="visit_unretested", mp_index=idx, is_visit=True
    )
    unret_out_clusters = cluster_by_severity_and_cause(
        unret_out, severity=Severity.OUTSIDE, source_kind="visit_unretested", mp_index=idx, is_visit=True
    )

    crit_all = (*crit_clusters, *unret_crit_clusters)
    shift_all = (*out_clusters,)
    unret_all = (*unret_out_clusters,)

    crit_areas = _aggregate_summary_areas(crit_all)
    shift_areas_all = _aggregate_summary_areas(shift_all)
    unret_areas_all = _aggregate_summary_areas(unret_all)
    # Remove any CauseId from unretested_areas already covered by shift_areas or crit_areas.
    covered_cids = {a.cause_id for a in crit_areas} | {a.cause_id for a in shift_areas_all}
    unret_areas_dedup = tuple(a for a in unret_areas_all if a.cause_id not in covered_cids)
    shift_areas_dedup = tuple(a for a in shift_areas_all if a.cause_id not in {c.cause_id for c in crit_areas})
    has_extra_areas = len(shift_areas_dedup) + len(unret_areas_dedup) > 4

    actionable_clusters = [*crit_clusters, *unret_crit_clusters, *out_clusters, *unret_out_clusters]
    merged_overflow: tuple[ObservationCluster, ...] = ()
    if len(actionable_clusters) > MAX_VISIT_QUESTIONS:
        keep_count = MAX_VISIT_QUESTIONS - 1
        merged_overflow = tuple(actionable_clusters[keep_count:])
        actionable_clusters = actionable_clusters[:keep_count]

    used_slots = len(actionable_clusters) + (1 if merged_overflow else 0)
    extra_slots: list[tuple[str, Any]] = []

    if content_plan.hba1c and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(("hba1c", content_plan.hba1c))
        used_slots += 1

    # Loop over ALL in-range trends and home metric changes while slots remain.
    for trend in content_plan.in_range_trends:
        if used_slots >= MAX_VISIT_QUESTIONS:
            break
        extra_slots.append(("trend", trend))
        used_slots += 1

    for home in content_plan.home_metric_changes:
        if used_slots >= MAX_VISIT_QUESTIONS:
            break
        extra_slots.append(("home", home))
        used_slots += 1

    for gap in content_plan.gaps:
        if used_slots >= MAX_VISIT_QUESTIONS:
            break
        extra_slots.append(("gap", gap))
        used_slots += 1

    if used_slots < MAX_VISIT_QUESTIONS and content_plan.between_visits:
        # Summarize up to 2 between-visit metrics without crowding out labs or trends.
        extra_slots.append(("between_visits", content_plan.between_visits[:2]))
        used_slots += 1

    if used_slots == 0:
        extra_slots.append(("routine", None))

    seed_parts = [
        f"{o.canonical_code or o.name}:{o.value}:{o.source_kind}"
        for c in (*actionable_clusters, *merged_overflow)
        for o in c.all_observations
    ]
    if not seed_parts:
        seed_parts = [f"{k}:{str(v)[:20]}" for k, v in extra_slots]
    seed = _stable_seed(seed_parts)

    return VisitMicroPlan(
        critical_areas=crit_areas,
        shift_areas=shift_areas_dedup,
        unretested_areas=unret_areas_dedup,
        has_extra_areas=has_extra_areas,
        question_clusters=tuple(actionable_clusters),
        merged_overflow_clusters=merged_overflow,
        extra_slots=tuple(extra_slots),
        seed=seed,
    )
