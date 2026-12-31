"""Stage 3: Microplanning — strict (severity, cause) grouping, aggregation & RST gating.

Adopts B1 (syntactic aggregation), B2 (RST nucleus-satellite gating on
`betweenVisits` and `aroundThisTest`), and B3 (UI-adjacent Gricean LengthBudget).
"""

from __future__ import annotations

import hashlib
from collections import defaultdict
from dataclasses import replace
from itertools import combinations
from typing import Sequence

from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    MedlinePlusIndex,
    is_trace_or_mild_ketones,
    is_urine_glycemic_observation,
    load_medlineplus_index,
    resolve_candidate_causes,
)
from narrative.nlg.normalizer import metric_dedup_key
from narrative.nlg.schema import (
    AroundContextGroup,
    AroundContextItem,
    CauseId,
    Direction,
    HomeMetricChange,
    InRangeTrend,
    LengthBudget,
    NormalizedObservation,
    ObservationCluster,
    ObservationSourceKind,
    OverflowPlan,
    ReportContentPlan,
    ReportMicroPlan,
    ReportSummaryKind,
    Severity,
    SummaryArea,
    SummaryAreaKey,
    TopicFrameKey,
    TrackingGap,
    VisitContentPlan,
    VisitExtraSlot,
    VisitExtraSlotKind,
    VisitMicroPlan,
    VisitSummaryKind,
)

MAX_REPORT_HIGHLIGHTS = 5
MAX_VISIT_QUESTIONS = 4
MAX_REPORT_BULLET_WORDS = 34
MAX_VISIT_QUESTION_WORDS = 26
REPORT_TOTAL_WORD_BUDGET = 124
MAX_SUMMARY_CRITICAL_AREAS = 3
MAX_SUMMARY_NONCRIT_AREAS = 4
MAX_SUMMARY_TRUNCATED_AREAS = 3
MAX_SALIENT_NONLAB_SLOTS = 2
MAX_AROUND_CONTEXT_ITEMS = 5


def resolve_summary_area(
    cause_id: CauseId,
    observations: Sequence[NormalizedObservation],
) -> SummaryArea:
    """Resolve a localization-free typed SummaryArea for a CauseId."""
    if cause_id == CauseId.HEMATOLOGIC_CELLS and len(observations) == 1:
        code = observations[0].canonical_code
        name_l = observations[0].name.strip().lower()
        if code in {"718-7", "20509-6"} or name_l == "hemoglobin":
            return SummaryArea(cause_id, SummaryAreaKey.HEMOGLOBIN)
        if code in {"6690-2", "26464-8"} or name_l in {"white blood cell count", "wbc"}:
            return SummaryArea(cause_id, SummaryAreaKey.WHITE_BLOOD_CELLS)
        if code in {"777-3", "26515-7"} or name_l in {"platelet count", "platelets"}:
            return SummaryArea(cause_id, SummaryAreaKey.PLATELETS)
    if cause_id == CauseId.LIPID_METABOLISM and observations:
        has_tg = any(
            o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides"
            for o in observations
        )
        has_chol = any(
            o.canonical_code != "2571-8" and o.name.strip().lower() != "triglycerides"
            for o in observations
        )
        if has_tg and not has_chol:
            return SummaryArea(cause_id, SummaryAreaKey.TRIGLYCERIDES)
        if has_tg and has_chol:
            return SummaryArea(cause_id, SummaryAreaKey.LIPID_LEVELS)
        return SummaryArea(cause_id, SummaryAreaKey.CHOLESTEROL)

    return SummaryArea(cause_id, SummaryAreaKey(cause_id.value))


def _resolve_topic_frame_key(
    cause_id: CauseId,
    observations: Sequence[NormalizedObservation],
) -> TopicFrameKey:
    if cause_id != CauseId.LIPID_METABOLISM or not observations:
        return TopicFrameKey.GENERIC
    has_tg = any(
        o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides"
        for o in observations
    )
    has_chol = any(
        o.canonical_code != "2571-8" and o.name.strip().lower() != "triglycerides"
        for o in observations
    )
    if has_tg and has_chol:
        return TopicFrameKey.LIPIDS
    if has_tg:
        return TopicFrameKey.TRIGLYCERIDES
    return TopicFrameKey.CHOLESTEROL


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
    source_kind: ObservationSourceKind | str,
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
    src = ObservationSourceKind(source_kind) if isinstance(source_kind, str) else source_kind
    return ObservationCluster(
        severity=severity,
        cause_id=cause_id,
        high_bucket=high_bucket,
        low_bucket=low_bucket,
        abnormal_bucket=abnormal_bucket,
        medlineplus_correlated=mp_corr,
        source_kind=src,
        budget=budget,
        topic_frame_key=_resolve_topic_frame_key(cause_id, claimed),
    )


def _has_markedly_elevated_glycemic(obs_list: Sequence[NormalizedObservation]) -> bool:
    for o in obs_list:
        if o.direction != Direction.HIGH:
            continue
        val = o.canonical_value if o.unit_compatible and o.canonical_value is not None else o.numeric_value
        if val is None:
            continue
        if o.is_blood_glucose and val >= 200.0:
            return True
        if o.is_hba1c and val >= 7.0:
            return True
    return False


def cluster_by_severity_and_cause(
    observations: Sequence[NormalizedObservation],
    *,
    severity: Severity,
    source_kind: ObservationSourceKind | str = ObservationSourceKind.REPORT,
    mp_index: MedlinePlusIndex | None = None,
) -> tuple[ObservationCluster, ...]:
    """Greedy set-cover clustering within a single severity tier."""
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
            if cid == CauseId.GLYCEMIC_CONTROL:
                if any(not is_urine_glycemic_observation(o) and o.direction == Direction.LOW for o in claimed):
                    claimed = [o for o in claimed if not is_urine_glycemic_observation(o)]
                elif not _has_markedly_elevated_glycemic(claimed):
                    # Do not merge trace/mild urine ketones with mild/prediabetic blood sugar.
                    claimed = [o for o in claimed if not is_trace_or_mild_ketones(o)]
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
    for pid in sorted(other_by_page):
        clusters.append(
            _build_cluster(
                severity,
                CauseId.OTHER_CLINICAL,
                other_by_page[pid],
                mp_index=idx,
                source_kind=source_kind,
            )
        )
    for obs in sorted(standalone_others, key=lambda o: o.name.lower()):
        clusters.append(
            _build_cluster(severity, CauseId.OTHER_CLINICAL, [obs], mp_index=idx, source_kind=source_kind)
        )

    clusters.sort(key=_cluster_sort_key)
    return tuple(clusters)


def _cluster_sort_key(c: ObservationCluster) -> tuple[int, int, int, str]:
    return (
        CAUSE_REGISTRY[c.cause_id].priority,
        -len(c.all_observations),
        -int(c.medlineplus_correlated),
        c.all_observations[0].name.lower() if c.all_observations else "",
    )


def _visit_cluster_sort_key(c: ObservationCluster) -> tuple[int, int, int, str]:
    return (
        CAUSE_REGISTRY[c.cause_id].priority,
        0 if c.source_kind == ObservationSourceKind.VISIT_CHANGE else 1,
        -len(c.all_observations),
        c.all_observations[0].name.lower() if c.all_observations else "",
    )


def _should_split_opposite_directions(cluster: ObservationCluster) -> bool:
    if not (cluster.high_bucket and cluster.low_bucket):
        return False
    if cluster.cause_id in {CauseId.HEMATOLOGIC_CELLS, CauseId.ELECTROLYTE_FLUID}:
        return True
    if cluster.cause_id == CauseId.GLYCEMIC_CONTROL:
        high_a1c_low_glc = any(o.is_hba1c for o in cluster.high_bucket) and any(
            o.is_blood_glucose for o in cluster.low_bucket
        )
        low_a1c_high_glc = any(o.is_hba1c for o in cluster.low_bucket) and any(
            o.is_blood_glucose for o in cluster.high_bucket
        )
        return high_a1c_low_glc or low_a1c_high_glc
    return False


def _split_opposite_direction_clusters(
    clusters: Sequence[ObservationCluster],
    *,
    mp_index: MedlinePlusIndex,
    extra_slot_budget: int | None = None,
) -> list[ObservationCluster]:
    """Split discordant opposite-direction clusters while keeping true inverse pairs grouped.

    When `extra_slot_budget` is None, splits unconditionally (before overflow allocation)
    so discordant pairs are never fused under slot pressure.
    """
    remaining = extra_slot_budget
    result: list[ObservationCluster] = []
    for c in clusters:
        can_split = remaining is None or remaining > 0
        if can_split and _should_split_opposite_directions(c):
            high_obs = c.high_bucket + c.abnormal_bucket
            low_obs = c.low_bucket
            high_part = replace(
                c,
                low_bucket=(),
                medlineplus_correlated=_count_mp_correlated_pairs(high_obs, mp_index) > 0,
            )
            low_part = replace(
                c,
                high_bucket=(),
                abnormal_bucket=(),
                medlineplus_correlated=_count_mp_correlated_pairs(low_obs, mp_index) > 0,
            )
            pair = sorted((high_part, low_part), key=_cluster_sort_key)
            result.extend(pair)
            if remaining is not None:
                remaining -= 1
        else:
            result.append(c)
    return result


def _obs_identity(obs: NormalizedObservation) -> str:
    return f"c:{obs.canonical_code}" if obs.canonical_code else f"n:{obs.name.strip().lower()}"


def _summary_area_identity(
    area: SummaryArea,
) -> tuple[CauseId, SummaryAreaKey, tuple[str, ...], bool]:
    return (
        area.cause_id,
        area.key,
        tuple(n.strip().lower() for n in area.analyte_names),
        area.is_other_prefix,
    )


def _resolve_distinct_unretested_area(
    cause_id: CauseId,
    obs_list: Sequence[NormalizedObservation],
    used_keys: set[tuple[CauseId, SummaryAreaKey, tuple[str, ...], bool]],
) -> SummaryArea:
    """Produce a typed analyte SummaryArea when an unretested item collides with a higher tier."""
    candidate: SummaryArea | None = None
    if cause_id == CauseId.GLYCEMIC_CONTROL:
        if all(o.is_hba1c for o in obs_list):
            candidate = SummaryArea(cause_id, SummaryAreaKey.HBA1C)
        elif all(o.is_blood_glucose for o in obs_list):
            candidate = SummaryArea(cause_id, SummaryAreaKey.BLOOD_GLUCOSE)
    if candidate is None:
        if len(obs_list) == 1 and obs_list[0].is_hba1c:
            candidate = SummaryArea(cause_id, SummaryAreaKey.HBA1C)
        elif len(obs_list) in {1, 2}:
            names = tuple(sorted((o.name.strip() for o in obs_list), key=str.lower))
            candidate = SummaryArea(cause_id, SummaryAreaKey.CUSTOM_ANALYTES, analyte_names=names)
        else:
            base = resolve_summary_area(cause_id, obs_list)
            candidate = SummaryArea(
                cause_id,
                base.key,
                analyte_names=base.analyte_names,
                is_other_prefix=True,
            )
    if _summary_area_identity(candidate) in used_keys:
        return SummaryArea(
            cause_id,
            candidate.key,
            analyte_names=candidate.analyte_names,
            is_other_prefix=True,
        )
    return candidate


def _aggregate_summary_areas(clusters: Sequence[ObservationCluster]) -> tuple[SummaryArea, ...]:
    grouped: dict[CauseId, list[NormalizedObservation]] = {}
    order: list[CauseId] = []
    for c in clusters:
        if c.cause_id not in grouped:
            grouped[c.cause_id] = []
            order.append(c.cause_id)
        grouped[c.cause_id].extend(c.all_observations)
    return tuple(resolve_summary_area(cid, grouped[cid]) for cid in order)


def _build_overflow_plans(clusters: Sequence[ObservationCluster]) -> tuple[OverflowPlan, ...]:
    """Group overflow clusters into severity-isolated plans separating shifts vs. unretested."""
    if not clusters:
        return ()
    plans: list[OverflowPlan] = []
    for sev in (Severity.CRITICAL, Severity.OUTSIDE):
        tier = [c for c in clusters if c.severity == sev]
        if not tier:
            continue
        shifts = tuple(
            o for c in tier if c.source_kind != ObservationSourceKind.VISIT_UNRETESTED for o in c.all_observations
        )
        unretested = tuple(
            o for c in tier if c.source_kind == ObservationSourceKind.VISIT_UNRETESTED for o in c.all_observations
        )
        plans.append(OverflowPlan(severity=sev, shift_observations=shifts, unretested_observations=unretested))
    return tuple(plans)


def _estimate_report_cluster_words(
    cluster: ObservationCluster,
    *,
    include_ref: bool,
    include_lay_gloss: bool,
) -> int:
    obs_all = cluster.all_observations
    if len(obs_all) == 1:
        o = obs_all[0]
        base = len(o.name.split()) + (11 if o.previous_value is not None else 8)
        gloss_extra = 2 if (include_lay_gloss and not o.is_qualitative) else 0
        ref_extra = 2 if (include_ref and o.range_text and not o.is_qualitative) else 0
        return base + gloss_extra + ref_extra
    if all(o.is_qualitative for o in obs_all):
        return 6 + sum(len(o.name.split()) + 1 for o in obs_all)
    words = 5
    for o in obs_all:
        words += len(o.name.split()) + (5 if o.previous_value is not None else 4)
        if include_ref and o.range_text and not o.is_qualitative:
            words += 2
    return words


def _apply_report_budgets(
    clusters: Sequence[ObservationCluster],
    *,
    extra_bullet_words: int,
) -> tuple[ObservationCluster, ...]:
    """Drop reference ranges before layperson glosses when estimated report words exceed budget."""
    budgeted = [
        replace(
            c,
            budget=LengthBudget.STANDARD,
            include_reference_range=True,
            include_lay_gloss=True,
        )
        for c in clusters
    ]

    for i, c in enumerate(budgeted):
        if _estimate_report_cluster_words(c, include_ref=True, include_lay_gloss=True) > MAX_REPORT_BULLET_WORDS:
            c = replace(c, budget=LengthBudget.COMPACT, include_reference_range=False, include_lay_gloss=True)
            if (
                len(c.all_observations) == 1
                and _estimate_report_cluster_words(c, include_ref=False, include_lay_gloss=True) > MAX_REPORT_BULLET_WORDS
            ):
                c = replace(c, include_lay_gloss=False)
            budgeted[i] = c

    def _total_est() -> int:
        return (
            18
            + extra_bullet_words
            + sum(
                _estimate_report_cluster_words(
                    c,
                    include_ref=c.include_reference_range,
                    include_lay_gloss=c.include_lay_gloss,
                )
                for c in budgeted
            )
        )

    if _total_est() > REPORT_TOTAL_WORD_BUDGET:
        for i in range(len(budgeted) - 1, -1, -1):
            c = budgeted[i]
            if c.severity == Severity.CRITICAL or not c.include_reference_range:
                continue
            budgeted[i] = replace(c, budget=LengthBudget.COMPACT, include_reference_range=False)
            if _total_est() <= REPORT_TOTAL_WORD_BUDGET:
                break

    if _total_est() > REPORT_TOTAL_WORD_BUDGET:
        for i in range(len(budgeted) - 1, -1, -1):
            c = budgeted[i]
            if c.severity == Severity.CRITICAL or not c.include_lay_gloss or len(c.all_observations) > 1:
                continue
            budgeted[i] = replace(c, include_lay_gloss=False)
            if _total_est() <= REPORT_TOTAL_WORD_BUDGET:
                break

    return tuple(budgeted)


def _estimate_visit_cluster_words(cluster: ObservationCluster, *, include_values: bool) -> int:
    obs_all = cluster.all_observations
    if len(obs_all) == 1:
        o = obs_all[0]
        extra = 14 if (include_values and o.previous_value is not None) else 10
        if o.severity == Severity.CRITICAL and o.source_kind == ObservationSourceKind.VISIT_UNRETESTED and o.date:
            extra += 6
        return len(o.name.split()) + extra
    words = 8
    for o in obs_all:
        if include_values:
            words += len(o.name.split()) + (2 if o.is_qualitative else 3)
        else:
            words += len(o.name.split()) + 1
    return words


def _apply_visit_budget(cluster: ObservationCluster) -> ObservationCluster:
    est_with_vals = _estimate_visit_cluster_words(cluster, include_values=True)
    if est_with_vals <= MAX_VISIT_QUESTION_WORDS:
        return replace(cluster, budget=LengthBudget.STANDARD, include_values=True)
    return replace(cluster, budget=LengthBudget.COMPACT, include_values=False)


def _group_around_context(items: Sequence[AroundContextItem]) -> tuple[AroundContextGroup, ...]:
    grouped: dict[str, list[AroundContextItem]] = {}
    for it in items[:MAX_AROUND_CONTEXT_ITEMS]:
        win = it.window.strip().lower()
        grouped.setdefault(win, []).append(it)
    return tuple(AroundContextGroup(window=w, items=tuple(v)) for w, v in grouped.items())


def _is_high_acuity_home_slot(slot: VisitExtraSlot) -> bool:
    if slot.kind == VisitExtraSlotKind.HBA1C:
        return True
    if slot.kind == VisitExtraSlotKind.HOMES:
        return any(h.is_high_acuity_vital for h in slot.homes)
    return False


def _is_bp_home_metric(item: HomeMetricChange) -> bool:
    return metric_dedup_key(item.metric) in {"bp", "diastolic_bp"}


def _trend_priority(trend: InRangeTrend, mp_index: MedlinePlusIndex) -> tuple[int, str]:
    causes = resolve_candidate_causes(
        trend.canonical_code,
        trend.test,
        trend.panel,
        mp_index=mp_index,
    )
    return (CAUSE_REGISTRY[causes[0]].priority, trend.test.lower())


def _gap_priority(gap: TrackingGap) -> tuple[int, str]:
    key = metric_dedup_key(gap.metric)
    rank = 0 if key in {"bp", "diastolic_bp", "glucose", "hba1c"} else (1 if key in {"rhr", "weight"} else 2)
    return (rank, gap.metric.lower())


def _slice_visit_summary_areas(
    shift_areas: tuple[SummaryArea, ...],
    unret_areas: tuple[SummaryArea, ...],
    *,
    shift_obs_by_cause: dict[CauseId, list[NormalizedObservation]] | None = None,
    unret_obs_by_cause: dict[CauseId, list[NormalizedObservation]] | None = None,
) -> tuple[tuple[SummaryArea, ...], tuple[SummaryArea, ...], bool]:
    has_extra = len(shift_areas) + len(unret_areas) > MAX_SUMMARY_NONCRIT_AREAS
    if not has_extra:
        return shift_areas, unret_areas, False

    # Deduplicate by coarse CauseId when flattening into a single "X, Y, Z, and other areas" list
    # so one organ system is never listed twice (e.g., "Kidney function" + "eGFR").
    seen_causes: set[CauseId] = set()
    flat_shifts: list[SummaryArea] = []
    flat_unrets: list[SummaryArea] = []
    for a in shift_areas:
        if a.cause_id not in seen_causes:
            seen_causes.add(a.cause_id)
            flat_shifts.append(a)
    for a in unret_areas:
        if a.cause_id not in seen_causes:
            seen_causes.add(a.cause_id)
            if unret_obs_by_cause and a.cause_id in unret_obs_by_cause:
                # Re-resolve to clean lay area label when there is no collision.
                flat_unrets.append(resolve_summary_area(a.cause_id, unret_obs_by_cause[a.cause_id]))
            else:
                flat_unrets.append(a)

    # Check if deduplication actually brought the total back down cleanly.
    if shift_areas and unret_areas:
        n_shift = min(len(flat_shifts), 2)
        n_unret = min(len(flat_unrets), MAX_SUMMARY_TRUNCATED_AREAS - n_shift)
        if n_shift + n_unret < MAX_SUMMARY_TRUNCATED_AREAS:
            n_shift = min(len(flat_shifts), MAX_SUMMARY_TRUNCATED_AREAS - n_unret)
        return tuple(flat_shifts[:n_shift]), tuple(flat_unrets[:n_unret]), True
    if flat_shifts:
        return tuple(flat_shifts[:MAX_SUMMARY_TRUNCATED_AREAS]), (), True
    return (), tuple(flat_unrets[:MAX_SUMMARY_TRUNCATED_AREAS]), True


def _resolve_report_summary_kind(
    *,
    total_count: int,
    critical_areas: Sequence[SummaryArea],
    outside_areas: Sequence[SummaryArea],
    notable_shifts: Sequence[NormalizedObservation],
    non_act_notes: Sequence[NormalizedObservation],
    improved: Sequence[NormalizedObservation],
    unknown_count: int,
    normal_count: int,
) -> ReportSummaryKind:
    if total_count == 0:
        return ReportSummaryKind.EMPTY
    if critical_areas:
        return ReportSummaryKind.CRITICAL
    if outside_areas:
        return ReportSummaryKind.OUTSIDE
    # Notable in-range shifts take precedence over benign non-actionable notes.
    if notable_shifts:
        return ReportSummaryKind.NOTABLE_SHIFT
    if non_act_notes and improved:
        return ReportSummaryKind.NON_ACTIONABLE_WITH_IMPROVED
    if non_act_notes:
        return ReportSummaryKind.NON_ACTIONABLE_ONLY
    if unknown_count > 0 and improved:
        return ReportSummaryKind.UNKNOWN_WITH_IMPROVED
    if unknown_count > 0 and normal_count == 0:
        return ReportSummaryKind.UNKNOWN_ONLY
    if unknown_count > 0:
        return ReportSummaryKind.NORMAL_WITH_UNKNOWN
    if improved:
        return ReportSummaryKind.IMPROVED
    return ReportSummaryKind.ALL_NORMAL


def _resolve_visit_summary_kind(
    *,
    crit_areas: Sequence[SummaryArea],
    shift_areas: Sequence[SummaryArea],
    unret_areas: Sequence[SummaryArea],
    extra_slots: Sequence[VisitExtraSlot],
) -> VisitSummaryKind:
    if crit_areas:
        return VisitSummaryKind.CRITICAL
    if shift_areas and unret_areas:
        return VisitSummaryKind.SHIFTS_AND_UNRETESTED
    if shift_areas:
        return VisitSummaryKind.SHIFTS_ONLY
    if unret_areas:
        return VisitSummaryKind.UNRETESTED_ONLY
    if any(s.kind == VisitExtraSlotKind.HBA1C for s in extra_slots):
        return VisitSummaryKind.HBA1C_ONLY
    if any(s.kind == VisitExtraSlotKind.TRENDS for s in extra_slots):
        return VisitSummaryKind.TRENDS_ONLY
    if any(s.kind == VisitExtraSlotKind.HOMES for s in extra_slots):
        return VisitSummaryKind.HOMES_ONLY
    return VisitSummaryKind.QUIET


def plan_report_clusters(
    content_plan: ReportContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> ReportMicroPlan:
    """Build report_summary microplan with priority ordering, splitting & word-budget compaction."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    critical_clusters = cluster_by_severity_and_cause(
        content_plan.critical_observations,
        severity=Severity.CRITICAL,
        source_kind=ObservationSourceKind.REPORT,
        mp_index=idx,
    )
    outside_clusters = cluster_by_severity_and_cause(
        content_plan.outside_observations,
        severity=Severity.OUTSIDE,
        source_kind=ObservationSourceKind.REPORT,
        mp_index=idx,
    )

    crit_areas_all = _aggregate_summary_areas(critical_clusters)
    has_extra_crit = len(crit_areas_all) > MAX_SUMMARY_CRITICAL_AREAS
    crit_areas = crit_areas_all[:MAX_SUMMARY_CRITICAL_AREAS]

    out_areas_all = _aggregate_summary_areas(outside_clusters)
    crit_keys = {_summary_area_identity(a) for a in crit_areas_all}
    out_areas_distinct = tuple(a for a in out_areas_all if _summary_area_identity(a) not in crit_keys)
    has_extra_out = len(out_areas_distinct) > MAX_SUMMARY_NONCRIT_AREAS
    out_areas = (
        out_areas_distinct[:MAX_SUMMARY_TRUNCATED_AREAS]
        if has_extra_out
        else out_areas_distinct[:MAX_SUMMARY_NONCRIT_AREAS]
    )

    all_crit_obs = [o for c in critical_clusters for o in c.all_observations]
    if all_crit_obs and all(o.direction == Direction.HIGH for o in all_crit_obs):
        crit_direction: Direction | None = Direction.HIGH
    elif all_crit_obs and all(o.direction == Direction.LOW for o in all_crit_obs):
        crit_direction = Direction.LOW
    else:
        crit_direction = None

    all_abn_obs = [o for c in (*critical_clusters, *outside_clusters) for o in c.all_observations]
    qual_only = bool(all_abn_obs) and all(o.is_qualitative for o in all_abn_obs)

    # Split discordant opposite-direction clusters BEFORE overflow allocation.
    combined = _split_opposite_direction_clusters(
        [*critical_clusters, *outside_clusters],
        mp_index=idx,
    )

    overflow_plans: tuple[OverflowPlan, ...] = ()
    kept_clusters: list[ObservationCluster] = combined
    if len(combined) > MAX_REPORT_HIGHLIGHTS:
        tentative_ov = combined[MAX_REPORT_HIGHLIGHTS - 1 :]
        ov_sevs = {c.severity for c in tentative_ov}
        keep_count = MAX_REPORT_HIGHLIGHTS - (2 if len(ov_sevs) > 1 else 1)
        overflow_plans = _build_overflow_plans(combined[keep_count:])
        kept_clusters = combined[:keep_count]

    used_slots = len(kept_clusters) + len(overflow_plans)

    non_act_notes: tuple[NormalizedObservation, ...] = ()
    if not kept_clusters and not overflow_plans and content_plan.non_actionable_observations:
        non_act_notes = content_plan.non_actionable_observations[:2]
        used_slots += len(non_act_notes)

    improved: tuple[NormalizedObservation, ...] = ()
    if content_plan.improved_to_normal and used_slots < MAX_REPORT_HIGHLIGHTS:
        improved = content_plan.improved_to_normal[:3]
        used_slots += 1

    notable_shifts: tuple[NormalizedObservation, ...] = ()
    if (
        not critical_clusters
        and content_plan.notable_in_range_shifts
        and used_slots < MAX_REPORT_HIGHLIGHTS
    ):
        notable_shifts = content_plan.notable_in_range_shifts
        used_slots += 1

    around_groups: tuple[AroundContextGroup, ...] = ()
    if (
        content_plan.around_context
        and bool(kept_clusters or overflow_plans)
        and not critical_clusters
        and used_slots < MAX_REPORT_HIGHLIGHTS
    ):
        around_groups = _group_around_context(content_plan.around_context)
        used_slots += 1

    extra_bullet_words = (
        len(overflow_plans) * 24
        + len(non_act_notes) * 16
        + (16 if improved else 0)
        + (16 if notable_shifts else 0)
        + (16 if around_groups else 0)
    )
    budgeted_clusters = _apply_report_budgets(kept_clusters, extra_bullet_words=extra_bullet_words)

    summary_kind = _resolve_report_summary_kind(
        total_count=content_plan.total_count,
        critical_areas=crit_areas,
        outside_areas=out_areas,
        notable_shifts=notable_shifts,
        non_act_notes=non_act_notes,
        improved=improved,
        unknown_count=content_plan.unknown_count,
        normal_count=content_plan.normal_count,
    )

    seed = _stable_seed(
        [f"{o.canonical_code or o.name}:{o.value}:{o.severity.value}" for o in all_abn_obs]
        or [str(content_plan.total_count)]
    )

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
        clusters=budgeted_clusters,
        overflow_plans=overflow_plans,
        non_actionable_note_items=non_act_notes,
        improved_to_normal=improved,
        notable_in_range_shifts=notable_shifts,
        around_groups=around_groups,
        has_extra_critical_areas=has_extra_crit,
        summary_kind=summary_kind,
        seed=seed,
    )


def _extra_slot_seed(slot: VisitExtraSlot) -> str:
    if slot.kind == VisitExtraSlotKind.HBA1C and slot.hba1c is not None:
        return f"hba1c:{slot.hba1c.hba1c_percent}:{slot.hba1c.date}"
    if slot.kind == VisitExtraSlotKind.TRENDS:
        return "trends:" + ",".join(t.canonical_code or t.test for t in slot.trends)
    if slot.kind == VisitExtraSlotKind.HOMES:
        return "homes:" + ",".join(f"{h.metric}:{h.current_average}" for h in slot.homes)
    if slot.kind == VisitExtraSlotKind.BETWEEN_VISITS:
        return "between_visits:" + ",".join(f"{b.metric}:{b.average}" for b in slot.between_visits)
    if slot.kind == VisitExtraSlotKind.GAP and slot.gap is not None:
        return f"gap:{slot.gap.metric}:{slot.gap.last_reading}"
    return slot.kind.value


def plan_visit_clusters(
    content_plan: VisitContentPlan,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> VisitMicroPlan:
    """Build visit_prep microplan with priority ordering, salient slot rebalancing & typed overflow."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    crit_clusters = cluster_by_severity_and_cause(
        content_plan.critical_changes,
        severity=Severity.CRITICAL,
        source_kind=ObservationSourceKind.VISIT_CHANGE,
        mp_index=idx,
    )
    out_clusters = cluster_by_severity_and_cause(
        content_plan.outside_changes,
        severity=Severity.OUTSIDE,
        source_kind=ObservationSourceKind.VISIT_CHANGE,
        mp_index=idx,
    )
    unret_crit = [u for u in content_plan.unretested if u.severity == Severity.CRITICAL]
    unret_out = [u for u in content_plan.unretested if u.severity == Severity.OUTSIDE]
    unret_crit_clusters = cluster_by_severity_and_cause(
        unret_crit,
        severity=Severity.CRITICAL,
        source_kind=ObservationSourceKind.VISIT_UNRETESTED,
        mp_index=idx,
    )
    unret_out_clusters = cluster_by_severity_and_cause(
        unret_out,
        severity=Severity.OUTSIDE,
        source_kind=ObservationSourceKind.VISIT_UNRETESTED,
        mp_index=idx,
    )

    crit_all = sorted((*crit_clusters, *unret_crit_clusters), key=_visit_cluster_sort_key)
    noncrit_all = sorted((*out_clusters, *unret_out_clusters), key=_visit_cluster_sort_key)

    crit_areas_all = _aggregate_summary_areas(crit_all)
    has_extra_crit = len(crit_areas_all) > MAX_SUMMARY_CRITICAL_AREAS
    crit_areas = crit_areas_all[:MAX_SUMMARY_CRITICAL_AREAS]

    shift_areas_all = _aggregate_summary_areas(out_clusters)
    crit_keys = {_summary_area_identity(a) for a in crit_areas_all}
    shift_areas_dedup = tuple(a for a in shift_areas_all if _summary_area_identity(a) not in crit_keys)

    higher_obs_ids = {
        _obs_identity(o)
        for c in (*crit_all, *out_clusters)
        for o in c.all_observations
    }
    higher_area_keys = crit_keys | {_summary_area_identity(a) for a in shift_areas_dedup}
    unret_grouped: dict[CauseId, list[NormalizedObservation]] = {}
    unret_order: list[CauseId] = []
    for c in unret_out_clusters:
        for o in c.all_observations:
            if _obs_identity(o) in higher_obs_ids:
                continue
            if c.cause_id not in unret_grouped:
                unret_grouped[c.cause_id] = []
                unret_order.append(c.cause_id)
            unret_grouped[c.cause_id].append(o)
    unret_areas_list: list[SummaryArea] = []
    for cid in unret_order:
        obs_list = unret_grouped[cid]
        area = resolve_summary_area(cid, obs_list)
        if _summary_area_identity(area) in higher_area_keys:
            area = _resolve_distinct_unretested_area(cid, obs_list, higher_area_keys)
        higher_area_keys.add(_summary_area_identity(area))
        unret_areas_list.append(area)
    unret_areas_dedup = tuple(unret_areas_list)

    has_additional_critical_others = bool(crit_areas_all) and bool(shift_areas_dedup or unret_areas_dedup)
    shift_areas, unret_areas, has_extra_areas = _slice_visit_summary_areas(
        shift_areas_dedup,
        unret_areas_dedup,
        unret_obs_by_cause=unret_grouped,
    )

    # Split discordant opposite-direction clusters BEFORE slot-budget truncation.
    raw_actionable = _split_opposite_direction_clusters(
        [*crit_all, *noncrit_all],
        mp_index=idx,
    )

    salient_slots: list[VisitExtraSlot] = []
    if content_plan.hba1c is not None:
        salient_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.HBA1C, hba1c=content_plan.hba1c))
    salient_homes = sorted(
        (h for h in content_plan.home_metric_changes if h.is_clinically_salient),
        key=lambda h: (0 if _is_bp_home_metric(h) else (1 if h.is_high_acuity_vital else 2)),
    )
    if salient_homes:
        salient_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.HOMES, homes=tuple(salient_homes[:2])))

    # When >= 3 actionable lab clusters exist, reserve at most 1 non-lab slot,
    # and only for HbA1c discordance or high-acuity vitals (BP, weight, RHR).
    if len(raw_actionable) >= 3:
        reservable = [s for s in salient_slots if _is_high_acuity_home_slot(s)]
        reserve_cap = 1
    else:
        reservable = salient_slots
        reserve_cap = MAX_SALIENT_NONLAB_SLOTS

    split_crit = [c for c in raw_actionable if c.severity == Severity.CRITICAL]
    split_noncrit = [c for c in raw_actionable if c.severity == Severity.OUTSIDE]
    has_noncrit_raw = bool(split_noncrit)
    max_reserved = max(0, MAX_VISIT_QUESTIONS - len(split_crit) - (1 if has_noncrit_raw else 0))
    reserved_salient = reservable[: min(reserve_cap, max_reserved)]
    lab_budget = MAX_VISIT_QUESTIONS - len(reserved_salient)

    merged_overflow_plans: tuple[OverflowPlan, ...] = ()
    if len(raw_actionable) <= lab_budget:
        kept_clusters = raw_actionable
    else:
        crit_overflow: list[ObservationCluster] = []
        noncrit_overflow: list[ObservationCluster] = []
        if len(split_crit) > lab_budget:
            if has_noncrit_raw:
                keep_crit = max(0, lab_budget - 2)
                kept_clusters = list(split_crit[:keep_crit])
                crit_overflow = list(split_crit[keep_crit:])
                noncrit_overflow = list(split_noncrit)
            else:
                keep_crit = max(0, lab_budget - 1)
                kept_clusters = list(split_crit[:keep_crit])
                crit_overflow = list(split_crit[keep_crit:])
        elif len(split_crit) == lab_budget and has_noncrit_raw:
            keep_crit = max(0, lab_budget - 2)
            kept_clusters = list(split_crit[:keep_crit])
            crit_overflow = list(split_crit[keep_crit:])
            noncrit_overflow = list(split_noncrit)
        else:
            keep_noncrit = max(0, lab_budget - len(split_crit) - 1)
            kept_clusters = [*split_crit, *split_noncrit[:keep_noncrit]]
            noncrit_overflow = list(split_noncrit[keep_noncrit:])
        merged_overflow_plans = _build_overflow_plans([*crit_overflow, *noncrit_overflow])

    question_clusters = tuple(_apply_visit_budget(c) for c in kept_clusters)

    used_slots = len(question_clusters) + len(merged_overflow_plans)
    extra_slots: list[VisitExtraSlot] = []
    reserved_kinds = {s.kind for s in reserved_salient}
    for slot in reserved_salient:
        if used_slots < MAX_VISIT_QUESTIONS:
            extra_slots.append(slot)
            used_slots += 1

    # Prioritize in-range trends by clinical cause priority before slicing [:2].
    if not crit_all and content_plan.in_range_trends and used_slots < MAX_VISIT_QUESTIONS:
        sorted_trends = sorted(content_plan.in_range_trends, key=lambda t: _trend_priority(t, idx))
        extra_slots.append(
            VisitExtraSlot(kind=VisitExtraSlotKind.TRENDS, trends=tuple(sorted_trends[:2]))
        )
        used_slots += 1

    # Non-salient home metric changes only on non-critical visits when budget permits.
    if (
        VisitExtraSlotKind.HOMES not in reserved_kinds
        and not crit_all
        and content_plan.home_metric_changes
        and used_slots < MAX_VISIT_QUESTIONS
    ):
        extra_slots.append(
            VisitExtraSlot(kind=VisitExtraSlotKind.HOMES, homes=content_plan.home_metric_changes[:2])
        )
        used_slots += 1

    if not crit_all and content_plan.gaps and used_slots < MAX_VISIT_QUESTIONS:
        sorted_gaps = sorted(content_plan.gaps, key=_gap_priority)
        extra_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.GAP, gap=sorted_gaps[0]))
        used_slots += 1

    if (
        not crit_all
        and not question_clusters
        and not merged_overflow_plans
        and not extra_slots
        and not content_plan.home_metric_changes
        and content_plan.between_visits
        and used_slots < MAX_VISIT_QUESTIONS
    ):
        extra_slots.append(
            VisitExtraSlot(
                kind=VisitExtraSlotKind.BETWEEN_VISITS,
                between_visits=content_plan.between_visits[:2],
            )
        )
        used_slots += 1

    if used_slots == 0:
        extra_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.ROUTINE))

    has_hba1c = any(s.kind == VisitExtraSlotKind.HBA1C for s in extra_slots)
    has_salient_home = any(
        s.kind == VisitExtraSlotKind.HOMES and any(h.is_clinically_salient for h in s.homes)
        for s in extra_slots
    )
    summary_kind = _resolve_visit_summary_kind(
        crit_areas=crit_areas,
        shift_areas=shift_areas,
        unret_areas=unret_areas,
        extra_slots=extra_slots,
    )

    seed_parts = [
        f"{o.canonical_code or o.name}:{o.value}:{o.source_kind}"
        for o in (
            *[o for c in question_clusters for o in c.all_observations],
            *[o for p in merged_overflow_plans for o in p.all_observations],
        )
    ]
    if not seed_parts:
        seed_parts = [_extra_slot_seed(s) for s in extra_slots]
    seed = _stable_seed(seed_parts)

    return VisitMicroPlan(
        critical_areas=crit_areas,
        has_additional_critical_others=has_additional_critical_others,
        shift_areas=shift_areas,
        unretested_areas=unret_areas,
        has_extra_areas=has_extra_areas,
        question_clusters=question_clusters,
        merged_overflow_plans=merged_overflow_plans,
        extra_slots=tuple(extra_slots),
        has_extra_critical_areas=has_extra_crit,
        has_hba1c_discordance=has_hba1c,
        has_salient_home_change=has_salient_home,
        summary_kind=summary_kind,
        seed=seed,
    )
