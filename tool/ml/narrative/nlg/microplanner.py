"""Stage 3: Microplanning — strict (severity, cause) grouping, aggregation & RST gating.

Adopts B1 (syntactic aggregation), B2 (RST nucleus-satellite gating on
`betweenVisits` and `aroundThisTest`), and B3 (UI-adjacent Gricean LengthBudget).
"""

from __future__ import annotations

from dataclasses import replace
import hashlib
from collections import defaultdict
from itertools import combinations
from typing import Sequence

from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    MedlinePlusIndex,
    is_urine_glycemic_observation,
    load_medlineplus_index,
    resolve_summary_area,
)
from narrative.nlg.schema import (
    AroundContextGroup,
    AroundContextItem,
    CauseId,
    Direction,
    GrammaticalNumber,
    HomeMetricChange,
    LengthBudget,
    NormalizedObservation,
    ObservationCluster,
    OverflowPlan,
    ReportContentPlan,
    ReportMicroPlan,
    Severity,
    SummaryArea,
    VisitContentPlan,
    VisitExtraSlot,
    VisitExtraSlotKind,
    VisitMicroPlan,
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

_HBA1C_CODES = frozenset({"4548-4", "17856-6"})
_BLOOD_GLUCOSE_CODES = frozenset({"2345-7", "2339-0", "1558-6", "41653-7"})
_PLURAL_METRIC_TOKENS = frozenset(
    {
        "triglycerides",
        "platelets",
        "urine ketones",
        "ketones",
        "white blood cells",
        "red blood cells",
        "neutrophils",
        "lymphocytes",
        "monocytes",
        "eosinophils",
        "basophils",
        "reticulocytes",
        "lipids",
        "electrolytes",
        "bilirubins",
    }
)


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

    clusters.sort(key=_cluster_sort_key)
    return tuple(clusters)


def _cluster_sort_key(c: ObservationCluster) -> tuple[int, int, int, str]:
    return (
        CAUSE_REGISTRY[c.cause_id].priority,
        -len(c.all_observations),
        -int(c.medlineplus_correlated),
        c.all_observations[0].name.lower() if c.all_observations else "",
    )


def _is_hba1c_obs(obs: NormalizedObservation) -> bool:
    name_l = obs.name.strip().lower()
    return obs.canonical_code in _HBA1C_CODES or "a1c" in name_l


def _is_blood_glucose_obs(obs: NormalizedObservation) -> bool:
    name_l = obs.name.strip().lower()
    if "urine" in name_l:
        return False
    return obs.canonical_code in _BLOOD_GLUCOSE_CODES or "glucose" in name_l


def _should_split_opposite_directions(cluster: ObservationCluster) -> bool:
    if not (cluster.high_bucket and cluster.low_bucket):
        return False
    if cluster.cause_id == CauseId.HEMATOLOGIC_CELLS:
        return True
    if cluster.cause_id == CauseId.GLYCEMIC_CONTROL:
        return any(_is_hba1c_obs(o) for o in cluster.high_bucket) and any(
            _is_blood_glucose_obs(o) for o in cluster.low_bucket
        )
    return False


def _split_opposite_direction_clusters(
    clusters: Sequence[ObservationCluster],
    *,
    extra_slot_budget: int,
) -> list[ObservationCluster]:
    """Split discordant opposite-direction clusters while keeping true inverse pairs grouped."""
    if extra_slot_budget <= 0:
        return list(clusters)
    remaining = extra_slot_budget
    result: list[ObservationCluster] = []
    for c in clusters:
        if remaining > 0 and _should_split_opposite_directions(c):
            high_part = replace(c, low_bucket=(), medlineplus_correlated=False)
            low_part = replace(c, high_bucket=(), abnormal_bucket=(), medlineplus_correlated=False)
            pair = sorted((high_part, low_part), key=_cluster_sort_key)
            result.extend(pair)
            remaining -= 1
        else:
            result.append(c)
    return result


def _obs_identity(obs: NormalizedObservation) -> str:
    return f"c:{obs.canonical_code}" if obs.canonical_code else f"n:{obs.name.strip().lower()}"


def _in_sentence_label(name: str) -> str:
    words = name.strip().split()
    return " ".join(w.lower() if (w.isalpha() and w[0].isupper() and w[1:].islower()) else w for w in words)


def _metric_number_for_label(name: str) -> GrammaticalNumber:
    return GrammaticalNumber.PLURAL if name.strip().lower() in _PLURAL_METRIC_TOKENS else GrammaticalNumber.SINGULAR


def _resolve_distinct_unretested_area(
    cause_id: CauseId,
    obs_list: Sequence[NormalizedObservation],
    used_keys: set[tuple[CauseId, str]],
) -> SummaryArea:
    """Produce a specific analyte label when an unretested item shares cause/label with a higher tier."""
    candidate: SummaryArea | None = None
    if cause_id == CauseId.GLYCEMIC_CONTROL:
        if all(_is_hba1c_obs(o) for o in obs_list):
            candidate = SummaryArea(cause_id, "HbA1c", GrammaticalNumber.SINGULAR)
        elif all(_is_blood_glucose_obs(o) for o in obs_list):
            candidate = SummaryArea(cause_id, "blood glucose", GrammaticalNumber.SINGULAR)
    if candidate is None:
        if len(obs_list) == 1:
            nm = obs_list[0].name.strip()
            if _is_hba1c_obs(obs_list[0]):
                candidate = SummaryArea(cause_id, "HbA1c", GrammaticalNumber.SINGULAR)
            else:
                candidate = SummaryArea(cause_id, _in_sentence_label(nm), _metric_number_for_label(nm))
        elif len(obs_list) == 2:
            names = sorted(_in_sentence_label(o.name.strip()) for o in obs_list)
            candidate = SummaryArea(cause_id, f"{names[0]} and {names[1]}", GrammaticalNumber.PLURAL)
        else:
            base = resolve_summary_area(cause_id, obs_list)
            candidate = SummaryArea(cause_id, f"other {base.label}", base.number)
    if (candidate.cause_id, candidate.label) in used_keys:
        return SummaryArea(cause_id, f"other {candidate.label}", candidate.number)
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
            o for c in tier if c.source_kind != "visit_unretested" for o in c.all_observations
        )
        unretested = tuple(
            o for c in tier if c.source_kind == "visit_unretested" for o in c.all_observations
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

    # Per-bullet check first: drop ref ranges, then lay gloss only if still over bullet cap.
    for i, c in enumerate(budgeted):
        if _estimate_report_cluster_words(c, include_ref=True, include_lay_gloss=True) > MAX_REPORT_BULLET_WORDS:
            c = replace(c, budget=LengthBudget.COMPACT, include_reference_range=False, include_lay_gloss=True)
            if _estimate_report_cluster_words(c, include_ref=False, include_lay_gloss=True) > MAX_REPORT_BULLET_WORDS:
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

    # Total-report pressure: trim non-critical reference ranges first (preserving lay glosses).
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
            if c.severity == Severity.CRITICAL or not c.include_lay_gloss:
                continue
            budgeted[i] = replace(c, include_lay_gloss=False)
            if _total_est() <= REPORT_TOTAL_WORD_BUDGET:
                break

    return tuple(budgeted)


def _estimate_visit_cluster_words(cluster: ObservationCluster, *, include_values: bool) -> int:
    obs_all = cluster.all_observations
    if len(obs_all) == 1:
        o = obs_all[0]
        return len(o.name.split()) + (14 if (include_values and o.previous_value is not None) else 10)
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
    for it in items[:5]:
        win = it.window.strip().lower()
        grouped.setdefault(win, []).append(it)
    return tuple(AroundContextGroup(window=w, items=tuple(v)) for w, v in grouped.items())


def _is_bp_home_metric(item: HomeMetricChange) -> bool:
    ml = item.metric.strip().lower()
    return "blood pressure" in ml or "systolic" in ml or "diastolic" in ml or ml == "bp"


def _slice_visit_summary_areas(
    shift_areas: tuple[SummaryArea, ...],
    unret_areas: tuple[SummaryArea, ...],
) -> tuple[tuple[SummaryArea, ...], tuple[SummaryArea, ...], bool]:
    has_extra = len(shift_areas) + len(unret_areas) > MAX_SUMMARY_NONCRIT_AREAS
    if not has_extra:
        return shift_areas, unret_areas, False
    if shift_areas and unret_areas:
        n_shift = min(len(shift_areas), 2)
        n_unret = min(len(unret_areas), MAX_SUMMARY_TRUNCATED_AREAS - n_shift)
        if n_shift + n_unret < MAX_SUMMARY_TRUNCATED_AREAS:
            n_shift = min(len(shift_areas), MAX_SUMMARY_TRUNCATED_AREAS - n_unret)
        return shift_areas[:n_shift], unret_areas[:n_unret], True
    if shift_areas:
        return shift_areas[:MAX_SUMMARY_TRUNCATED_AREAS], (), True
    return (), unret_areas[:MAX_SUMMARY_TRUNCATED_AREAS], True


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
        source_kind="report",
        mp_index=idx,
    )
    outside_clusters = cluster_by_severity_and_cause(
        content_plan.outside_observations,
        severity=Severity.OUTSIDE,
        source_kind="report",
        mp_index=idx,
    )

    crit_areas_all = _aggregate_summary_areas(critical_clusters)
    has_extra_crit = len(crit_areas_all) > MAX_SUMMARY_CRITICAL_AREAS
    crit_areas = crit_areas_all[:MAX_SUMMARY_CRITICAL_AREAS]

    out_areas_all = _aggregate_summary_areas(outside_clusters)
    # Dedup outside_areas against all critical_areas ONLY when exact (cause_id, label) matches.
    crit_keys = {(a.cause_id, a.label) for a in crit_areas_all}
    out_areas_distinct = tuple(a for a in out_areas_all if (a.cause_id, a.label) not in crit_keys)
    has_extra_out = len(out_areas_distinct) > MAX_SUMMARY_NONCRIT_AREAS
    out_areas = (
        out_areas_distinct[:MAX_SUMMARY_TRUNCATED_AREAS]
        if has_extra_out
        else out_areas_distinct[:MAX_SUMMARY_NONCRIT_AREAS]
    )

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

    combined = [*critical_clusters, *outside_clusters]
    if len(combined) < MAX_REPORT_HIGHLIGHTS:
        combined = _split_opposite_direction_clusters(
            combined, extra_slot_budget=MAX_REPORT_HIGHLIGHTS - len(combined)
        )

    overflow_plans: tuple[OverflowPlan, ...] = ()
    kept_clusters: list[ObservationCluster] = combined
    if len(combined) > MAX_REPORT_HIGHLIGHTS:
        # Reserve 2 slots if overflow contains BOTH critical and outside severities so they stay isolated.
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
        improved = content_plan.improved_to_normal
        used_slots += 1

    notable_shifts: tuple[NormalizedObservation, ...] = ()
    if content_plan.notable_in_range_shifts and used_slots < MAX_REPORT_HIGHLIGHTS:
        notable_shifts = content_plan.notable_in_range_shifts
        used_slots += 1

    # Stage 2 already filters aroundThisTest to relevant/abnormal items; gate only on non-critical & slot budget.
    around_groups: tuple[AroundContextGroup, ...] = ()
    if content_plan.around_context and not critical_clusters and used_slots < MAX_REPORT_HIGHLIGHTS:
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

    crit_all = sorted(
        (*crit_clusters, *unret_crit_clusters),
        key=lambda c: (
            CAUSE_REGISTRY[c.cause_id].priority,
            0 if c.source_kind == "visit_change" else 1,
            -len(c.all_observations),
            c.all_observations[0].name.lower() if c.all_observations else "",
        ),
    )

    crit_areas_all = _aggregate_summary_areas(crit_all)
    has_extra_crit = len(crit_areas_all) > MAX_SUMMARY_CRITICAL_AREAS
    crit_areas = crit_areas_all[:MAX_SUMMARY_CRITICAL_AREAS]

    shift_areas_all = _aggregate_summary_areas(out_clusters)
    crit_keys = {(a.cause_id, a.label) for a in crit_areas_all}
    shift_areas_dedup = tuple(a for a in shift_areas_all if (a.cause_id, a.label) not in crit_keys)

    # Deduplicate unretested summary areas by observation identity (not coarse (cause_id, label))
    # so distinct analytes in the same cause (e.g., HbA1c alongside shifted Fasting Glucose) stay visible.
    higher_obs_ids = {
        _obs_identity(o)
        for c in (*crit_all, *out_clusters)
        for o in c.all_observations
    }
    higher_area_keys = crit_keys | {(a.cause_id, a.label) for a in shift_areas_dedup}
    unret_grouped: dict[CauseId, list[NormalizedObservation]] = {}
    unret_order: list[CauseId] = []
    for c in unret_out_clusters_raw:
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
        if (area.cause_id, area.label) in higher_area_keys:
            area = _resolve_distinct_unretested_area(cid, obs_list, higher_area_keys)
        higher_area_keys.add((area.cause_id, area.label))
        unret_areas_list.append(area)
    unret_areas_dedup = tuple(unret_areas_list)

    has_additional_critical_others = bool(crit_areas_all) and bool(shift_areas_dedup or unret_areas_dedup)
    shift_areas, unret_areas, has_extra_areas = _slice_visit_summary_areas(shift_areas_dedup, unret_areas_dedup)

    # High-signal non-lab slots: HbA1c discordance first, then clinically salient home metrics (BP first).
    salient_slots: list[VisitExtraSlot] = []
    if content_plan.hba1c is not None:
        salient_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.HBA1C, hba1c=content_plan.hba1c))
    salient_homes = sorted(
        (h for h in content_plan.home_metric_changes if h.is_clinically_salient),
        key=lambda h: 0 if _is_bp_home_metric(h) else 1,
    )
    if salient_homes:
        salient_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.HOMES, homes=tuple(salient_homes[:2])))

    has_noncrit_raw = bool(out_clusters or unret_out_clusters_raw)
    max_reserved = (
        max(0, MAX_VISIT_QUESTIONS - len(crit_all) - (1 if has_noncrit_raw else 0))
    )
    reserved_salient = salient_slots[: min(MAX_SALIENT_NONLAB_SLOTS, max_reserved)]
    lab_budget = MAX_VISIT_QUESTIONS - len(reserved_salient)

    # Only force-merge unrelated non-critical unretested causes when criticals/shifts are present
    # and keeping them separate would exceed lab_budget.
    unret_out_clusters: tuple[ObservationCluster, ...] = unret_out_clusters_raw
    if (
        (crit_all or out_clusters)
        and len(unret_out_clusters_raw) >= 2
        and len(crit_all) + len(out_clusters) + len(unret_out_clusters_raw) > lab_budget
    ):
        shared_cause = (
            unret_out[0].primary_cause
            if len({u.primary_cause for u in unret_out}) == 1
            else CauseId.OTHER_CLINICAL
        )
        unret_out_clusters = (
            _build_cluster(
                Severity.OUTSIDE,
                shared_cause,
                unret_out,
                mp_index=idx,
                source_kind="visit_unretested",
            ),
        )

    raw_actionable = [*crit_all, *out_clusters, *unret_out_clusters]

    # Allocate slots: keep all criticals first, isolate CRITICAL vs. OUTSIDE in overflow plans.
    merged_overflow_plans: tuple[OverflowPlan, ...] = ()
    if len(raw_actionable) <= lab_budget:
        kept_clusters = _split_opposite_direction_clusters(
            raw_actionable, extra_slot_budget=lab_budget - len(raw_actionable)
        )
    else:
        crit_overflow: list[ObservationCluster] = []
        noncrit_overflow: list[ObservationCluster] = []
        if len(crit_all) > lab_budget:
            if has_noncrit_raw:
                keep_crit = max(0, lab_budget - 2)
                kept_clusters = list(crit_all[:keep_crit])
                crit_overflow = list(crit_all[keep_crit:])
                noncrit_overflow = [*out_clusters, *unret_out_clusters]
            else:
                keep_crit = max(0, lab_budget - 1)
                kept_clusters = list(crit_all[:keep_crit])
                crit_overflow = list(crit_all[keep_crit:])
        elif len(crit_all) == lab_budget and has_noncrit_raw:
            keep_crit = max(0, lab_budget - 2)
            kept_clusters = list(crit_all[:keep_crit])
            crit_overflow = list(crit_all[keep_crit:])
            noncrit_overflow = [*out_clusters, *unret_out_clusters]
        else:
            # All critical clusters fit; fold only lowest-priority non-critical clusters into overflow.
            noncrit_list = [*out_clusters, *unret_out_clusters]
            keep_noncrit = max(0, lab_budget - len(crit_all) - 1)
            kept_clusters = [*crit_all, *noncrit_list[:keep_noncrit]]
            noncrit_overflow = noncrit_list[keep_noncrit:]
        merged_overflow_plans = _build_overflow_plans([*crit_overflow, *noncrit_overflow])

    question_clusters = tuple(_apply_visit_budget(c) for c in kept_clusters)

    used_slots = len(question_clusters) + len(merged_overflow_plans)
    extra_slots: list[VisitExtraSlot] = []
    reserved_kinds = {s.kind for s in reserved_salient}
    for slot in reserved_salient:
        if used_slots < MAX_VISIT_QUESTIONS:
            extra_slots.append(slot)
            used_slots += 1

    # B1 aggregation: collapse multiple in-range trends into 1 concise slot.
    if content_plan.in_range_trends and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(
            VisitExtraSlot(kind=VisitExtraSlotKind.TRENDS, trends=content_plan.in_range_trends[:2])
        )
        used_slots += 1

    # Non-salient home metric changes still appear when budget permits.
    if (
        VisitExtraSlotKind.HOMES not in reserved_kinds
        and content_plan.home_metric_changes
        and used_slots < MAX_VISIT_QUESTIONS
    ):
        extra_slots.append(
            VisitExtraSlot(kind=VisitExtraSlotKind.HOMES, homes=content_plan.home_metric_changes[:2])
        )
        used_slots += 1

    # B2 RST gating: suppress gaps on critical visits.
    if not crit_all and content_plan.gaps and used_slots < MAX_VISIT_QUESTIONS:
        extra_slots.append(VisitExtraSlot(kind=VisitExtraSlotKind.GAP, gap=content_plan.gaps[0]))
        used_slots += 1

    # B2 RST gating: emit betweenVisits ONLY on quiet / low-load visits with no home changes or actionable labs.
    if (
        not crit_all
        and not question_clusters
        and not merged_overflow_plans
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
        seed=seed,
    )
