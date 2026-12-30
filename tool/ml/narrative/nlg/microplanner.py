"""Stage 3: Microplanning — strict (severity, cause) grouping with greedy set-cover."""

from __future__ import annotations

from collections import defaultdict
from itertools import combinations
from typing import Sequence

from narrative.nlg.cause_registry import CAUSE_REGISTRY, MedlinePlusIndex, load_medlineplus_index
from narrative.nlg.schema import (
    CauseId,
    Certainty,
    Direction,
    NormalizedObservation,
    ObservationCluster,
    ReportContentPlan,
    ReportMicroPlan,
    Severity,
    VisitContentPlan,
    VisitMicroPlan,
)

MAX_REPORT_HIGHLIGHTS = 5
MAX_VISIT_QUESTIONS = 4


def _count_mp_correlated_pairs(
    obs_list: Sequence[NormalizedObservation],
    mp_index: MedlinePlusIndex,
) -> int:
    count = 0
    for a, b in combinations(obs_list, 2):
        if mp_index.are_correlated(a.canonical_code, b.canonical_code):
            count += 1
    return count


def _assign_certainty(
    severity: Severity,
    obs_list: Sequence[NormalizedObservation],
    *,
    mp_correlated: bool,
) -> Certainty:
    if severity == Severity.CRITICAL or len(obs_list) >= 2 or mp_correlated:
        return Certainty.HIGH
    only = obs_list[0]
    if len(only.candidate_causes) > 1 or only.is_qualitative:
        return Certainty.TENTATIVE
    return Certainty.MODERATE


def _build_cluster(
    severity: Severity,
    cause_id: CauseId,
    claimed: Sequence[NormalizedObservation],
    *,
    mp_index: MedlinePlusIndex,
    source_kind: str,
) -> ObservationCluster:
    high_bucket = tuple(sorted((o for o in claimed if o.direction == Direction.HIGH), key=lambda o: o.name.lower()))
    low_bucket = tuple(sorted((o for o in claimed if o.direction == Direction.LOW), key=lambda o: o.name.lower()))
    abnormal_bucket = tuple(
        sorted(
            (o for o in claimed if o.direction not in {Direction.HIGH, Direction.LOW}),
            key=lambda o: o.name.lower(),
        )
    )
    mp_pairs = _count_mp_correlated_pairs(claimed, mp_index)
    mp_corr = mp_pairs > 0
    certainty = _assign_certainty(severity, claimed, mp_correlated=mp_corr)
    panels = frozenset(o.panel for o in claimed if o.panel)
    return ObservationCluster(
        severity=severity,
        cause_id=cause_id,
        high_bucket=high_bucket,
        low_bucket=low_bucket,
        abnormal_bucket=abnormal_bucket,
        certainty=certainty,
        covered_panels=panels,
        medlineplus_correlated=mp_corr,
        source_kind=source_kind,
    )


def cluster_by_severity_and_cause(
    observations: Sequence[NormalizedObservation],
    *,
    severity: Severity,
    source_kind: str = "report",
    mp_index: MedlinePlusIndex | None = None,
) -> tuple[ObservationCluster, ...]:
    """Greedy set-cover clustering within a single severity tier.

    Guarantees each observation is claimed by at most one cluster (Edge Case #1)
    while keeping severities strictly separated (Edge Case #2).
    """
    if not observations:
        return ()
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    uncovered = list(observations)
    clusters: list[ObservationCluster] = []

    while uncovered:
        candidate_ids = sorted(
            {cid for obs in uncovered for cid in obs.candidate_causes},
            key=lambda cid: CAUSE_REGISTRY[cid].priority,
        )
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
            _build_cluster(severity, best_cause, best_claimed, mp_index=idx, source_kind=source_kind)
        )
        claimed_ids = {id(o) for o in best_claimed}
        uncovered = [o for o in uncovered if id(o) not in claimed_ids]

    # Deterministic order: MedlinePlus-correlated multi-item clusters first, then registry priority.
    clusters.sort(key=lambda c: (-int(c.medlineplus_correlated), -len(c.all_observations), CAUSE_REGISTRY[c.cause_id].priority))
    return tuple(clusters)


def _group_around_context(around_context: Sequence[dict]) -> tuple[tuple[str, tuple[dict, ...]], ...]:
    grouped: dict[str, list[dict]] = defaultdict(list)
    for item in around_context:
        win = str(item.get("window", "")).strip()
        grouped[win].append(item)
    return tuple((win, tuple(items)) for win, items in grouped.items())


def plan_report_clusters(
    content_plan: ReportContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> ReportMicroPlan:
    """Build report_summary microplan: critical first, then outside, then optional context."""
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
    all_clusters = list(critical_clusters) + list(outside_clusters)

    overflow: tuple[ObservationCluster, ...] = ()
    if len(all_clusters) > MAX_REPORT_HIGHLIGHTS:
        keep_count = MAX_REPORT_HIGHLIGHTS - 1
        overflow = tuple(all_clusters[keep_count:])
        all_clusters = all_clusters[:keep_count]

    used_slots = len(all_clusters) + (1 if overflow else 0)
    improved: tuple[NormalizedObservation, ...] = ()
    if content_plan.improved_to_normal and used_slots < MAX_REPORT_HIGHLIGHTS:
        improved = content_plan.improved_to_normal
        used_slots += 1

    around_groups: list[tuple[str, tuple[dict, ...]]] = []
    if content_plan.around_context and used_slots < MAX_REPORT_HIGHLIGHTS:
        slots_left = min(2, MAX_REPORT_HIGHLIGHTS - used_slots)
        raw_groups = _group_around_context(content_plan.around_context)
        if len(raw_groups) <= slots_left:
            around_groups = list(raw_groups)
        else:
            around_groups = list(raw_groups[: slots_left - 1])
            merged_items = tuple(it for _, items in raw_groups[slots_left - 1 :] for it in items)
            around_groups.append(("", merged_items[:3]))

    return ReportMicroPlan(
        report=content_plan.report,
        date=content_plan.date,
        total_count=content_plan.total_count,
        normal_count=content_plan.normal_count,
        all_normal_flag=content_plan.all_normal_flag,
        clusters=tuple(all_clusters),
        overflow_clusters=overflow,
        improved_to_normal=improved,
        around_groups=tuple(around_groups),
    )


def plan_visit_clusters(
    content_plan: VisitContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> VisitMicroPlan:
    """Build visit_prep microplan with strictly <= 4 questions and zero dropped panels."""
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
    # Unretested abnormal findings are kept in their own severity-tagged clusters
    # so questions naturally ask whether to recheck them.
    unret_crit = [u for u in content_plan.unretested if u.severity == Severity.CRITICAL]
    unret_out = [u for u in content_plan.unretested if u.severity == Severity.OUTSIDE]
    unret_crit_clusters = cluster_by_severity_and_cause(
        unret_crit, severity=Severity.CRITICAL, source_kind="visit_unretested", mp_index=idx
    )
    unret_out_clusters = cluster_by_severity_and_cause(
        unret_out, severity=Severity.OUTSIDE, source_kind="visit_unretested", mp_index=idx
    )

    actionable_clusters = (
        list(crit_clusters)
        + list(unret_crit_clusters)
        + list(out_clusters)
        + list(unret_out_clusters)
    )

    crit_causes = tuple(
        dict.fromkeys(
            c.cause_id for c in (*crit_clusters, *unret_crit_clusters)
        )
    )
    all_causes = tuple(dict.fromkeys(c.cause_id for c in actionable_clusters))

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
    if content_plan.in_range_trends and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(("trend", content_plan.in_range_trends[0]))
        used_slots += 1
    if content_plan.home_metric_changes and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(("home", content_plan.home_metric_changes[0]))
        used_slots += 1
    if used_slots == 0:
        extra_slots.append(("routine", None))

    return VisitMicroPlan(
        period_start=content_plan.period_start,
        period_end=content_plan.period_end,
        question_clusters=tuple(actionable_clusters),
        merged_overflow_clusters=merged_overflow,
        extra_slots=tuple(extra_slots),
        has_critical=bool(crit_clusters or unret_crit_clusters),
        has_actionable=bool(actionable_clusters or merged_overflow),
        has_unretested=bool(content_plan.unretested),
        all_actionable_causes=all_causes,
        critical_causes=crit_causes,
    )
