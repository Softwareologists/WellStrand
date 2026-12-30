"""Stage 4: stateless, Dart-portable typed micro-realizer returning structured models.

Exports both structured outputs (`ReportNarrative`, `VisitNarrative` with
deterministic `VisitQuestionItem.id`s) and wire-text adapters for `verifier.py`.
"""

from __future__ import annotations

from typing import Any, Sequence

from narrative.nlg.cause_registry import resolve_domain_label, resolve_lay_metric_phrase
from narrative.nlg.schema import (
    AroundContextItem,
    CauseId,
    ChangeDirection,
    Direction,
    GrammaticalNumber,
    LengthBudget,
    NormalizedObservation,
    ObservationCluster,
    OverflowPlan,
    ReportMicroPlan,
    ReportNarrative,
    Severity,
    VisitExtraSlotKind,
    VisitMicroPlan,
    VisitNarrative,
    VisitQuestionItem,
)
from narrative.nlg.strings import (
    ENGLISH_STRINGS,
    NarrativeStrings,
    capitalize_first,
    format_numeric_token,
    format_range_lay,
    format_value_unit,
    humanize_unit,
    in_sentence_metric_name,
    metric_number,
    strip_urine_prefix,
    urine_patient_phrase,
    urine_phrase_number,
)

MAX_REPORT_BULLET_WORDS = 34
MAX_VISIT_QUESTION_WORDS = 26


def _word_count(text: str) -> int:
    return len(text.split())


def _report_metric_token(
    obs: NormalizedObservation,
    *,
    is_urine_frame: bool,
    include_ref: bool,
    include_prev: bool,
) -> str:
    name = strip_urine_prefix(obs.name) if is_urine_frame else in_sentence_metric_name(obs.name)
    if obs.is_qualitative:
        if include_prev and obs.previous_value is not None:
            return f"{name} ({obs.value.lower()}, prev {obs.previous_value.lower()})"
        return f"{name} ({obs.value.lower()})"
    parts = [format_value_unit(obs.value, obs.unit)]
    if include_ref and obs.range_text:
        parts.append(format_range_lay(obs.range_text))
    if include_prev and obs.previous_value is not None and obs.previous_value != obs.value:
        prev_u = humanize_unit(obs.previous_unit) if obs.previous_unit else humanize_unit(obs.unit)
        curr_u = humanize_unit(obs.unit)
        prev_txt = (
            format_value_unit(obs.previous_value, obs.previous_unit)
            if prev_u and curr_u and prev_u != curr_u
            else format_numeric_token(obs.previous_value)
        )
        parts.append(f"prev {prev_txt}")
    return f"{name} ({', '.join(parts)})"


def _bucket_clause_report(
    obs_list: Sequence[NormalizedObservation],
    *,
    severity: Severity,
    direction_word: str,
    is_urine_frame: bool,
    include_ref: bool,
    include_prev: bool,
    strings: NarrativeStrings,
) -> str:
    tokens = [
        _report_metric_token(o, is_urine_frame=is_urine_frame, include_ref=include_ref, include_prev=include_prev)
        for o in obs_list
    ]
    num = GrammaticalNumber.PLURAL if len(obs_list) > 1 else metric_number(obs_list[0].name)
    subj = strings.list_items(tokens)
    if direction_word == "abnormal":
        return f"{subj} {strings.be_past(num)} flagged abnormal"
    if severity == Severity.CRITICAL:
        return f"{subj} {strings.be_present(num)} critically {direction_word}"
    if direction_word == "high":
        return f"{subj} {strings.be_present(num)} high"
    return f"{subj} {strings.be_present(num)} low"


def _realize_report_cluster(
    cluster: ObservationCluster,
    *,
    multi_index: int,
    seed: int,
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

    is_urine = cluster.cause_id == CauseId.URINARY_FINDINGS
    domain = resolve_domain_label(cluster.cause_id, obs_all)
    lead = strings.topic_frame(domain, seed + multi_index, is_urine=is_urine)
    sep = " " if lead.endswith((":", ",")) else ", "

    buckets: list[tuple[str, tuple[NormalizedObservation, ...]]] = []
    if cluster.high_bucket:
        buckets.append(("high", cluster.high_bucket))
    if cluster.low_bucket:
        buckets.append(("low", cluster.low_bucket))
    if cluster.abnormal_bucket:
        buckets.append(("abnormal", cluster.abnormal_bucket))

    def _render(inc_ref: bool, inc_prev: bool) -> str:
        clauses = [
            _bucket_clause_report(
                b_obs,
                severity=cluster.severity,
                direction_word=dw,
                is_urine_frame=is_urine,
                include_ref=inc_ref,
                include_prev=inc_prev,
                strings=strings,
            )
            for dw, b_obs in buckets
        ]
        if len(clauses) == 1:
            body = clauses[0]
        elif len(clauses) == 2:
            conn = " and " if ("abnormal" in {buckets[0][0], buckets[1][0]}) else " while "
            body = f"{clauses[0]}{conn}{clauses[1]}"
        else:
            body = f"{clauses[0]}, {clauses[1]}, and {clauses[2]}"
        return f"{lead}{sep}{body}."

    attempts = (
        [(True, True), (False, True), (True, False), (False, False)]
        if include_ref
        else [(False, True), (False, False)]
    )
    for inc_ref, inc_prev in attempts:
        line = _render(inc_ref, inc_prev)
        if _word_count(line) <= MAX_REPORT_BULLET_WORDS:
            return line
    return _render(False, False)


def _compact_overflow_obs_token(
    obs: NormalizedObservation,
    *,
    include_dir: bool,
    include_val: bool,
) -> str:
    name = in_sentence_metric_name(obs.name)
    dir_prefix = ""
    if include_dir and not obs.is_qualitative:
        if obs.direction == Direction.HIGH:
            dir_prefix = "high "
        elif obs.direction == Direction.LOW:
            dir_prefix = "low "
    if not include_val:
        return f"{dir_prefix}{name}"
    if obs.is_qualitative:
        return f"{name} ({obs.value.lower()})"
    return f"{dir_prefix}{name} ({format_value_unit(obs.value, obs.unit)})"


def _realize_report_overflow_bullet(
    overflow: OverflowPlan,
    *,
    strings: NarrativeStrings,
) -> str:
    prefix = "Also critically flagged" if overflow.severity == Severity.CRITICAL else "Also outside range"
    obs_all = overflow.all_observations
    for inc_dir, inc_val in (
        (True, True),
        (True, False),
        (False, False),
    ):
        tokens = [
            _compact_overflow_obs_token(o, include_dir=inc_dir, include_val=inc_val)
            for o in obs_all
        ]
        line = f"{prefix}: {strings.list_items(tokens)}."
        if _word_count(line) <= MAX_REPORT_BULLET_WORDS:
            return line
    return line


def _realize_visit_overflow_question(
    overflow: OverflowPlan,
    *,
    strings: NarrativeStrings,
) -> str:
    prefix = "Also urgently review" if overflow.severity == Severity.CRITICAL else "Also review"
    shifts = overflow.shift_observations
    unret = overflow.unretested_observations
    for inc_dir, inc_val in (
        (True, True),
        (True, False),
        (False, False),
    ):
        parts: list[str] = []
        if shifts:
            shift_tokens = [
                _compact_overflow_obs_token(o, include_dir=inc_dir, include_val=inc_val)
                for o in shifts
            ]
            parts.append(strings.list_items(shift_tokens))
        if unret:
            unret_tokens = [
                _compact_overflow_obs_token(o, include_dir=inc_dir, include_val=inc_val)
                for o in unret
            ]
            parts.append(f"earlier {strings.list_items(unret_tokens)}")
        line = f"{prefix} {'; '.join(parts)}?"
        if _word_count(line) <= MAX_VISIT_QUESTION_WORDS:
            return line
    return line


def realize_report_structured(
    plan: ReportMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> ReportNarrative:
    """Realize a Stage 3 ReportMicroPlan into a structured ReportNarrative."""
    if plan.total_count == 0:
        return ReportNarrative(
            summary=strings.report_empty_summary(),
            highlights=(strings.report_no_flags_bullet(),),
        )

    if plan.critical_areas:
        extra_out = len(plan.outside_areas) + (1 if plan.has_extra_outside_areas else 0)
        summary = strings.report_critical_summary(
            plan.critical_areas,
            plan.critical_direction,
            extra_out,
            has_extra_critical=plan.has_extra_critical_areas,
        )
    elif plan.outside_areas:
        summary = strings.report_outside_summary(
            plan.outside_areas,
            qualitative_only=plan.qualitative_only_abnormal,
            has_extra_areas=plan.has_extra_outside_areas,
        )
    elif plan.non_actionable_note_items:
        summary = strings.report_non_actionable_only_summary(len(plan.non_actionable_note_items))
    elif plan.unknown_count > 0 and plan.normal_count == 0:
        summary = strings.report_unknown_only_summary()
    elif plan.unknown_count > 0:
        summary = strings.report_normal_with_unknown_summary(plan.normal_count, plan.unknown_count)
    elif plan.improved_to_normal:
        summary = strings.report_improved_summary(len(plan.improved_to_normal), plan.total_count)
    elif plan.notable_in_range_shifts:
        summary = strings.report_notable_shift_summary(plan.total_count, plan.notable_in_range_shifts)
    else:
        summary = strings.report_all_normal_summary(plan.total_count, has_prior=plan.has_prior_results)

    highlights: list[str] = []
    multi_idx = 0
    for cluster in plan.clusters:
        highlights.append(_realize_report_cluster(cluster, multi_index=multi_idx, seed=plan.seed, strings=strings))
        if len(cluster.all_observations) > 1:
            multi_idx += 1

    for overflow in plan.overflow_plans:
        highlights.append(_realize_report_overflow_bullet(overflow, strings=strings))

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
        flat_items = tuple(
            AroundContextItem(label=it.label, value=it.value, window=grp.window or it.window)
            for grp in plan.around_groups
            for it in grp.items
        )
        line = strings.report_around_bullet("", flat_items)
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
    prefix = "notRetested" if cluster.source_kind == "visit_unretested" else "labChange"
    return f"{prefix}:{cluster.cause_id.value}:{codes}"


def _visit_clause_text(
    obs: NormalizedObservation,
    *,
    with_my: bool,
    include_val: bool,
    strings: NarrativeStrings,
) -> str:
    if obs.is_qualitative and obs.name.strip().lower() in {
        "urine blood", "urine glucose", "urine protein", "urine ketones", "urine nitrite", "urine nitrites", "urine bilirubin",
    }:
        subj = urine_patient_phrase(obs.name, with_my=with_my)
        num = urine_phrase_number(obs.name)
    else:
        nm = in_sentence_metric_name(obs.name)
        subj = f"my {nm}" if with_my else nm
        num = metric_number(obs.name)

    if obs.is_qualitative:
        return f"{subj} {strings.be_past(num)} flagged {obs.value.lower()}" if include_val else f"{subj} {strings.be_past(num)} flagged abnormal"

    val = format_value_unit(obs.value, obs.unit)
    aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
    aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
    if aligned_up:
        return f"{subj} rose to {val}" if include_val else f"{subj} moved high"
    if aligned_down:
        return f"{subj} fell to {val}" if include_val else f"{subj} moved low"
    side = "high" if obs.direction == Direction.HIGH else ("low" if obs.direction == Direction.LOW else "outside range")
    return f"{subj} {strings.be_present(num)} {side} at {val}" if include_val else f"{subj} {strings.be_present(num)} {side}"


def _realize_visit_cluster(
    cluster: ObservationCluster,
    *,
    frame_index: int,
    strings: NarrativeStrings,
) -> str:
    obs_all = cluster.all_observations
    compact = cluster.budget == LengthBudget.COMPACT or not cluster.include_values

    if cluster.source_kind == "visit_unretested":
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

    def _render_multi(include_val: bool) -> str:
        bucket_parts: list[str] = []
        if cluster.high_bucket:
            if len(cluster.high_bucket) == 1:
                bucket_parts.append(
                    _visit_clause_text(cluster.high_bucket[0], with_my=(not bucket_parts), include_val=include_val, strings=strings)
                )
            else:
                items = [
                    f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" if include_val else in_sentence_metric_name(o.name)
                    for o in cluster.high_bucket
                ]
                prefix = "my " if not bucket_parts else ""
                bucket_parts.append(f"{prefix}{strings.list_items(items)} moved high")

        if cluster.low_bucket:
            if len(cluster.low_bucket) == 1:
                bucket_parts.append(
                    _visit_clause_text(cluster.low_bucket[0], with_my=(not bucket_parts), include_val=include_val, strings=strings)
                )
            else:
                items = [
                    f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" if include_val else in_sentence_metric_name(o.name)
                    for o in cluster.low_bucket
                ]
                prefix = "my " if not bucket_parts else ""
                bucket_parts.append(f"{prefix}{strings.list_items(items)} moved low")

        if cluster.abnormal_bucket:
            if len(cluster.abnormal_bucket) == 1:
                bucket_parts.append(
                    _visit_clause_text(cluster.abnormal_bucket[0], with_my=(not bucket_parts), include_val=include_val, strings=strings)
                )
            else:
                has_non_qual = any(not o.is_qualitative for o in cluster.abnormal_bucket)
                items = [
                    (
                        f"{urine_patient_phrase(o.name, with_my=(i == 0 and not bucket_parts))} ({o.value.lower()})"
                        if o.is_qualitative and include_val
                        else (
                            urine_patient_phrase(o.name, with_my=(i == 0 and not bucket_parts))
                            if o.is_qualitative
                            else (f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" if include_val else in_sentence_metric_name(o.name))
                        )
                    )
                    for i, o in enumerate(cluster.abnormal_bucket)
                ]
                prefix = "my " if (has_non_qual and not bucket_parts) else ""
                bucket_parts.append(f"{prefix}{strings.list_items(items)} were flagged abnormal")

        if len(bucket_parts) == 1:
            body = bucket_parts[0]
        elif len(bucket_parts) == 2:
            conn = " while " if (cluster.high_bucket and cluster.low_bucket) else " and "
            body = f"{bucket_parts[0]}{conn}{bucket_parts[1]}"
        else:
            body = f"{bucket_parts[0]}, {bucket_parts[1]}, and {bucket_parts[2]}"

        tail = (
            "— do I need urgent follow-up?"
            if cluster.severity == Severity.CRITICAL
            else ("— should we follow up?" if frame_index % 2 == 0 else "— is this a concern?")
        )
        return f"{capitalize_first(body)} {tail}"

    q = _render_multi(include_val=(not compact))
    if _word_count(q) > MAX_VISIT_QUESTION_WORDS:
        q = _render_multi(include_val=False)
    return q


def _trim_extra_question(q: str) -> str:
    if _word_count(q) <= MAX_VISIT_QUESTION_WORDS:
        return q
    # Drop trailing filler clause cleanly when exceeding 26 words.
    if " — " in q:
        stem, _ = q.split(" — ", 1)
        return stem.strip() + " — on track?"
    return q


def realize_visit_structured(
    plan: VisitMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> VisitNarrative:
    """Realize a Stage 3 VisitMicroPlan into a structured VisitNarrative."""
    if plan.critical_areas:
        summary = strings.visit_critical_summary(
            plan.critical_areas,
            plan.has_additional_critical_others,
            has_extra_critical=plan.has_extra_critical_areas,
        )
    elif plan.shift_areas and plan.unretested_areas:
        summary = strings.visit_shifts_and_unretested_summary(plan.shift_areas, plan.unretested_areas, plan.has_extra_areas)
    elif plan.shift_areas:
        summary = strings.visit_shifts_only_summary(plan.shift_areas, plan.has_extra_areas)
    elif plan.unretested_areas:
        summary = strings.visit_unretested_only_summary(plan.unretested_areas, plan.has_extra_areas)
    elif any(s.kind == VisitExtraSlotKind.HBA1C for s in plan.extra_slots):
        summary = strings.visit_hba1c_only_summary()
    elif any(s.kind == VisitExtraSlotKind.TRENDS for s in plan.extra_slots):
        trends = next(s.trends for s in plan.extra_slots if s.kind == VisitExtraSlotKind.TRENDS)
        summary = strings.visit_trends_only_summary(trends)
    elif any(s.kind == VisitExtraSlotKind.HOMES for s in plan.extra_slots):
        homes = next(s.homes for s in plan.extra_slots if s.kind == VisitExtraSlotKind.HOMES)
        summary = strings.visit_homes_only_summary(homes)
    else:
        summary = strings.visit_quiet_summary()

    questions: list[VisitQuestionItem] = []
    shift_idx = 0
    unret_idx = 0
    for cluster in plan.question_clusters:
        if cluster.source_kind == "visit_unretested":
            text = _realize_visit_cluster(cluster, frame_index=plan.seed + unret_idx, strings=strings)
            unret_idx += 1
            kind = "notRetested"
        else:
            text = _realize_visit_cluster(cluster, frame_index=plan.seed + shift_idx, strings=strings)
            shift_idx += 1
            kind = "labChange"
        questions.append(
            VisitQuestionItem(
                id=_cluster_question_id(cluster),
                kind=kind,
                text=text if text.endswith("?") else text.rstrip(".") + "?",
            )
        )

    for overflow in plan.merged_overflow_plans:
        codes = sorted(o.canonical_code or o.name.lower() for o in overflow.all_observations)
        if overflow.shift_observations and not overflow.unretested_observations:
            qkind = "labChange"
        elif overflow.unretested_observations and not overflow.shift_observations:
            qkind = "notRetested"
        else:
            qkind = "mixedOverflow"
        text = _realize_visit_overflow_question(overflow, strings=strings)
        questions.append(
            VisitQuestionItem(
                id=f"overflow:{overflow.severity.value}:{','.join(codes)}",
                kind=qkind,
                text=text if text.endswith("?") else text.rstrip(".") + "?",
            )
        )

    has_actionable = bool(plan.critical_areas or plan.shift_areas or plan.unretested_areas)
    for slot in plan.extra_slots:
        if slot.kind == VisitExtraSlotKind.HBA1C and slot.hba1c is not None:
            text = strings.visit_hba1c_question(slot.hba1c)
            qid = f"hba1cDifference:{slot.hba1c.date}"
            qkind = "hba1cDifference"
        elif slot.kind == VisitExtraSlotKind.TRENDS:
            text = strings.visit_trends_question(slot.trends)
            qid = "inRangeTrends:" + ",".join(sorted(t.test.lower() for t in slot.trends))
            qkind = "inRangeTrend"
        elif slot.kind == VisitExtraSlotKind.HOMES:
            text = strings.visit_homes_question(slot.homes, has_actionable=has_actionable)
            qid = "homeMetricChange:" + ",".join(sorted(h.metric.lower() for h in slot.homes))
            qkind = "homeMetricChange"
        elif slot.kind == VisitExtraSlotKind.BETWEEN_VISITS:
            text = strings.visit_between_visits_question(slot.between_visits)
            qid = "betweenVisits"
            qkind = "betweenVisits"
        elif slot.kind == VisitExtraSlotKind.GAP and slot.gap is not None:
            text = strings.visit_gap_question(slot.gap)
            qid = f"gap:{slot.gap.metric.lower()}"
            qkind = "gap"
        else:
            text = strings.visit_routine_question()
            qid = "routine"
            qkind = "routine"
        text = _trim_extra_question(text if text.endswith("?") else text.rstrip(".") + "?")
        questions.append(VisitQuestionItem(id=qid, kind=qkind, text=text))

    return VisitNarrative(summary=summary, questions=tuple(questions))


def realize_visit(
    plan: VisitMicroPlan,
    *,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> str:
    return realize_visit_structured(plan, strings=strings).to_wire_text()
