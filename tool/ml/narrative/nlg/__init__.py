"""Dart-portable 4-stage Reiter & Dale NLG pipeline (zero pyrealb dependency)."""

from __future__ import annotations

from datetime import date
from typing import Any

from narrative.nlg.cause_registry import MedlinePlusIndex, load_medlineplus_index
from narrative.nlg.microplanner import plan_report_clusters, plan_visit_clusters
from narrative.nlg.normalizer import determine_report_content, determine_visit_content
from narrative.nlg.realizer import realize_report, realize_visit
from narrative.nlg.strings import ENGLISH_STRINGS, NarrativeStrings


def generate_report_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
) -> str:
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_report_content(facts, mp_index=idx)
    micro_plan = plan_report_clusters(content_plan, mp_index=idx)
    return realize_report(micro_plan, strings=strings)


def generate_visit_narrative(
    facts: dict[str, Any],
    *,
    mp_index: MedlinePlusIndex | None = None,
    strings: NarrativeStrings = ENGLISH_STRINGS,
    today: date | None = None,
) -> str:
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    content_plan = determine_visit_content(facts, mp_index=idx, today=today)
    micro_plan = plan_visit_clusters(content_plan, mp_index=idx)
    return realize_visit(micro_plan, strings=strings)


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
    "generate_visit_narrative",
    "realize_report",
    "realize_visit",
]
