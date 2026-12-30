"""Stage 4: pyrealb surface realization for report_summary and visit_prep.

Every pyrealb constituent (NP, VP, PP, AP, CP, SP, S) is created fresh inside
factory functions per call so mutable internal agreement flags never leak
across sentences (Edge Case #4).
"""

from __future__ import annotations

import re
from typing import Any, Callable, Sequence

from pyrealb import A, C, CP, D, N, NP, P, PP, Pro, Q, S, SP, V, VP, loadEn

from narrative.nlg.cause_registry import CAUSE_REGISTRY, MedlinePlusIndex, load_medlineplus_index
from narrative.nlg.connectors import select_connector
from narrative.nlg.microplanner import plan_report_clusters, plan_visit_clusters
from narrative.nlg.normalizer import determine_report_content, determine_visit_content
from narrative.nlg.schema import (
    CausalityDirection,
    CauseId,
    ChangeDirection,
    NormalizedObservation,
    ObservationCluster,
    ReportMicroPlan,
    SentenceLengthBudget,
    Severity,
    VisitMicroPlan,
)

loadEn()

_PLURAL_METRIC_NAMES = {
    "triglycerides",
    "platelets",
    "urine ketones",
    "white blood cells",
}
_SPACE_BEFORE_PUNCT_RE = re.compile(r"\s+([.,;?!])")
_MULTI_SPACE_RE = re.compile(r"  +")
_ACRONYM_CASE_FIXES: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"^EGFR\b"), "eGFR"),
    (re.compile(r"^HBA1C\b"), "HbA1c"),
    (re.compile(r"^HS-CRP\b"), "hs-CRP"),
)

MAX_REPORT_BULLET_WORDS = 34
MAX_VISIT_QUESTION_WORDS = 26
MAX_TOTAL_WORDS = 140


def _clean_text(text: str) -> str:
    s = _MULTI_SPACE_RE.sub(" ", text.strip())
    s = _SPACE_BEFORE_PUNCT_RE.sub(r"\1", s)
    s = s.strip()
    for pat, replacement in _ACRONYM_CASE_FIXES:
        s = pat.sub(replacement, s)
    return s


def _word_count(text: str) -> int:
    return len(text.split())


def _build_np_from_spec(spec: tuple[tuple[str, str], ...]) -> Any:
    """Construct a brand-new pyrealb NP from a CauseSpec lexical tuple."""
    parts: list[Any] = []
    has_plural = False
    for pos, token in spec:
        plural = False
        lemma = token
        if token.endswith(".p"):
            plural = True
            has_plural = True
            lemma = token[:-2]
        if pos == "N":
            node = N(lemma)
        elif pos == "A":
            node = A(lemma)
        else:
            node = Q(lemma)
        if plural:
            node = node.n("p")
        parts.append(node)
    np = NP(*parts)
    if has_plural:
        np = np.n("p")
    return np


def _cause_summary_np_factory(cause_id: CauseId) -> Callable[[], Any]:
    spec = CAUSE_REGISTRY[cause_id].summary_np_spec
    return lambda: _build_np_from_spec(spec)


def _cause_domain_np_factory(cause_id: CauseId) -> Callable[[], Any]:
    spec = CAUSE_REGISTRY[cause_id].domain_np_spec
    return lambda: _build_np_from_spec(spec)


def _is_plural_metric(obs: NormalizedObservation) -> bool:
    return obs.name.strip().lower() in _PLURAL_METRIC_NAMES


def _fmt_val_unit(value: str, unit: str) -> str:
    v = value.strip()
    u = unit.strip()
    return f"{v} {u}" if u else v


def _metric_np(
    obs: NormalizedObservation,
    *,
    budget: SentenceLengthBudget,
    include_prev: bool = True,
    with_my: bool = False,
) -> Any:
    """Build a fresh NP for a single observation, marking plural metric names."""
    parts: list[Any] = []
    if with_my:
        parts.append(D("my").pe(1).ow("s"))
    parts.append(Q(obs.name))

    if budget == SentenceLengthBudget.COMPACT:
        detail = _fmt_val_unit(obs.value, obs.unit)
        parts.append(Q(f"({detail})"))
    elif obs.is_qualitative:
        if include_prev and obs.previous_value is not None:
            parts.append(Q(f"({obs.value}, previously {obs.previous_value})"))
        else:
            parts.append(Q(f"({obs.value})"))
    else:
        detail_parts = [_fmt_val_unit(obs.value, obs.unit)]
        if budget == SentenceLengthBudget.MEDIUM and obs.range_text:
            detail_parts.append(f"ref {obs.range_text}")
        if include_prev and budget == SentenceLengthBudget.MEDIUM and obs.previous_value is not None:
            prev_disp = _fmt_val_unit(obs.previous_value, obs.unit) if obs.unit else obs.previous_value
            detail_parts.append(f"prev {prev_disp}")
        parts.append(Q(f"({', '.join(detail_parts)})"))

    np = NP(*parts)
    if _is_plural_metric(obs):
        np = np.n("p")
    return np


def _metric_name_only_np(obs: NormalizedObservation, *, with_my: bool = False) -> Any:
    np = NP(D("my").pe(1).ow("s"), Q(obs.name)) if with_my else NP(Q(obs.name))
    if _is_plural_metric(obs):
        np = np.n("p")
    return np


def _coord_np(items: Sequence[Any]) -> Any:
    if len(items) == 1:
        return items[0]
    return CP(C("and"), *items)


def _direction_predicate(
    severity: Severity,
    direction_word: str,
    *,
    is_qualitative: bool = False,
    qual_value: str = "",
) -> Any:
    if is_qualitative:
        if severity == Severity.CRITICAL:
            return VP(V("be"), A("critical"), Q(qual_value))
        return VP(V("be"), Q("flagged"), Q(qual_value.lower()) if qual_value else A("abnormal"))
    if severity == Severity.CRITICAL:
        return VP(V("be"), Q("critically"), A(direction_word))
    if direction_word == "high":
        return VP(V("be"), Q("above range"))
    if direction_word == "low":
        return VP(V("be"), Q("below range"))
    return VP(V("be"), Q("outside range"))


def _build_bucket_clause(
    obs_list: Sequence[NormalizedObservation],
    *,
    severity: Severity,
    direction_word: str,
    budget: SentenceLengthBudget,
) -> Any:
    if direction_word == "abnormal":
        if len(obs_list) == 1:
            o = obs_list[0]
            subj = _metric_np(o, budget=budget, include_prev=True)
            pred = _direction_predicate(severity, "abnormal", is_qualitative=o.is_qualitative, qual_value=o.value)
            return SP(subj, pred)
        subjs = [_metric_np(o, budget=budget, include_prev=(budget != SentenceLengthBudget.COMPACT)) for o in obs_list]
        return SP(_coord_np(subjs), VP(V("be"), Q("flagged abnormal")))

    subjs = [_metric_np(o, budget=budget) for o in obs_list]
    pred = _direction_predicate(severity, direction_word)
    return SP(_coord_np(subjs), pred)


def _realize_cluster_sentence(
    cluster: ObservationCluster,
    *,
    cluster_index: int,
    budget: SentenceLengthBudget,
) -> str:
    buckets: list[tuple[str, tuple[NormalizedObservation, ...]]] = []
    if cluster.high_bucket:
        buckets.append(("high", cluster.high_bucket))
    if cluster.low_bucket:
        buckets.append(("low", cluster.low_bucket))
    if cluster.abnormal_bucket:
        buckets.append(("abnormal", cluster.abnormal_bucket))

    domain_factory = _cause_domain_np_factory(cluster.cause_id)
    if budget == SentenceLengthBudget.COMPACT and len(buckets) > 1:
        conn = select_connector(
            CausalityDirection.DOMAIN_TO_OBSERVATION,
            cluster.certainty,
            budget,
            cluster_index,
        )
        lead = conn.build(domain_factory)
        if conn.requires_comma:
            lead = lead.a(",")
        clauses = [
            _build_bucket_clause(obs_list, severity=cluster.severity, direction_word=dw, budget=budget)
            for dw, obs_list in buckets
        ]
        if len(clauses) == 2:
            return _clean_text(S(lead, clauses[0], C("while"), clauses[1]).realize())
        return _clean_text(S(lead, *clauses).realize())

    conn = select_connector(
        CausalityDirection.OBSERVATION_TO_DOMAIN,
        cluster.certainty,
        budget,
        cluster_index,
    )
    tail = conn.build(domain_factory)

    if len(buckets) == 1:
        dw, obs_list = buckets[0]
        if dw == "abnormal" and len(obs_list) == 1:
            o = obs_list[0]
            subj = _metric_np(o, budget=budget)
            pred = _direction_predicate(cluster.severity, "abnormal", is_qualitative=o.is_qualitative, qual_value=o.value)
        elif dw == "abnormal":
            subjs = [_metric_np(o, budget=budget, include_prev=False) for o in obs_list]
            subj = _coord_np(subjs)
            pred = VP(V("be"), Q("flagged abnormal"))
        else:
            subjs = [_metric_np(o, budget=budget) for o in obs_list]
            subj = _coord_np(subjs)
            pred = _direction_predicate(cluster.severity, dw)
        if conn.requires_comma:
            return _clean_text(S(SP(subj, pred).a(","), tail).realize())
        return _clean_text(S(subj, pred, tail).realize())

    clauses = [
        _build_bucket_clause(obs_list, severity=cluster.severity, direction_word=dw, budget=budget)
        for dw, obs_list in buckets
    ]
    if len(clauses) == 2:
        first_c, second_c = clauses
        if conn.requires_comma:
            second_c = second_c.a(",")
        return _clean_text(S(first_c, C("while"), second_c, tail).realize())
    if conn.requires_comma:
        clauses[-1] = clauses[-1].a(",")
    return _clean_text(S(clauses[0], C("and"), clauses[1], C("while"), clauses[2], tail).realize())


def _realize_compact_cluster_summary(cluster: ObservationCluster, *, include_values: bool) -> str:
    obs_parts: list[Any] = []
    for o in cluster.all_observations:
        if include_values:
            obs_parts.append(NP(Q(o.name), Q(f"({_fmt_val_unit(o.value, o.unit)})")))
        else:
            obs_parts.append(_metric_name_only_np(o))
    label = CAUSE_REGISTRY[cluster.cause_id].plain_label
    return _clean_text(S(_coord_np(obs_parts), VP(V("be"), Q("outside range")), PP(P("in"), NP(Q(label)))).realize())


def _realize_overflow_report_bullet(clusters: Sequence[ObservationCluster]) -> str:
    # Include every covered cause label and metric name so no actionable panel is dropped.
    parts: list[str] = []
    for c in clusters:
        parts.append(_realize_compact_cluster_summary(c, include_values=True).rstrip("."))
    joined = "; ".join(parts) + "."
    if _word_count(joined) > MAX_REPORT_BULLET_WORDS:
        names = [
            f"{CAUSE_REGISTRY[c.cause_id].plain_label} ({', '.join(o.name for o in c.all_observations)})"
            for c in clusters
        ]
        joined = f"Also outside range: {'; '.join(names)}."
    return _clean_text(joined)


def _realize_report_summary_sentence(plan: ReportMicroPlan) -> str:
    critical_causes = tuple(dict.fromkeys(c.cause_id for c in plan.clusters if c.severity == Severity.CRITICAL))
    outside_causes = tuple(
        dict.fromkeys(
            c.cause_id
            for c in (*plan.clusters, *plan.overflow_clusters)
            if c.severity == Severity.OUTSIDE
        )
    )

    if critical_causes:
        area_nps = [_cause_summary_np_factory(cid)() for cid in critical_causes]
        crit_clause = SP(_coord_np(area_nps), VP(V("be"), Q("critically outside range")))
        if outside_causes:
            return _clean_text(
                S(
                    Q("Urgent doctor consultation needed —"),
                    crit_clause.a(","),
                    Q("with other flagged areas below"),
                ).realize()
            )
        return _clean_text(S(Q("Urgent doctor consultation needed —"), crit_clause).realize())

    if outside_causes:
        area_nps = [_cause_summary_np_factory(cid)() for cid in outside_causes[:4]]
        subj = _coord_np(area_nps)
        if len(outside_causes) > 4:
            subj = _coord_np([*area_nps[:3], NP(Q("additional areas"))])
        return _clean_text(
            S(
                subj,
                VP(V("be"), Q("outside range")),
                Q("— worth reviewing with your doctor"),
            ).realize()
        )

    if plan.improved_to_normal:
        return _clean_text(
            S(
                NP(Q("Previously flagged"), N("marker").n("p")),
                VP(V("return").t("ps"), P("to"), A("normal")),
                PP(P("with"), NP(Q("all"), Q(str(plan.total_count)), N("result").n("p"), Q("in range"))),
            ).realize()
        )

    return _clean_text(
        S(
            NP(Q("All"), Q(str(plan.total_count)), N("result").n("p")),
            VP(V("be"), P("within"), N("range")),
        ).realize()
    )


def _realize_improved_bullet(improved: Sequence[NormalizedObservation]) -> str:
    subjs = [_metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False) for o in improved[:3]]
    if len(improved) > 3:
        subjs.append(NP(Q(f"{len(improved) - 3} more")))
    return _clean_text(
        S(
            _coord_np(subjs),
            VP(V("return").t("ps"), P("to"), Q("normal range")),
        ).realize()
    )


def _realize_around_bullet(window: str, items: Sequence[dict[str, Any]]) -> str:
    clauses: list[str] = []
    for it in items[:3]:
        label = str(it.get("label", "")).strip()
        value = str(it.get("value", "")).strip()
        win = str(it.get("window", "")).strip()
        if not label or not value:
            continue
        if window and win == window:
            clauses.append(f"{label} {value}")
        elif win:
            clauses.append(f"{label} {value} ({win})")
        else:
            clauses.append(f"{label} {value}")
    if not clauses:
        return ""
    if window:
        return _clean_text(f"Around draw ({window}): {'; '.join(clauses)}.")
    return _clean_text(f"Around draw: {'; '.join(clauses)}.")


def generate_report_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> str:
    """Run all 4 Reiter & Dale stages to produce a report_summary string."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_report_content(facts, mp_index=idx)
    plan = plan_report_clusters(content_plan, mp_index=idx)

    summary = _realize_report_summary_sentence(plan)
    bullets: list[str] = []

    for i, cluster in enumerate(plan.clusters):
        budget = SentenceLengthBudget.SHORT if len(cluster.all_observations) == 1 else SentenceLengthBudget.MEDIUM
        line = _realize_cluster_sentence(cluster, cluster_index=i, budget=budget)
        if _word_count(line) > MAX_REPORT_BULLET_WORDS:
            line = _realize_cluster_sentence(cluster, cluster_index=i, budget=SentenceLengthBudget.COMPACT)
        if _word_count(line) > MAX_REPORT_BULLET_WORDS:
            line = _realize_compact_cluster_summary(cluster, include_values=True)
        bullets.append(line)

    if plan.overflow_clusters:
        bullets.append(_realize_overflow_report_bullet(plan.overflow_clusters))

    if plan.improved_to_normal:
        bullets.append(_realize_improved_bullet(plan.improved_to_normal))

    for win, items in plan.around_groups:
        line = _realize_around_bullet(win, items)
        if line:
            bullets.append(line)

    if not bullets:
        bullets.append(
            _clean_text(
                S(
                    NP(Q("No"), A("abnormal"), N("marker").n("p")),
                    VP(V("be").t("ps"), Q("flagged")),
                ).realize()
            )
        )

    def _assemble(sum_text: str, blts: list[str]) -> str:
        return "SUMMARY:\n" + sum_text + "\nHIGHLIGHTS:\n" + "\n".join(f"- {b}" for b in blts)

    output = _assemble(summary, bullets)
    if _word_count(output) > MAX_TOTAL_WORDS:
        compact_bullets: list[str] = []
        for i, cluster in enumerate(plan.clusters):
            compact_bullets.append(
                _realize_cluster_sentence(cluster, cluster_index=i, budget=SentenceLengthBudget.COMPACT)
            )
        if plan.overflow_clusters:
            compact_bullets.append(_realize_overflow_report_bullet(plan.overflow_clusters))
        if plan.improved_to_normal:
            compact_bullets.append(_realize_improved_bullet(plan.improved_to_normal))
        # Re-add around bullets only while total word budget allows.
        for win, items in plan.around_groups:
            line = _realize_around_bullet(win, items)
            if line and _word_count(_assemble(summary, [*compact_bullets, line])) <= MAX_TOTAL_WORDS:
                compact_bullets.append(line)
        output = _assemble(summary, compact_bullets)

    return output


def _realize_visit_summary(plan: VisitMicroPlan) -> str:
    if plan.has_critical:
        crit_nps = [_cause_summary_np_factory(cid)() for cid in plan.critical_causes[:3]]
        return _clean_text(
            S(
                Q("Urgent review needed at this visit for"),
                _coord_np(crit_nps),
            ).realize()
        )
    if plan.has_actionable:
        area_nps = [_cause_summary_np_factory(cid)() for cid in plan.all_actionable_causes[:4]]
        subj = _coord_np(area_nps)
        if len(plan.all_actionable_causes) > 4:
            subj = _coord_np([*area_nps[:3], NP(Q("additional areas"))])
        return _clean_text(
            S(
                subj,
                VP(V("shift").t("ps"), Q("outside range")),
                Q("— worth reviewing at this visit"),
            ).realize()
        )
    if any(kind == "trend" for kind, _ in plan.extra_slots):
        return _clean_text(
            S(
                NP(N("result").n("p")),
                VP(V("stay").t("ps"), P("within"), N("range")),
                C("while"),
                SP(NP(D("a"), Q("gradual"), N("drift")), VP(V("be"), Q("worth watching"))),
            ).realize()
        )
    return _clean_text(
        S(
            NP(D("my").pe(2), N("result").n("p")),
            VP(V("stay").t("ps"), A("steady"), PP(P("since"), NP(D("my").pe(2), A("last"), N("visit")))),
        ).realize()
    )


def _realize_visit_cluster_question(
    cluster: ObservationCluster,
    *,
    cluster_index: int,
    compact: bool = False,
) -> str:
    obs_list = cluster.all_observations
    subjs = [
        _metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False, with_my=(i == 0))
        if not compact
        else _metric_name_only_np(o, with_my=(i == 0))
        for i, o in enumerate(obs_list)
    ]
    subj = _coord_np(subjs)
    conn = select_connector(
        CausalityDirection.TEMPORAL_SHIFT,
        cluster.certainty,
        SentenceLengthBudget.COMPACT if compact else SentenceLengthBudget.SHORT,
        cluster_index,
    )
    domain_tail = conn.build(_cause_domain_np_factory(cluster.cause_id))

    if cluster.source_kind == "visit_unretested":
        pred = VP(V("be").t("ps"), Q("flagged outside range"))
        is_singular = len(obs_list) == 1 and not _is_plural_metric(obs_list[0])
        q_tail = Q("— should we recheck it?") if is_singular else Q("— should we recheck them?")
        return _clean_text(S(subj, pred, q_tail).realize().rstrip(".") + "")

    if cluster.severity == Severity.CRITICAL:
        pred = VP(V("move").t("ps"), Q("critically outside range"))
    else:
        pred = VP(V("shift").t("ps"), Q("outside range"))

    if compact:
        q = _clean_text(S(SP(subj, pred), Q("— is this concerning?")).realize().rstrip("."))
        return q if q.endswith("?") else q + "?"

    if conn.requires_comma:
        q = _clean_text(S(SP(subj, pred).a(","), domain_tail, Q("— is this of concern?")).realize().rstrip("."))
    else:
        q = _clean_text(S(SP(subj, pred), domain_tail, Q("— is this of concern?")).realize().rstrip("."))
    return q if q.endswith("?") else q + "?"


def _realize_visit_merged_question(clusters: Sequence[ObservationCluster]) -> str:
    parts: list[str] = []
    for c in clusters:
        names = ", ".join(o.name for o in c.all_observations)
        parts.append(f"{names} ({CAUSE_REGISTRY[c.cause_id].plain_label})")
    text = f"Should we also review {'; '.join(parts)}?"
    if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
        labels = [CAUSE_REGISTRY[c.cause_id].plain_label for c in clusters]
        text = f"Should we also review {', '.join(labels)}?"
    return _clean_text(text)


def _realize_visit_extra_question(kind: str, payload: Any) -> str:
    if kind == "hba1c" and isinstance(payload, dict):
        return _clean_text(
            S(
                NP(Q("My HbA1c"), Q(f"({payload.get('hba1cPercent')}%)")),
                VP(
                    V("differ"),
                    P("from"),
                    NP(Q("my home glucose average"), Q(f"({payload.get('homeAverageGlucose')} {payload.get('glucoseUnit', 'mg/dL')})")),
                ),
                Q("— is that gap of concern?"),
            ).realize().rstrip(".")
        )
    if kind == "trend" and isinstance(payload, dict):
        return _clean_text(
            S(
                NP(D("my").pe(1).ow("s"), Q(str(payload.get("test", "")))),
                VP(V("drift").t("ps"), Q(str(payload.get("direction", ""))), Q("within range")),
                Q("— is that worth watching?"),
            ).realize().rstrip(".")
        )
    if kind == "home" and isinstance(payload, dict):
        metric = str(payload.get("metric", "")).strip()
        prev_avg = str(payload.get("previousAverage", "")).strip()
        curr_avg = str(payload.get("currentAverage", "")).strip()
        unit = str(payload.get("unit", "")).strip()
        prev_p = str(payload.get("previousPeriod", "")).strip()
        curr_p = str(payload.get("currentPeriod", "")).strip()
        q = f"My average {metric} moved from {_fmt_val_unit(prev_avg, unit)} ({prev_p}) to {_fmt_val_unit(curr_avg, unit)} ({curr_p}) — is that worth discussing?"
        if _word_count(q) > MAX_VISIT_QUESTION_WORDS:
            q = f"My average {metric} shifted from {_fmt_val_unit(prev_avg, unit)} to {_fmt_val_unit(curr_avg, unit)} — is that worth discussing?"
        return _clean_text(q)
    return "Are there any routine checks to keep in mind before the next visit?"


def generate_visit_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> str:
    """Run all 4 Reiter & Dale stages to produce a visit_prep string."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_visit_content(facts, mp_index=idx)
    plan = plan_visit_clusters(content_plan, mp_index=idx)

    summary = _realize_visit_summary(plan)
    questions: list[str] = []

    for i, cluster in enumerate(plan.question_clusters):
        q = _realize_visit_cluster_question(cluster, cluster_index=i, compact=False)
        if _word_count(q) > MAX_VISIT_QUESTION_WORDS:
            q = _realize_visit_cluster_question(cluster, cluster_index=i, compact=True)
        if not q.endswith("?"):
            q = q.rstrip(".") + "?"
        questions.append(q)

    if plan.merged_overflow_clusters:
        questions.append(_realize_visit_merged_question(plan.merged_overflow_clusters))

    for kind, payload in plan.extra_slots:
        q = _realize_visit_extra_question(kind, payload)
        if not q.endswith("?"):
            q = q.rstrip(".") + "?"
        questions.append(q)

    output = "SUMMARY:\n" + summary + "\nQUESTIONS:\n" + "\n".join(f"- {q}" for q in questions[:4])
    if _word_count(output) > MAX_TOTAL_WORDS:
        compact_qs: list[str] = []
        for i, cluster in enumerate(plan.question_clusters):
            q = _realize_visit_cluster_question(cluster, cluster_index=i, compact=True)
            compact_qs.append(q if q.endswith("?") else q.rstrip(".") + "?")
        if plan.merged_overflow_clusters:
            compact_qs.append(_realize_visit_merged_question(plan.merged_overflow_clusters))
        for kind, payload in plan.extra_slots:
            q = _realize_visit_extra_question(kind, payload)
            compact_qs.append(q if q.endswith("?") else q.rstrip(".") + "?")
        output = "SUMMARY:\n" + summary + "\nQUESTIONS:\n" + "\n".join(f"- {q}" for q in compact_qs[:4])

    return output


def generate_narrative(
    task: str,
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> str:
    if task == "report_summary":
        return generate_report_narrative(facts, mp_index=mp_index)
    if task == "visit_prep":
        return generate_visit_narrative(facts, mp_index=mp_index)
    raise ValueError(f"Unsupported task: {task!r}")
