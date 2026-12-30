"""Stage 3: Microplanning — strict (severity, cause) grouping, aggregation & RST gating.

Adopts B1 (syntactic aggregation), B2 (RST nucleus-satellite gating on
`betweenVisits` and `aroundThisTest`), and B3 (UI-adjacent Gricean LengthBudget).
"""

from __future__ import annotations

import hashlib
from collections import defaultdict
from itertools import combinations
from typing import Any, Sequence

from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    MedlinePlusIndex,
    is_urine_glycemic_observation,
    load_medlineplus_index,
    resolve_summary_area,
)
from narrative.nlg.schema import (
    AroundContextItem,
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
    return sum(
        1
        for a, b in combinations(obs_list, 2)
        if mp_index.are_correlated(a.canonical_code, b.canonical_code)
    )


def _build_cluster(
    severity: Severity,
    cause_id: CauseId,
    claimed: Sequence[NormalizedObservation],
    *,
    mp_index: MedlinePlusIndex,
    source_kind: str,
    budget: LengthBudget = LengthBudget.STANDARD,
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
) -> tuple[ObservationCluster, ...]:
    """Greedy set-cover clustering within a single severity tier.

    Guarantees each observation is claimed at most once (Edge Case #1), keeps
    severities strictly isolated (Edge Case #2), and keeps unrelated
    `OTHER_CLINICAL` analytes as singletons.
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
            if cid == CauseId.GLYCEMIC_CONTROL and any(
                not is_urine_glycemic_observation(o) and o.direction == Direction.LOW
                for o in claimed
            ):
                claimed = [o for o in claimed if not is_urine_glycemic_observation(o)]
            if not claimed:
                continue
            mp_pairs = _count_mp_correlated_pairs(claimed, idx)
            primary_matches = sum(1 for obs in claimed if obs.primary_cause == cid)
            score = (len(claimed), mp_pairs, primary_matches, -CAUSE_REGISTRY[cid].priority)
            if best_score is None or score > best_score:
                best_score = score
                best_cause = cid
                best_claimed = claimed

        assert best_cause is not None
        clusters.append(
            _build_cluster(severity, best_cause, best_claimed, mp_index=idx, source_kind=source_kind)
        )
        claimed_ids = {id(o) for o in best_claimed}
        uncovered = [o for o in uncovered if id(o) not in claimed_ids]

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
            _build_cluster(severity, CauseId.OTHER_CLINICAL, group, mp_index=idx, source_kind=source_kind)
        )
    for obs in sorted(standalone_others, key=lambda o: o.name.lower()):
        clusters.append(
            _build_cluster(severity, CauseId.OTHER_CLINICAL, [obs], mp_index=idx, source_kind=source_kind)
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
    grouped: dict[CauseId, list[NormalizedObservation]] = {}
    order: list[CauseId] = []
    for c in clusters:
        if c.cause_id not in grouped:
            grouped[c.cause_id] = []
            order.append(c.cause_id)
        grouped[c.cause_id].extend(c.all_observations)
    return tuple(resolve_summary_area(cid, grouped[cid]) for cid in order)


def _with_budget(cluster: ObservationCluster, budget: LengthBudget) -> ObservationCluster:
    return ObservationCluster(
        severity=cluster.severity,
        cause_id=cluster.cause_id,
        high_bucket=cluster.high_bucket,
        low_bucket=cluster.low_bucket,
        abnormal_bucket=cluster.abnormal_bucket,
        medlineplus_correlated=cluster.medlineplus_correlated,
        source_kind=cluster.source_kind,
        budget=budget,
    )


def plan_report_clusters(
    content_plan: ReportContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> ReportMicroPlan:
    """Build report_summary microplan with B1-B3 brevity & RST salience gating."""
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
    # Dedup outside_areas against critical_areas ONLY when exact (cause_id, label) matches
    # (so critical WBC + outside Hemoglobin keeps "with another flagged area below").
    crit_keys = {(a.cause_id, a.label) for a in crit_areas}
    out_areas_distinct = tuple(a for a in out_areas_all if (a.cause_id, a.label) not in crit_keys)
    has_extra_out = len(out_areas_distinct) > 4
    out_areas = out_areas_distinct[:4] if not has_extra_out else out_areas_distinct[:3]

    # Only report critically high/low when ALL critical observations share that exact direction.
    all_crit_obs = [o for c in critical_clusters for o in c.all_observations]
    if all_crit_obs and all(o.direction == Direction.HIGH for o in all_crit_obs):
        crit_direction: Direction | None = Direction.HIGH
    elif all_crit_obs and all(o.direction == Direction.LOW for o in all_crit_obs):
        crit_direction = Direction.LOW
    else:
        crit_direction = None

    all_abn_obs = [o for c in (*critical_clusters, *outside_clusters) for o in c.all_observations]
    qual_only = bool(all_abn_obs) and all(o.is_qualitative for o in all_abn_obs)

    # B3 Gricean budget: single-cluster reports keep full ref ranges; busy reports compact non-criticals.
    total_cluster_count = len(critical_clusters) + len(outside_clusters)
    budgeted_crit = tuple(_with_budget(c, LengthBudget.STANDARD) for c in critical_clusters)
    budgeted_out = tuple(
        _with_budget(
            c,
            LengthBudget.COMPACT if (total_cluster_count >= 2 or len(c.all_observations) >= 2) else LengthBudget.STANDARD,
        )
        for c in outside_clusters
    )

    all_clusters = [*budgeted_crit, *budgeted_out]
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

    notable_shifts: tuple[NormalizedObservation, ...] = ()
    if content_plan.notable_in_range_shifts and used_slots < MAX_REPORT_HIGHLIGHTS:
        notable_shifts = content_plan.notable_in_range_shifts
        used_slots += 1

    # B2 RST salience gating: suppress aroundThisTest satellites on critical or multi-cluster reports.
    # Otherwise aggregate into 1 crisp context bullet.
    around_groups: tuple[tuple[str, tuple[AroundContextItem, ...]], ...] = ()
    if (
        content_plan.around_context
        and not critical_clusters
        and total_cluster_count <= 1
        and used_slots < MAX_REPORT_HIGHLIGHTS
    ):
        around_groups = (("", content_plan.around_context),)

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
        notable_in_range_shifts=notable_shifts,
        around_groups=around_groups,
        seed=seed,
    )


def _extra_slot_seed(kind: str, payload: Any) -> str:
    if kind == "hba1c":
        return f"hba1c:{payload.hba1c_percent}:{payload.date}"
    if kind == "trends":
        return "trends:" + ",".join(t.canonical_code or t.test for t in payload)
    if kind == "homes":
        return "homes:" + ",".join(f"{h.metric}:{h.current_average}" for h in payload)
    if kind == "between_visits":
        return "between_visits:" + ",".join(f"{b.metric}:{b.average}" for b in payload)
    if kind == "gap":
        return f"gap:{payload.metric}:{payload.last_reading}"
    return kind


def plan_visit_clusters(
    content_plan: VisitContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> VisitMicroPlan:
    """Build visit_prep microplan with B1 aggregation, B2 RST gating & exact summary coverage."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    crit_clusters = cluster_by_severity_and_cause(
        content_plan.critical_changes,
        severity=Severity.CRITICAL,
        source_kind="visit_change",
        mp_index=idx,
    )
    out_clusters = cluster_by_severity_and_cause(
        content_plan.outside_changes,
        severity=Severity.OUTSIDE,
        source_kind="visit_change",
        mp_index=idx,
    )
    unret_crit = [u for u in content_plan.unretested if u.severity == Severity.CRITICAL]
    unret_out = [u for u in content_plan.unretested if u.severity == Severity.OUTSIDE]
    unret_crit_clusters = cluster_by_severity_and_cause(
        unret_crit, severity=Severity.CRITICAL, source_kind="visit_unretested", mp_index=idx
    )
    unret_out_clusters_raw = cluster_by_severity_and_cause(
        unret_out, severity=Severity.OUTSIDE, source_kind="visit_unretested", mp_index=idx
    )

    crit_all = (*crit_clusters, *unret_crit_clusters)
    crit_areas = _aggregate_summary_areas(crit_all)
    shift_areas_all = _aggregate_summary_areas(out_clusters)
    unret_areas_all = _aggregate_summary_areas(unret_out_clusters_raw)

    # Dedup strictly by (cause_id, label) so distinct sibling analytes stay visible in SUMMARY.
    crit_keys = {(a.cause_id, a.label) for a in crit_areas}
    shift_areas_dedup = tuple(a for a in shift_areas_all if (a.cause_id, a.label) not in crit_keys)
    higher_keys = crit_keys | {(a.cause_id, a.label) for a in shift_areas_dedup}
    unret_areas_dedup = tuple(a for a in unret_areas_all if (a.cause_id, a.label) not in higher_keys)

    has_additional_critical_others = bool(crit_areas) and bool(shift_areas_dedup or unret_areas_dedup)
    has_extra_areas = len(shift_areas_dedup) + len(unret_areas_dedup) > 4

    # B1 aggregation: merge >=2 non-critical unretested items across causes into 1 recheck question
    # so routine follow-ups stay compact and leave room for shifts/HbA1c.
    if len(unret_out) >= 2:
        unret_out_clusters: tuple[ObservationCluster, ...] = (
            _build_cluster(
                Severity.OUTSIDE,
                unret_out[0].primary_cause if len({u.primary_cause for u in unret_out}) == 1 else CauseId.OTHER_CLINICAL,
                unret_out,
                mp_index=idx,
                source_kind="visit_unretested",
                budget=LengthBudget.COMPACT if len(unret_out) >= 3 else LengthBudget.STANDARD,
            ),
        )
    else:
        unret_out_clusters = unret_out_clusters_raw

    raw_actionable = [*crit_clusters, *unret_crit_clusters, *out_clusters, *unret_out_clusters]
    actionable_clusters = [
        _with_budget(
            c,
            LengthBudget.COMPACT if len(c.all_observations) >= 3 else c.budget,
        )
        for c in raw_actionable
    ]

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

    # B1 aggregation: collapse multiple in-range trends into 1 concise slot.
    if content_plan.in_range_trends and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(("trends", content_plan.in_range_trends[:2]))
        used_slots += 1

    # B1 aggregation: collapse multiple home metric changes into 1 concise slot.
    if content_plan.home_metric_changes and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(("homes", content_plan.home_metric_changes[:2]))
        used_slots += 1

    # B2 RST gating: suppress gaps on critical visits.
    if not crit_all and content_plan.gaps and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(("gap", content_plan.gaps[0]))
        used_slots += 1

    # B2 RST gating: emit betweenVisits ONLY on quiet / low-load visits with no home changes or actionable labs.
    if (
        not crit_all
        and not actionable_clusters
        and not merged_overflow
        and not content_plan.home_metric_changes
        and content_plan.between_visits
        and used_slots < MAX_VISIT_QUESTIONS
    ):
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
        seed_parts = [_extra_slot_seed(k, v) for k, v in extra_slots]
    seed = _stable_seed(seed_parts)

    return VisitMicroPlan(
        critical_areas=crit_areas,
        has_additional_critical_others=has_additional_critical_others,
        shift_areas=shift_areas_dedup,
        unretested_areas=unret_areas_dedup,
        has_extra_areas=has_extra_areas,
        question_clusters=tuple(actionable_clusters),
        merged_overflow_clusters=merged_overflow,
        extra_slots=tuple(extra_slots),
        seed=seed,
    )
