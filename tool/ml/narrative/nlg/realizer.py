"""Stage 4: audience-aware pyrealb surface realization.

Produces two distinct registers:
- report_summary: plain, self-explanatory layperson English using appositive
  glosses for single markers and front-framed topic clauses for multi-metric
  clusters (zero awkward trailing domain clauses).
- visit_prep: direct, concise patient-to-doctor questions with zero
  organ/domain labels.

Every pyrealb constituent (NP, VP, PP, AP, CP, SP, S) is created fresh inside
factory functions per call so mutable internal agreement flags never leak
across sentences (Edge Case #4).
"""

from __future__ import annotations

import re
from typing import Any, Callable, Sequence

from pyrealb import A, C, CP, D, N, NP, P, PP, Q, S, SP, V, VP, loadEn

from narrative.nlg.cause_registry import (
    CAUSE_REGISTRY,
    MedlinePlusIndex,
    load_medlineplus_index,
    resolve_metric_gloss,
)
from narrative.nlg.connectors import select_connector, select_question_stem
from narrative.nlg.microplanner import plan_report_clusters, plan_visit_clusters
from narrative.nlg.normalizer import determine_report_content, determine_visit_content
from narrative.nlg.schema import (
    Audience,
    CausalityDirection,
    CauseId,
    ChangeDirection,
    Direction,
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
_PLAIN_CAPITALIZED_WORD_RE = re.compile(r"^[A-Z][a-z]+$")
_SPACE_BEFORE_PUNCT_RE = re.compile(r"\s+([.,;?!])")
_MULTI_SPACE_RE = re.compile(r"  +")
_ACRONYM_CASE_FIXES: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"^EGFR\b"), "eGFR"),
    (re.compile(r"^HBA1C\b"), "HbA1c"),
    (re.compile(r"^HS-CRP\b"), "hs-CRP"),
)
_NUM_RE = re.compile(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?")

MAX_REPORT_BULLET_WORDS = 34
MAX_VISIT_QUESTION_WORDS = 26
MAX_TOTAL_WORDS = 140

_AROUND_WINDOWS: dict[str, tuple[str, str]] = {
    "7 days before": ("Over the 7 days before the draw", "over the 7 days before"),
    "30 days before": ("Over the 30 days before the draw", "over the 30 days before"),
    "nearest within 7 days": ("Within 7 days of the draw", "within 7 days of the draw"),
    "at draw date": ("On the draw date", "on the draw date"),
}


def _clean_text(text: str) -> str:
    s = _MULTI_SPACE_RE.sub(" ", text.strip())
    s = _SPACE_BEFORE_PUNCT_RE.sub(r"\1", s)
    s = s.strip()
    for pat, replacement in _ACRONYM_CASE_FIXES:
        s = pat.sub(replacement, s)
    return s


def _word_count(text: str) -> int:
    return len(text.split())


def _in_sentence_metric_name(name: str) -> str:
    """Lowercase ordinary capitalized words while preserving medical acronyms."""
    return " ".join(
        w.lower() if _PLAIN_CAPITALIZED_WORD_RE.match(w) else w
        for w in name.strip().split()
    )


def _sentence_start_metric_name(name: str) -> str:
    mid = _in_sentence_metric_name(name)
    if not mid:
        return mid
    first = mid.split()[0]
    # Keep mixed-case acronyms like eGFR, HbA1c, hs-CRP untouched at sentence start.
    if any(ch.isupper() for ch in first[1:]):
        return mid
    return mid[0].upper() + mid[1:]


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


def _cluster_summary_np(cluster: ObservationCluster) -> tuple[str, Any]:
    """Return a (dedup_key, fresh pyrealb NP) for SUMMARY headers."""
    obs = cluster.all_observations
    if cluster.cause_id == CauseId.HEMATOLOGIC_CELLS and len(obs) == 1:
        code = obs[0].canonical_code
        name_l = obs[0].name.strip().lower()
        if code == "718-7" or name_l == "hemoglobin":
            return ("hemoglobin", NP(Q("hemoglobin")))
        if code == "6690-2" or name_l in {"white blood cell count", "wbc"}:
            return ("white blood cell levels", NP(Q("white blood cell"), N("level").n("p")).n("p"))
        if code == "777-3" or name_l in {"platelet count", "platelets"}:
            return ("platelet levels", NP(Q("platelet"), N("level").n("p")).n("p"))
    if cluster.cause_id == CauseId.LIPID_METABOLISM and obs:
        has_tg = any(o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides" for o in obs)
        has_chol = any(o.canonical_code != "2571-8" and o.name.strip().lower() != "triglycerides" for o in obs)
        if has_tg and not has_chol:
            return ("triglycerides", NP(Q("triglycerides")).n("p"))
        if has_tg and has_chol:
            return ("cholesterol and blood fats", NP(Q("cholesterol and blood fats")).n("p"))
        return ("cholesterol levels", NP(Q("cholesterol"), N("level").n("p")).n("p"))

    spec = CAUSE_REGISTRY[cluster.cause_id].summary_np_spec
    return (CAUSE_REGISTRY[cluster.cause_id].plain_label, _build_np_from_spec(spec))


def _dedup_summary_nps(clusters: Sequence[ObservationCluster]) -> list[Any]:
    seen: set[str] = set()
    nps: list[Any] = []
    for c in clusters:
        key, np = _cluster_summary_np(c)
        if key not in seen:
            seen.add(key)
            nps.append(np)
    return nps


def _cluster_domain_np_factory(cluster: ObservationCluster) -> Callable[[], Any]:
    if cluster.cause_id == CauseId.LIPID_METABOLISM:
        has_tg = any(
            o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides"
            for o in cluster.all_observations
        )
        if has_tg:
            return lambda: NP(Q("cholesterol and blood fats")).n("p")
        return lambda: NP(Q("cholesterol"), N("level").n("p")).n("p")
    spec = CAUSE_REGISTRY[cluster.cause_id].domain_np_spec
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
    sentence_start: bool = False,
) -> Any:
    """Build a fresh NP for a single observation, marking plural metric names."""
    parts: list[Any] = []
    if with_my:
        parts.append(D("my").pe(1).ow("s"))
        parts.append(Q(_in_sentence_metric_name(obs.name)))
    elif sentence_start:
        parts.append(Q(_sentence_start_metric_name(obs.name)))
    else:
        parts.append(Q(_in_sentence_metric_name(obs.name)))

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


def _metric_subject_with_gloss(
    obs: NormalizedObservation,
    *,
    include_gloss: bool,
    sentence_start: bool = True,
) -> Any:
    name_str = _sentence_start_metric_name(obs.name) if sentence_start else _in_sentence_metric_name(obs.name)
    gloss = resolve_metric_gloss(obs.canonical_code, obs.name) if include_gloss else None
    if gloss:
        np = NP(Q(f"{name_str}, {gloss},"))
    else:
        np = NP(Q(name_str))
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


def _realize_single_report_observation(
    obs: NormalizedObservation,
    *,
    budget: SentenceLengthBudget,
) -> str:
    """Realize a single-metric report bullet directly in plain layperson English."""
    include_gloss = budget != SentenceLengthBudget.COMPACT
    include_ref = budget != SentenceLengthBudget.COMPACT and bool(obs.range_text)
    ref_str = f" (ref {obs.range_text})" if include_ref else ""

    if obs.is_qualitative:
        subj = _metric_subject_with_gloss(obs, include_gloss=False, sentence_start=True)
        if obs.severity == Severity.CRITICAL:
            if obs.previous_value is not None:
                return _clean_text(
                    S(subj, VP(V("be"), Q("critically flagged"), Q(f"{obs.value} (previously {obs.previous_value})"))).realize()
                )
            return _clean_text(S(subj, VP(V("be"), Q("critically flagged"), Q(obs.value))).realize())
        if obs.previous_value is not None:
            return _clean_text(
                S(subj, VP(V("change").t("ps"), P("from"), Q(obs.previous_value), P("to"), Q(obs.value))).realize()
            )
        return _clean_text(S(subj, VP(V("be"), Q("flagged"), Q(obs.value))).realize())

    subj = _metric_subject_with_gloss(obs, include_gloss=include_gloss, sentence_start=True)
    val_unit = _fmt_val_unit(obs.value, obs.unit)

    if obs.severity == Severity.CRITICAL:
        dir_word = "high" if obs.direction == Direction.HIGH else "low"
        text = _clean_text(
            S(subj, VP(V("be"), Q(f"critically {dir_word} at {val_unit}{ref_str}"))).realize()
        )
        return text if text.endswith(".") else text + "."

    aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP and obs.previous_value
    aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN and obs.previous_value
    if aligned_up or aligned_down:
        verb = V("rise").t("ps") if aligned_up else V("fall").t("ps")
        dir_label = "above range" if aligned_up else "below range"
        text = _clean_text(
            S(
                subj,
                VP(verb, P("from"), Q(obs.previous_value), P("to"), Q(f"{val_unit}{ref_str}, {dir_label}")),
            ).realize()
        )
        return text if text.endswith(".") else text + "."

    if obs.direction == Direction.HIGH:
        phrase = f"above range at {val_unit}{ref_str}"
    elif obs.direction == Direction.LOW:
        phrase = f"below range at {val_unit}{ref_str}"
    else:
        phrase = f"outside range at {val_unit}{ref_str}"
    text = _clean_text(S(subj, VP(V("be"), Q(phrase))).realize())
    return text if text.endswith(".") else text + "."


def _realize_cluster_sentence(
    cluster: ObservationCluster,
    *,
    multi_cluster_index: int,
    budget: SentenceLengthBudget,
) -> str:
    obs_all = cluster.all_observations
    if len(obs_all) == 1:
        return _realize_single_report_observation(obs_all[0], budget=budget)

    buckets: list[tuple[str, tuple[NormalizedObservation, ...]]] = []
    if cluster.high_bucket:
        buckets.append(("high", cluster.high_bucket))
    if cluster.low_bucket:
        buckets.append(("low", cluster.low_bucket))
    if cluster.abnormal_bucket:
        buckets.append(("abnormal", cluster.abnormal_bucket))

    conn = select_connector(
        CausalityDirection.DOMAIN_TO_OBSERVATION,
        cluster.certainty,
        budget,
        multi_cluster_index,
        audience=Audience.LAYPERSON,
        cause_id=cluster.cause_id,
    )
    lead = conn.build(_cluster_domain_np_factory(cluster))
    if conn.requires_comma:
        lead = lead.a(",")

    if len(buckets) == 1:
        dw, obs_list = buckets[0]
        if dw == "abnormal":
            subjs = [_metric_np(o, budget=budget, include_prev=False) for o in obs_list]
            pred = VP(V("be"), Q("flagged abnormal"))
        else:
            subjs = [_metric_np(o, budget=budget, include_prev=False) for o in obs_list]
            pred = _direction_predicate(cluster.severity, dw)
        return _clean_text(S(lead, SP(_coord_np(subjs), pred)).realize())

    clauses = [
        _build_bucket_clause(obs_list, severity=cluster.severity, direction_word=dw, budget=budget)
        for dw, obs_list in buckets
    ]
    if len(clauses) == 2:
        return _clean_text(S(lead, clauses[0], C("while"), clauses[1]).realize())
    return _clean_text(S(lead, clauses[0], C("and"), clauses[1], C("while"), clauses[2]).realize())


def _realize_compact_cluster_summary(cluster: ObservationCluster, *, include_values: bool) -> str:
    obs_parts: list[Any] = []
    for o in cluster.all_observations:
        if include_values:
            obs_parts.append(NP(Q(_in_sentence_metric_name(o.name)), Q(f"({_fmt_val_unit(o.value, o.unit)})")))
        else:
            np = NP(Q(_in_sentence_metric_name(o.name)))
            obs_parts.append(np.n("p") if _is_plural_metric(o) else np)
    label = CAUSE_REGISTRY[cluster.cause_id].plain_label
    return _clean_text(S(PP(P("in"), NP(Q(label))).a(","), SP(_coord_np(obs_parts), VP(V("be"), Q("outside range")))).realize())


def _realize_overflow_report_bullet(clusters: Sequence[ObservationCluster]) -> str:
    parts: list[str] = []
    for c in clusters:
        parts.append(_realize_compact_cluster_summary(c, include_values=True).rstrip("."))
    joined = "; ".join(parts) + "."
    if _word_count(joined) > MAX_REPORT_BULLET_WORDS:
        names = [
            f"{CAUSE_REGISTRY[c.cause_id].plain_label} ({', '.join(_in_sentence_metric_name(o.name) for o in c.all_observations)})"
            for c in clusters
        ]
        joined = f"Also outside range: {'; '.join(names)}."
    return _clean_text(joined)


def _realize_report_summary_sentence(plan: ReportMicroPlan) -> str:
    critical_clusters = [c for c in plan.clusters if c.severity == Severity.CRITICAL]
    outside_clusters = [c for c in (*plan.clusters, *plan.overflow_clusters) if c.severity == Severity.OUTSIDE]

    if critical_clusters:
        area_nps = _dedup_summary_nps(critical_clusters)
        crit_clause = SP(_coord_np(area_nps), VP(V("be"), Q("critically outside range")))
        if outside_clusters:
            return _clean_text(
                S(
                    Q("Urgent doctor consultation needed —"),
                    crit_clause.a(","),
                    Q("with other flagged areas below"),
                ).realize()
            )
        return _clean_text(S(Q("Urgent doctor consultation needed —"), crit_clause).realize())

    if outside_clusters:
        area_nps = _dedup_summary_nps(outside_clusters)[:4]
        subj = _coord_np(area_nps)
        if len(_dedup_summary_nps(outside_clusters)) > 4:
            subj = _coord_np([*area_nps[:3], NP(Q("other areas"))])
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
    subjs = [
        _metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False, sentence_start=(i == 0))
        for i, o in enumerate(improved[:3])
    ]
    if len(improved) > 3:
        subjs.append(NP(Q(f"{len(improved) - 3} more")))
    return _clean_text(
        S(
            _coord_np(subjs),
            VP(V("return").t("ps"), P("to"), Q("normal range")),
        ).realize()
    )


def _format_around_clause(item: dict[str, Any]) -> str:
    label = str(item.get("label", "")).strip()
    value = str(item.get("value", "")).strip()
    if not label or not value:
        return ""
    ll = label.lower()
    if ll == "average sleep":
        return f"sleep averaged {value}"
    if ll == "average blood pressure":
        return f"blood pressure averaged {value}"
    if ll == "average daily steps":
        return f"daily steps averaged {value}"
    if ll == "resting heart rate":
        return f"resting heart rate averaged {value}"
    if ll == "exercise minutes":
        return f"exercise totaled {value}"
    if ll == "weight":
        return f"weight was {value}"
    if ll == "cycle day":
        return f"cycle day was {value}"
    return f"{ll} was {value}"


def _join_clauses_natural(clauses: Sequence[str]) -> str:
    if len(clauses) == 1:
        return clauses[0]
    if len(clauses) == 2:
        return f"{clauses[0]} and {clauses[1]}"
    return ", ".join(clauses[:-1]) + f" and {clauses[-1]}"


def _realize_around_bullet(window: str, items: Sequence[dict[str, Any]]) -> str:
    if window:
        clauses = [c for c in (_format_around_clause(it) for it in items[:3]) if c]
        if not clauses:
            return ""
        lead = _AROUND_WINDOWS.get(window, (f"In the {window}", f"in the {window}"))[0]
        return _clean_text(f"{lead}, {_join_clauses_natural(clauses)}.")

    grouped: dict[str, list[str]] = {}
    for it in items[:3]:
        c = _format_around_clause(it)
        if not c:
            continue
        win = str(it.get("window", "")).strip()
        grouped.setdefault(win, []).append(c)

    parts: list[str] = []
    for idx, (win, clauses) in enumerate(grouped.items()):
        joined = _join_clauses_natural(clauses)
        if win in _AROUND_WINDOWS:
            win_lead = _AROUND_WINDOWS[win][0] if idx == 0 else _AROUND_WINDOWS[win][1]
            parts.append(f"{win_lead}, {joined}")
        elif win:
            parts.append(f"{joined} ({win})")
        else:
            parts.append(joined)
    if not parts:
        return ""
    return _clean_text("; ".join(parts) + ".")


def generate_report_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> str:
    """Run all 4 Reiter & Dale stages to produce a layperson report_summary string."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_report_content(facts, mp_index=idx)
    plan = plan_report_clusters(content_plan, mp_index=idx)

    summary = _realize_report_summary_sentence(plan)
    bullets: list[str] = []
    multi_idx = 0

    for cluster in plan.clusters:
        is_multi = len(cluster.all_observations) > 1
        budget = SentenceLengthBudget.MEDIUM if is_multi else SentenceLengthBudget.SHORT
        line = _realize_cluster_sentence(cluster, multi_cluster_index=multi_idx, budget=budget)
        if _word_count(line) > MAX_REPORT_BULLET_WORDS:
            line = _realize_cluster_sentence(
                cluster, multi_cluster_index=multi_idx, budget=SentenceLengthBudget.COMPACT
            )
        if _word_count(line) > MAX_REPORT_BULLET_WORDS:
            line = _realize_compact_cluster_summary(cluster, include_values=True)
        bullets.append(line)
        if is_multi:
            multi_idx += 1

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
        multi_idx = 0
        for cluster in plan.clusters:
            is_multi = len(cluster.all_observations) > 1
            compact_bullets.append(
                _realize_cluster_sentence(
                    cluster, multi_cluster_index=multi_idx, budget=SentenceLengthBudget.COMPACT
                )
            )
            if is_multi:
                multi_idx += 1
        if plan.overflow_clusters:
            compact_bullets.append(_realize_overflow_report_bullet(plan.overflow_clusters))
        if plan.improved_to_normal:
            compact_bullets.append(_realize_improved_bullet(plan.improved_to_normal))
        for win, items in plan.around_groups:
            line = _realize_around_bullet(win, items)
            if line and _word_count(_assemble(summary, [*compact_bullets, line])) <= MAX_TOTAL_WORDS:
                compact_bullets.append(line)
        output = _assemble(summary, compact_bullets)

    return output


def _realize_visit_summary(plan: VisitMicroPlan) -> str:
    if plan.has_critical:
        crit_clusters = [c for c in plan.question_clusters if c.severity == Severity.CRITICAL]
        crit_nps = _dedup_summary_nps(crit_clusters)[:3]
        if not crit_nps:
            crit_nps = [_build_np_from_spec(CAUSE_REGISTRY[cid].summary_np_spec) for cid in plan.critical_causes[:3]]
        return _clean_text(
            S(
                Q("Urgent review needed at this visit for"),
                _coord_np(crit_nps),
            ).realize()
        )
    if plan.has_actionable:
        all_act_clusters = [*plan.question_clusters, *plan.merged_overflow_clusters]
        dedup_nps = _dedup_summary_nps(all_act_clusters)
        area_nps = dedup_nps[:4]
        subj = _coord_np(area_nps)
        if len(dedup_nps) > 4:
            subj = _coord_np([*area_nps[:3], NP(Q("other areas"))])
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


def _visit_shift_clause(
    obs: NormalizedObservation,
    *,
    with_my: bool,
    include_prev: bool,
) -> Any:
    name_np = NP(D("my").pe(1).ow("s"), Q(_in_sentence_metric_name(obs.name))) if with_my else NP(Q(_in_sentence_metric_name(obs.name)))
    if _is_plural_metric(obs):
        name_np = name_np.n("p")
    val_unit = _fmt_val_unit(obs.value, obs.unit)

    if obs.is_qualitative:
        if include_prev and obs.previous_value is not None:
            return SP(name_np, VP(V("change").t("ps"), P("from"), Q(obs.previous_value), P("to"), Q(obs.value)))
        return SP(name_np, VP(V("be").t("ps"), Q("flagged"), Q(obs.value)))

    if obs.severity == Severity.CRITICAL:
        if obs.change_direction == ChangeDirection.DOWN and obs.direction == Direction.LOW:
            return SP(name_np, VP(V("drop").t("ps"), Q(f"critically low to {val_unit}")))
        if obs.change_direction == ChangeDirection.UP and obs.direction == Direction.HIGH:
            return SP(name_np, VP(V("rise").t("ps"), Q(f"critically high to {val_unit}")))
        dir_word = "high" if obs.direction == Direction.HIGH else "low"
        return SP(name_np, VP(V("be"), Q(f"critically {dir_word} at {val_unit}")))

    aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
    aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
    if aligned_up or aligned_down:
        verb = V("rise").t("ps") if aligned_up else V("fall").t("ps")
        if include_prev and obs.previous_value is not None:
            return SP(name_np, VP(verb, P("from"), Q(obs.previous_value), P("to"), Q(val_unit)))
        return SP(name_np, VP(verb, P("to"), Q(val_unit)))

    if obs.direction == Direction.HIGH:
        return SP(name_np, VP(V("be"), Q(f"above range at {val_unit}")))
    if obs.direction == Direction.LOW:
        return SP(name_np, VP(V("be"), Q(f"below range at {val_unit}")))
    return SP(name_np, VP(V("be"), Q(f"outside range at {val_unit}")))


def _realize_visit_cluster_question(
    cluster: ObservationCluster,
    *,
    cluster_index: int,
    compact: bool = False,
) -> str:
    """Realize a direct patient-to-doctor question with zero organ/domain clutter."""
    obs_list = cluster.all_observations
    is_unret = cluster.source_kind == "visit_unretested"
    # For shift questions, "this change" vs "these changes" tracks item count;
    # for unretested questions, pronoun "it" vs "them" tracks grammatical number.
    is_plural_stem = (len(obs_list) > 1 or _is_plural_metric(obs_list[0])) if is_unret else (len(obs_list) > 1)
    _, stem_tail = select_question_stem(
        cluster.severity,
        is_unretested=is_unret,
        is_plural=is_plural_stem,
        cluster_index=cluster_index,
    )

    if is_unret:
        if len(obs_list) == 1:
            o = obs_list[0]
            subj = NP(D("my").pe(1).ow("s"), Q(_in_sentence_metric_name(o.name)))
            if _is_plural_metric(o):
                subj = subj.n("p")
            date_part = f" on {o.date}" if (not compact and o.date) else ""
            if o.is_qualitative:
                pred = VP(V("be").t("ps"), Q(f"flagged {o.value}{date_part}"))
            elif o.direction == Direction.HIGH:
                pred = VP(V("be").t("ps"), Q(f"high at {_fmt_val_unit(o.value, o.unit)}{date_part}"))
            elif o.direction == Direction.LOW:
                pred = VP(V("be").t("ps"), Q(f"low at {_fmt_val_unit(o.value, o.unit)}{date_part}"))
            else:
                pred = VP(V("be").t("ps"), Q(f"flagged outside range{date_part}"))
            return _clean_text(S(subj, pred, Q(stem_tail)).realize().rstrip("."))
        subjs = [
            _metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False, with_my=(i == 0))
            if not compact
            else (NP(D("my").pe(1).ow("s"), Q(_in_sentence_metric_name(o.name))) if i == 0 else NP(Q(_in_sentence_metric_name(o.name))))
            for i, o in enumerate(obs_list)
        ]
        pred = VP(V("be").t("ps"), Q("flagged outside range"))
        return _clean_text(S(_coord_np(subjs), pred, Q(stem_tail)).realize().rstrip("."))

    # Single-metric shift
    if len(obs_list) == 1:
        clause = _visit_shift_clause(obs_list[0], with_my=True, include_prev=(not compact))
        return _clean_text(S(clause, Q(stem_tail)).realize().rstrip("."))

    # Multi-metric opposite-direction cluster
    if cluster.high_bucket and cluster.low_bucket:
        if compact:
            high_names = [
                NP(D("my").pe(1).ow("s"), Q(_in_sentence_metric_name(o.name))) if i == 0 else NP(Q(_in_sentence_metric_name(o.name)))
                for i, o in enumerate(cluster.high_bucket)
            ]
            low_names = [
                NP(D("my").pe(1).ow("s"), Q(_in_sentence_metric_name(o.name))) if i == 0 else NP(Q(_in_sentence_metric_name(o.name)))
                for i, o in enumerate(cluster.low_bucket)
            ]
            high_part = SP(_coord_np(high_names), VP(V("move").t("ps"), Q("above range")))
            low_part = SP(_coord_np(low_names), VP(V("move").t("ps"), Q("below range")))
            return _clean_text(S(high_part, C("while"), low_part, Q(stem_tail)).realize().rstrip("."))
        high_part = (
            _visit_shift_clause(cluster.high_bucket[0], with_my=True, include_prev=False)
            if len(cluster.high_bucket) == 1
            else SP(
                _coord_np([_metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False, with_my=(i == 0)) for i, o in enumerate(cluster.high_bucket)]),
                VP(V("move").t("ps"), Q("above range")),
            )
        )
        low_part = (
            _visit_shift_clause(cluster.low_bucket[0], with_my=True, include_prev=False)
            if len(cluster.low_bucket) == 1
            else SP(
                _coord_np([_metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False, with_my=(i == 0)) for i, o in enumerate(cluster.low_bucket)]),
                VP(V("move").t("ps"), Q("below range")),
            )
        )
        return _clean_text(S(high_part, C("while"), low_part, Q(stem_tail)).realize().rstrip("."))

    # Multi-metric same-direction cluster
    subjs = [
        _metric_np(o, budget=SentenceLengthBudget.COMPACT, include_prev=False, with_my=(i == 0))
        if not compact
        else (NP(D("my").pe(1).ow("s"), Q(_in_sentence_metric_name(o.name))) if i == 0 else NP(Q(_in_sentence_metric_name(o.name))))
        for i, o in enumerate(obs_list)
    ]
    if cluster.high_bucket and not cluster.abnormal_bucket:
        pred = VP(V("move").t("ps"), Q("above range"))
    elif cluster.low_bucket and not cluster.abnormal_bucket:
        pred = VP(V("move").t("ps"), Q("below range"))
    else:
        pred = VP(V("be").t("ps"), Q("flagged abnormal"))
    return _clean_text(S(_coord_np(subjs), pred, Q(stem_tail)).realize().rstrip("."))


def _realize_visit_merged_question(clusters: Sequence[ObservationCluster]) -> str:
    names: list[str] = []
    for c in clusters:
        for o in c.all_observations:
            nm = _in_sentence_metric_name(o.name)
            if nm not in names:
                names.append(nm)
    if len(names) == 1:
        joined = names[0]
    elif len(names) == 2:
        joined = f"{names[0]} and {names[1]}"
    else:
        joined = ", ".join(names[:-1]) + f" and {names[-1]}"
    text = f"Should we also review my {joined} changes?"
    if _word_count(text) > MAX_VISIT_QUESTION_WORDS:
        text = f"Should we also review {joined}?"
    return _clean_text(text)


def _home_change_verb(prev_avg: str, curr_avg: str) -> str:
    mp = _NUM_RE.search(prev_avg.replace(",", ""))
    mc = _NUM_RE.search(curr_avg.replace(",", ""))
    if mp and mc:
        pv = float(mp.group(0).replace(",", ""))
        cv = float(mc.group(0).replace(",", ""))
        if cv > pv:
            return "rose"
        if cv < pv:
            return "dropped"
    return "shifted"


def _realize_visit_extra_question(kind: str, payload: Any) -> str:
    if kind == "hba1c" and isinstance(payload, dict):
        return _clean_text(
            f"My HbA1c is {payload.get('hba1cPercent')}% while my home glucose averaged "
            f"{payload.get('homeAverageGlucose')} {payload.get('glucoseUnit', 'mg/dL')} — why might those differ?"
        )
    if kind == "trend" and isinstance(payload, dict):
        test_name = _in_sentence_metric_name(str(payload.get("test", "")))
        direction = str(payload.get("direction", "")).strip()
        return _clean_text(f"My {test_name} has drifted {direction} within range — is that worth watching?")
    if kind == "home" and isinstance(payload, dict):
        metric = _in_sentence_metric_name(str(payload.get("metric", "")).strip())
        prev_avg = str(payload.get("previousAverage", "")).strip()
        curr_avg = str(payload.get("currentAverage", "")).strip()
        unit = str(payload.get("unit", "")).strip()
        verb = _home_change_verb(prev_avg, curr_avg)
        return _clean_text(
            f"My average {metric} {verb} from {_fmt_val_unit(prev_avg, unit)} to "
            f"{_fmt_val_unit(curr_avg, unit)} — is that worth discussing?"
        )
    return "Are there any routine checks to keep in mind before the next visit?"


def generate_visit_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> str:
    """Run all 4 Reiter & Dale stages to produce doctor-facing visit_prep notes."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_visit_content(facts, mp_index=idx)
    plan = plan_visit_clusters(content_plan, mp_index=idx)

    summary = _realize_visit_summary(plan)
    questions: list[str] = []

    shift_idx = 0
    unret_idx = 0
    for cluster in plan.question_clusters:
        if cluster.source_kind == "visit_unretested":
            ci = unret_idx
            unret_idx += 1
        else:
            ci = shift_idx
            shift_idx += 1
        q = _realize_visit_cluster_question(cluster, cluster_index=ci, compact=False)
        if _word_count(q) > MAX_VISIT_QUESTION_WORDS:
            q = _realize_visit_cluster_question(cluster, cluster_index=ci, compact=True)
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
        shift_idx = 0
        unret_idx = 0
        for cluster in plan.question_clusters:
            if cluster.source_kind == "visit_unretested":
                ci = unret_idx
                unret_idx += 1
            else:
                ci = shift_idx
                shift_idx += 1
            q = _realize_visit_cluster_question(cluster, cluster_index=ci, compact=True)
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
