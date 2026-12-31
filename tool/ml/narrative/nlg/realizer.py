"""Stage 4: stateless, Dart-portable typed micro-realizer returning structured models.

Exports both structured outputs (`ReportNarrative`, `VisitNarrative` with
deterministic `VisitQuestionItem.id`s) and wire-text adapters for `verifier.py`.
All localized prose lives inside `NarrativeStrings` (`strings.py`).
"""

from __future__ import annotations

from narrative.nlg.schema import (
    LengthBudget,
    ObservationCluster,
    ObservationSourceKind,
    ReportMicroPlan,
    ReportNarrative,
    ReportSummaryKind,
    VisitExtraSlotKind,
    VisitMicroPlan,
    VisitNarrative,
    VisitQuestionItem,
    VisitSummaryKind,
)
from narrative.nlg.strings import ENGLISH_STRINGS, NarrativeStrings, resolve_lay_metric_phrase

MAX_REPORT_BULLET_WORDS = 34
MAX_VISIT_QUESTION_WORDS = 26


def _word_count(text: str) -> int:
    return len(text.split())


def _realize_report_cluster(
    cluster: ObservationCluster,
    *,
    strings: NarrativeStrings,
) -> str:
    obs_all = cluster.all_observations
    compact = cluster.budget == LengthBudget.COMPACT
    include_ref = cluster.include_reference_range
    include_gloss = cluster.include_lay_gloss
    if len(obs_all) == 1:
        o = obs_all[0]
        lay_phrase = resolve_lay_metric_phrase(o.canonical_code, o.name)
        text = strings.report_single_observation(
            o,
            lay_phrase,
            compact=compact,
            include_ref=include_ref,
            include_lay_gloss=include_gloss,
        )
        if _word_count(text) > MAX_REPORT_BULLET_WORDS and include_ref:
            text = strings.report_single_observation(
                o,
                lay_phrase,
                compact=True,
                include_ref=False,
                include_lay_gloss=include_gloss,
            )
        if _word_count(text) > MAX_REPORT_BULLET_WORDS and include_gloss:
            text = strings.report_single_observation(
                o,
                lay_phrase,
                compact=True,
                include_ref=False,
                include_lay_gloss=False,
            )
        return text

    return strings.report_cluster_bullet(cluster, max_words=MAX_REPORT_BULLET_WORDS)


def realize_report_structured(
    plan: ReportMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> ReportNarrative:
    """Realize a Stage 3 ReportMicroPlan into a structured ReportNarrative."""
    if plan.summary_kind == ReportSummaryKind.EMPTY:
        return ReportNarrative(
            summary=strings.report_empty_summary(),
            highlights=(strings.report_no_flags_bullet(),),
        )

    if plan.summary_kind == ReportSummaryKind.CRITICAL:
        extra_out = len(plan.outside_areas) + (1 if plan.has_extra_outside_areas else 0)
        summary = strings.report_critical_summary(
            plan.critical_areas,
            plan.critical_direction,
            extra_out,
            has_extra_critical=plan.has_extra_critical_areas,
        )
    elif plan.summary_kind == ReportSummaryKind.OUTSIDE:
        summary = strings.report_outside_summary(
            plan.outside_areas,
            qualitative_only=plan.qualitative_only_abnormal,
            has_extra_areas=plan.has_extra_outside_areas,
        )
    elif plan.summary_kind == ReportSummaryKind.NOTABLE_SHIFT:
        summary = strings.report_notable_shift_summary(plan.total_count, plan.notable_in_range_shifts)
    elif plan.summary_kind == ReportSummaryKind.NON_ACTIONABLE_WITH_IMPROVED:
        summary = strings.report_non_actionable_with_improved_summary(
            len(plan.non_actionable_note_items),
            len(plan.improved_to_normal),
        )
    elif plan.summary_kind == ReportSummaryKind.NON_ACTIONABLE_ONLY:
        summary = strings.report_non_actionable_only_summary(
            len(plan.non_actionable_note_items),
            normal_count=plan.normal_count,
            unknown_count=plan.unknown_count,
        )
    elif plan.summary_kind == ReportSummaryKind.UNKNOWN_WITH_IMPROVED:
        summary = strings.report_unknown_with_improved_summary(
            plan.normal_count,
            plan.unknown_count,
            len(plan.improved_to_normal),
        )
    elif plan.summary_kind == ReportSummaryKind.UNKNOWN_ONLY:
        summary = strings.report_unknown_only_summary()
    elif plan.summary_kind == ReportSummaryKind.NORMAL_WITH_UNKNOWN:
        summary = strings.report_normal_with_unknown_summary(plan.normal_count, plan.unknown_count)
    elif plan.summary_kind == ReportSummaryKind.IMPROVED:
        summary = strings.report_improved_summary(len(plan.improved_to_normal), plan.total_count)
    else:
        summary = strings.report_all_normal_summary(plan.total_count, has_prior=plan.has_prior_results)

    highlights: list[str] = [
        _realize_report_cluster(cluster, strings=strings) for cluster in plan.clusters
    ]

    for overflow in plan.overflow_plans:
        highlights.append(strings.report_overflow_bullet(overflow, max_words=MAX_REPORT_BULLET_WORDS))

    for obs in plan.non_actionable_note_items:
        highlights.append(strings.report_non_actionable_bullet(obs))

    if plan.improved_to_normal:
        solo_phrase = (
            resolve_lay_metric_phrase(plan.improved_to_normal[0].canonical_code, plan.improved_to_normal[0].name)
            if len(plan.improved_to_normal) == 1
            else None
        )
        highlights.append(strings.report_improved_bullet(plan.improved_to_normal, solo_phrase))

    if plan.notable_in_range_shifts:
        solo_shift_phrase = (
            resolve_lay_metric_phrase(plan.notable_in_range_shifts[0].canonical_code, plan.notable_in_range_shifts[0].name)
            if len(plan.notable_in_range_shifts) == 1
            else None
        )
        highlights.append(strings.report_notable_shift_bullet(plan.notable_in_range_shifts, solo_shift_phrase))

    if not highlights:
        highlights.append(strings.report_no_flags_bullet())

    if plan.around_groups:
        line = strings.report_around_groups(plan.around_groups, max_words=MAX_REPORT_BULLET_WORDS)
        if line:
            highlights.append(line)

    return ReportNarrative(summary=summary, highlights=tuple(highlights))


def realize_report(
    plan: ReportMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> str:
    return realize_report_structured(plan, strings=strings).to_wire_text()


def _cluster_question_id(cluster: ObservationCluster) -> str:
    codes = ",".join(sorted((o.canonical_code or o.name.lower()) for o in cluster.all_observations))
    prefix = "notRetested" if cluster.source_kind == ObservationSourceKind.VISIT_UNRETESTED else "labChange"
    return f"{prefix}:{cluster.cause_id.value}:{codes}"


def _realize_visit_cluster(
    cluster: ObservationCluster,
    *,
    frame_index: int,
    strings: NarrativeStrings,
) -> str:
    obs_all = cluster.all_observations
    compact = cluster.budget == LengthBudget.COMPACT or not cluster.include_values

    if cluster.source_kind == ObservationSourceKind.VISIT_UNRETESTED:
        if len(obs_all) == 1:
            q = strings.visit_single_unretested_question(obs_all[0], frame_index, compact=compact)
            if _word_count(q) > MAX_VISIT_QUESTION_WORDS and not compact:
                q = strings.visit_single_unretested_question(obs_all[0], frame_index, compact=True)
            return q
        q = strings.visit_multi_unretested_question(obs_all, frame_index, compact=compact)
        if _word_count(q) > MAX_VISIT_QUESTION_WORDS and not compact:
            q = strings.visit_multi_unretested_question(obs_all, frame_index, compact=True)
        return q

    if len(obs_all) == 1:
        q = strings.visit_single_shift_question(obs_all[0], frame_index, compact=compact)
        if _word_count(q) > MAX_VISIT_QUESTION_WORDS and not compact:
            q = strings.visit_single_shift_question(obs_all[0], frame_index, compact=True)
        return q

    return strings.visit_multi_shift_question(
        cluster,
        frame_index,
        compact=compact,
        max_words=MAX_VISIT_QUESTION_WORDS,
    )


def _ensure_question_mark(text: str) -> str:
    return text if text.endswith("?") else text.rstrip(".") + "?"


def realize_visit_structured(
    plan: VisitMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> VisitNarrative:
    """Realize a Stage 3 VisitMicroPlan into a structured VisitNarrative."""
    if plan.summary_kind == VisitSummaryKind.CRITICAL:
        summary = strings.visit_critical_summary(
            plan.critical_areas,
            plan.has_additional_critical_others,
            has_extra_critical=plan.has_extra_critical_areas,
            has_hba1c_discordance=plan.has_hba1c_discordance,
            has_salient_home_change=plan.has_salient_home_change,
            home_change_summary_kind=plan.home_change_summary_kind,
        )
    elif plan.summary_kind == VisitSummaryKind.SHIFTS_AND_UNRETESTED:
        summary = strings.visit_shifts_and_unretested_summary(
            plan.shift_areas,
            plan.unretested_areas,
            plan.has_extra_areas,
            has_hba1c_discordance=plan.has_hba1c_discordance,
            has_salient_home_change=plan.has_salient_home_change,
            home_change_summary_kind=plan.home_change_summary_kind,
        )
    elif plan.summary_kind == VisitSummaryKind.SHIFTS_ONLY:
        summary = strings.visit_shifts_only_summary(
            plan.shift_areas,
            plan.has_extra_areas,
            has_hba1c_discordance=plan.has_hba1c_discordance,
            has_salient_home_change=plan.has_salient_home_change,
            home_change_summary_kind=plan.home_change_summary_kind,
        )
    elif plan.summary_kind == VisitSummaryKind.UNRETESTED_ONLY:
        summary = strings.visit_unretested_only_summary(
            plan.unretested_areas,
            plan.has_extra_areas,
            has_hba1c_discordance=plan.has_hba1c_discordance,
            has_salient_home_change=plan.has_salient_home_change,
            home_change_summary_kind=plan.home_change_summary_kind,
        )
    elif plan.summary_kind == VisitSummaryKind.HBA1C_ONLY:
        summary = strings.visit_hba1c_only_summary()
    elif plan.summary_kind == VisitSummaryKind.TRENDS_ONLY:
        trends = next(s.trends for s in plan.extra_slots if s.kind == VisitExtraSlotKind.TRENDS)
        summary = strings.visit_trends_only_summary(
            trends,
            has_non_actionable_only_labs=plan.has_non_actionable_only_labs,
        )
    elif plan.summary_kind == VisitSummaryKind.HOMES_ONLY:
        homes = next(s.homes for s in plan.extra_slots if s.kind == VisitExtraSlotKind.HOMES)
        summary = strings.visit_homes_only_summary(
            homes,
            has_non_actionable_only_labs=plan.has_non_actionable_only_labs,
        )
    else:
        summary = strings.visit_quiet_summary()

    questions: list[VisitQuestionItem] = []
    has_actionable = bool(plan.critical_areas or plan.shift_areas or plan.unretested_areas)
    for slot_idx, qplan in enumerate(plan.questions):
        frame = plan.seed + slot_idx
        if qplan.cluster is not None:
            cluster = qplan.cluster
            kind = "notRetested" if cluster.source_kind == ObservationSourceKind.VISIT_UNRETESTED else "labChange"
            text = _realize_visit_cluster(cluster, frame_index=frame, strings=strings)
            questions.append(
                VisitQuestionItem(
                    id=_cluster_question_id(cluster),
                    kind=kind,
                    text=_ensure_question_mark(text),
                )
            )
        elif qplan.extra_slot is not None:
            slot = qplan.extra_slot
            if slot.kind == VisitExtraSlotKind.HBA1C and slot.hba1c is not None:
                text = strings.visit_hba1c_question(slot.hba1c, compact=False)
                if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
                    text = strings.visit_hba1c_question(slot.hba1c, compact=True)
                qid = f"hba1cDifference:{slot.hba1c.date}"
                qkind = "hba1cDifference"
            elif slot.kind == VisitExtraSlotKind.TRENDS:
                text = strings.visit_trends_question(slot.trends, frame_index=frame, compact=False)
                if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
                    text = strings.visit_trends_question(slot.trends, frame_index=frame, compact=True)
                qid = "inRangeTrends:" + ",".join(sorted(t.test.lower() for t in slot.trends))
                qkind = "inRangeTrend"
            elif slot.kind == VisitExtraSlotKind.HOMES:
                text = strings.visit_homes_question(slot.homes, has_actionable=has_actionable, frame_index=frame, compact=False)
                if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
                    text = strings.visit_homes_question(slot.homes, has_actionable=has_actionable, frame_index=frame, compact=True)
                qid = "homeMetricChange:" + ",".join(sorted(h.metric.lower() for h in slot.homes))
                qkind = "homeMetricChange"
            elif slot.kind == VisitExtraSlotKind.BETWEEN_VISITS:
                text = strings.visit_between_visits_question(slot.between_visits, compact=False)
                if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
                    text = strings.visit_between_visits_question(slot.between_visits, compact=True)
                qid = "betweenVisits"
                qkind = "betweenVisits"
            elif slot.kind == VisitExtraSlotKind.GAP and slot.gap is not None:
                text = strings.visit_gap_question(slot.gap, compact=False)
                if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
                    text = strings.visit_gap_question(slot.gap, compact=True)
                qid = f"gap:{slot.gap.metric.lower()}"
                qkind = "gap"
            else:
                text = strings.visit_routine_question()
                qid = "routine"
                qkind = "routine"
            questions.append(VisitQuestionItem(id=qid, kind=qkind, text=_ensure_question_mark(text)))
        elif qplan.overflow is not None:
            overflow = qplan.overflow
            codes = sorted(o.canonical_code or o.name.lower() for o in overflow.all_observations)
            if overflow.shift_observations and not overflow.unretested_observations:
                qkind = "labChange"
            elif overflow.unretested_observations and not overflow.shift_observations:
                qkind = "notRetested"
            else:
                qkind = "mixedOverflow"
            text = strings.visit_overflow_question(overflow, max_words=MAX_VISIT_QUESTION_WORDS)
            questions.append(
                VisitQuestionItem(
                    id=f"overflow:{overflow.severity.value}:{','.join(codes)}",
                    kind=qkind,
                    text=_ensure_question_mark(text),
                )
            )

    return VisitNarrative(summary=summary, questions=tuple(questions))


def realize_visit(
    plan: VisitMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> str:
    return realize_visit_structured(plan, strings=strings).to_wire_text()
