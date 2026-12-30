"""Deterministic 4-stage Reiter & Dale NLG pipeline using pyrealb."""

from narrative.nlg.realizer import (
    generate_narrative,
    generate_report_narrative,
    generate_visit_narrative,
)

__all__ = [
    "generate_narrative",
    "generate_report_narrative",
    "generate_visit_narrative",
]
