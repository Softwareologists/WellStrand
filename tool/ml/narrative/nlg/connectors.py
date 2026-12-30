"""Constrained syntactic connector builders for pyrealb surface realization.

Each builder is selected by (CausalityDirection, Certainty, SentenceLengthBudget)
and rotated deterministically across consecutive clusters (Edge Case #3).
Every builder receives a fresh NP factory callable so no pyrealb object is ever
reused or mutated across sentences (Edge Case #4).
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

from pyrealb import A, AP, Adv, P, PP, V

from narrative.nlg.schema import CausalityDirection, Certainty, SentenceLengthBudget

NpFactory = Callable[[], Any]


@dataclass(frozen=True)
class ConnectorBuilder:
    id: str
    causality_direction: CausalityDirection
    certainties: frozenset[Certainty]
    budgets: frozenset[SentenceLengthBudget]
    build: Callable[[NpFactory], Any]
    requires_comma: bool = False


_ALL_CERTAINTIES = frozenset(Certainty)
_STD_BUDGETS = frozenset({SentenceLengthBudget.SHORT, SentenceLengthBudget.MEDIUM})
_ALL_BUDGETS = frozenset(SentenceLengthBudget)

CONNECTOR_BUILDERS: tuple[ConnectorBuilder, ...] = (
    # OBSERVATION_TO_DOMAIN — HIGH certainty
    ConnectorBuilder(
        id="obs_high_affecting",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.HIGH}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("affect").t("pr"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="obs_high_involving",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.HIGH}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("involve").t("pr"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="obs_high_reflecting",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.HIGH}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("reflect").t("pr"), np_f()),
        requires_comma=True,
    ),
    # OBSERVATION_TO_DOMAIN — MODERATE certainty
    ConnectorBuilder(
        id="obs_mod_related_to",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.MODERATE}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("relate").t("pp"), P("to"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="obs_mod_linked_to",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.MODERATE}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("link").t("pp"), P("to"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="obs_mod_associated_with",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.MODERATE}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("associate").t("pp"), P("with"), np_f()),
        requires_comma=True,
    ),
    # OBSERVATION_TO_DOMAIN — TENTATIVE certainty
    ConnectorBuilder(
        id="obs_tent_consistent_with",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.TENTATIVE}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: AP(A("consistent"), P("with"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="obs_tent_aligning_with",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.TENTATIVE}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("align").t("pr"), P("with"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="obs_tent_possibly_linked_to",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=frozenset({Certainty.TENTATIVE}),
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(Adv("possibly"), V("link").t("pp"), P("to"), np_f()),
        requires_comma=True,
    ),
    # OBSERVATION_TO_DOMAIN — COMPACT budget
    ConnectorBuilder(
        id="obs_compact_in",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=_ALL_CERTAINTIES,
        budgets=frozenset({SentenceLengthBudget.COMPACT}),
        build=lambda np_f: PP(P("in"), np_f()),
        requires_comma=False,
    ),
    ConnectorBuilder(
        id="obs_compact_within",
        causality_direction=CausalityDirection.OBSERVATION_TO_DOMAIN,
        certainties=_ALL_CERTAINTIES,
        budgets=frozenset({SentenceLengthBudget.COMPACT}),
        build=lambda np_f: PP(P("within"), np_f()),
        requires_comma=False,
    ),
    # DOMAIN_TO_OBSERVATION (front-framed)
    ConnectorBuilder(
        id="dom_within",
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("within"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="dom_in",
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("in"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="dom_for",
        causality_direction=CausalityDirection.DOMAIN_TO_OBSERVATION,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("for"), np_f()),
        requires_comma=True,
    ),
    # TEMPORAL_SHIFT (visit_prep & shift statements)
    ConnectorBuilder(
        id="shift_in",
        causality_direction=CausalityDirection.TEMPORAL_SHIFT,
        certainties=_ALL_CERTAINTIES,
        budgets=_ALL_BUDGETS,
        build=lambda np_f: PP(P("in"), np_f()),
        requires_comma=False,
    ),
    ConnectorBuilder(
        id="shift_affecting",
        causality_direction=CausalityDirection.TEMPORAL_SHIFT,
        certainties=_ALL_CERTAINTIES,
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("affect").t("pr"), np_f()),
        requires_comma=True,
    ),
    ConnectorBuilder(
        id="shift_related_to",
        causality_direction=CausalityDirection.TEMPORAL_SHIFT,
        certainties=_ALL_CERTAINTIES,
        budgets=_STD_BUDGETS,
        build=lambda np_f: PP(V("relate").t("pp"), P("to"), np_f()),
        requires_comma=True,
    ),
)


def eligible_connectors(
    causality_direction: CausalityDirection,
    certainty: Certainty,
    length_budget: SentenceLengthBudget,
) -> tuple[ConnectorBuilder, ...]:
    exact = tuple(
        b
        for b in CONNECTOR_BUILDERS
        if b.causality_direction == causality_direction
        and certainty in b.certainties
        and length_budget in b.budgets
    )
    if exact:
        return exact
    # Deterministic fallback across budget tiers while preserving direction & certainty.
    by_dir_cert = tuple(
        b
        for b in CONNECTOR_BUILDERS
        if b.causality_direction == causality_direction and certainty in b.certainties
    )
    if by_dir_cert:
        return by_dir_cert
    return tuple(b for b in CONNECTOR_BUILDERS if b.causality_direction == causality_direction)


def select_connector(
    causality_direction: CausalityDirection,
    certainty: Certainty,
    length_budget: SentenceLengthBudget,
    cluster_index: int,
) -> ConnectorBuilder:
    candidates = eligible_connectors(causality_direction, certainty, length_budget)
    return candidates[cluster_index % len(candidates)]
