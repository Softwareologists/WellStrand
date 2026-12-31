"""Dart-portable 4-stage Reiter & Dale NLG pipeline (zero pyrealb dependency)."""

from __future__ import annotations

from datetime import date
from typing import Any

from narrative.nlg.cause_registry import MedlinePlusIndex, load_medlineplus_index
from narrative.nlg.microplanner import plan_report_clusters, plan_visit_clusters
from narrative.nlg.content_planner import determine_report_content, determine_visit_content
from narrative.nlg.realizer import (
    realize_report,
    realize_report_structured,
    realize_visit,
    realize_visit_structured,
)
from narrative.nlg.schema import ReportNarrative, VisitNarrative
from narrative.nlg.strings import ENGLISH_STRINGS, NarrativeStrings


def generate_report_structured(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> ReportNarrative:
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_report_content(facts, mp_index=idx)
    micro_plan = plan_report_clusters(content_plan, mp_index=idx)
    return realize_report_structured(micro_plan, strings=strings)


def generate_visit_structured(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
    today: date | None = None,
) -> VisitNarrative:
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_visit_content(facts, mp_index=idx, today=today)
    micro_plan = plan_visit_clusters(content_plan, mp_index=idx)
    return realize_visit_structured(micro_plan, strings=strings)


def generate_report_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> str:
    return generate_report_structured(facts, mp_index=mp_index, strings=strings).to_wire_text()


def generate_visit_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
    today: date | None = None,
) -> str:
    return generate_visit_structured(facts, mp_index=mp_index, strings=strings, today=today).to_wire_text()


def generate_narrative(
    task: str,
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
    today: date | None = None,
) -> str:
    if task == "report_summary":
        return generate_report_narrative(facts, mp_index=mp_index, strings=strings)
    if task == "visit_prep":
        return generate_visit_narrative(facts, mp_index=mp_index, strings=strings, today=today)
    raise ValueError(f"Unsupported task: {task!r}")


__all__ = [
    "generate_narrative",
    "generate_report_narrative",
    "generate_report_structured",
    "generate_visit_narrative",
    "generate_visit_structured",
    "realize_report",
    "realize_report_structured",
    "realize_visit",
    "realize_visit_structured",
]
