"""Audience-aware syntactic connector and question-stem builders for pyrealb.

Layperson report builders use front-framed topic connectors for multi-metric
clusters (never awkward trailing domain clauses). Clinician question stems are
governed by (Severity, is_unretested, is_plural, SentenceLengthBudget) and omit
all domain/organ labels. Every builder receives a fresh NP factory callable so
no pyrealb object is ever reused or mutated across sentences (Edge Case #4).
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

from pyrealb import P, PP, Q

from narrative.nlg.schema import (
    Audience,
    CausalityDirection,
    CauseId,
    Certainty,
    SentenceLengthBudget,
    Severity,
)

NpFactory = Callable[[], Any]


@dataclass(frozen=True)
class ConnectorBuilder:
    id: str
    audience: Audience
    causality_direction: CausalityDirection
    certainties: frozenset[Certainty]
    budgets: frozenset[SentenceLengthBudget]
    build: Callable[[NpFactory], Any]
    requires_comma: bool = False
    excluded_causes: frozenset[CauseId] = frozenset()


@dataclass(frozen=True)
class QuestionStemBuilder:
    id: str
    audience: Audience
    severities: frozenset[Severity]
    is_unretested: bool
    singular_tail: str
    plural_tail: str


_ALL_CERTAINTIES = frozenset(Certainty)
_ALL_BUDGETS = frozenset(SentenceLengthBudget)

CONNECTOR_BUILDERS: tuple[ConnectorBuilder, ...] = (
    # Layperson front-framed topic builders for multi-metric clusters
    ConnectorBuilder(
        id="lay_frame_for",
        audience=Audience.LAYPERSON,
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("for"), np_f()),
        requires_comma=True,
        excluded_causes=frozenset({CauseId.URINARY_FINDINGS}),
    ),
    ConnectorBuilder(
        id="lay_frame_in",
        audience=Audience.LAYPERSON,
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("in"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="lay_frame_across",
        audience=Audience.LAYPERSON,
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("across"), np_f()),
        requires_comma=True,
        excluded_causes=frozenset({CauseId.URINARY_FINDINGS}),
    ),
    ConnectorBuilder(
        id="lay_frame_on",
        audience=Audience.LAYPERSON,
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(Q("on"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="lay_frame_with",
        audience=Audience.LAYPERSON,
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("with"), np_f()),
        requires_comma=True,
        excluded_causes=frozenset({CauseId.URINARY_FINDINGS}),
    ),
)

QUESTION_STEM_BUILDERS: tuple[QuestionStemBuilder, ...] = (
    # Critical shifts
    QuestionStemBuilder(
        id="doc_crit_urgency",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.CRITICAL}),
        is_unretested=False,
        singular_tail="— how urgently should we address this?",
        plural_tail="— how urgently should we address these?",
    ),
    QuestionStemBuilder(
        id="doc_crit_next_steps",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.CRITICAL}),
        is_unretested=False,
        singular_tail="— what immediate next steps do we need?",
        plural_tail="— what immediate next steps do we need?",
    ),
    # Outside-range shifts (rotated so consecutive questions vary naturally)
    QuestionStemBuilder(
        id="doc_out_concern",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.OUTSIDE}),
        is_unretested=False,
        singular_tail="— is this change a concern?",
        plural_tail="— are these changes a concern?",
    ),
    QuestionStemBuilder(
        id="doc_out_interpret",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.OUTSIDE}),
        is_unretested=False,
        singular_tail="— how should we interpret this shift?",
        plural_tail="— how should we interpret these shifts?",
    ),
    QuestionStemBuilder(
        id="doc_out_followup",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.OUTSIDE}),
        is_unretested=False,
        singular_tail="— is this worth following up on?",
        plural_tail="— are these worth following up on?",
    ),
    QuestionStemBuilder(
        id="doc_out_make_of",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.OUTSIDE}),
        is_unretested=False,
        singular_tail="— what should we make of this?",
        plural_tail="— what should we make of these?",
    ),
    # Unretested abnormal findings
    QuestionStemBuilder(
        id="doc_unret_recheck",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.CRITICAL, Severity.OUTSIDE}),
        is_unretested=True,
        singular_tail="— should we recheck it?",
        plural_tail="— should we recheck them?",
    ),
    QuestionStemBuilder(
        id="doc_unret_repeat",
        audience=Audience.CLINICIAN_QUESTION,
        severities=frozenset({Severity.CRITICAL, Severity.OUTSIDE}),
        is_unretested=True,
        singular_tail="— is it time to repeat this test?",
        plural_tail="— is it time to repeat these tests?",
    ),
)


def eligible_connectors(
    causality_direction: CausalityDirection,
    certainty: Certainty,
    length_budget: SentenceLengthBudget,
    *,
    audience: Audience = Audience.LAYPERSON,
    cause_id: CauseId | None = None,
) -> tuple[ConnectorBuilder, ...]:
    exact = tuple(
        b
        for b in CONNECTOR_BUILDERS
        if b.audience == audience
        and b.causality_direction == causality_direction
        and certainty in b.certainties
        and length_budget in b.budgets
        and (cause_id is None or cause_id not in b.excluded_causes)
    )
    if exact:
        return exact
    return tuple(
        b
        for b in CONNECTOR_BUILDERS
        if b.audience == audience and b.causality_direction == causality_direction
    )


def select_connector(
    causality_direction: CausalityDirection,
    certainty: Certainty,
    length_budget: SentenceLengthBudget,
    cluster_index: int,
    *,
    audience: Audience = Audience.LAYPERSON,
    cause_id: CauseId | None = None,
) -> ConnectorBuilder:
    candidates = eligible_connectors(
        causality_direction,
        certainty,
        length_budget,
        audience=audience,
        cause_id=cause_id,
    )
    return candidates[cluster_index % len(candidates)]


def select_question_stem(
    severity: Severity,
    *,
    is_unretested: bool,
    is_plural: bool,
    cluster_index: int,
) -> tuple[QuestionStemBuilder, str]:
    candidates = tuple(
        b
        for b in QUESTION_STEM_BUILDERS
        if b.audience == Audience.CLINICIAN_QUESTION
        and b.is_unretested == is_unretested
        and severity in b.severities
    )
    if not candidates:
        candidates = tuple(b for b in QUESTION_STEM_BUILDERS if b.is_unretested == is_unretested)
    chosen = candidates[cluster_index % len(candidates)]
    return chosen, (chosen.plural_tail if is_plural else chosen.singular_tail)
