"""Lean, Dart-portable typed semantic schema for the 4-stage NLG pipeline.

Includes structured output models (`ReportNarrative`, `VisitNarrative`,
`VisitQuestionItem`) mirroring WellStrand's Flutter/Dart domain contracts.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import Enum
from typing import Any


class Severity(str, Enum):
    CRITICAL = "critical"
    OUTSIDE = "outside"
    NON_ACTIONABLE = "non_actionable"
    NORMAL = "normal"
    UNKNOWN = "unknown"


class Direction(str, Enum):
    HIGH = "high"
    LOW = "low"
    ABNORMAL = "abnormal"
    NORMAL = "normal"


class ChangeDirection(str, Enum):
    UP = "up"
    DOWN = "down"
    SAME = "same"
    NEW_ABNORMAL = "new_abnormal"
    IMPROVED_TO_NORMAL = "improved_to_normal"


class CauseId(str, Enum):
    RENAL_FILTRATION = "renal_filtration"
    HEPATIC_FUNCTION = "hepatic_function"
    GLYCEMIC_CONTROL = "glycemic_control"
    LIPID_METABOLISM = "lipid_metabolism"
    HEMATOLOGIC_CELLS = "hematologic_cells"
    THYROID_REGULATION = "thyroid_regulation"
    ELECTROLYTE_FLUID = "electrolyte_fluid"
    URINARY_FINDINGS = "urinary_findings"
    OTHER_CLINICAL = "other_clinical"


class GrammaticalNumber(str, Enum):
    SINGULAR = "singular"
    PLURAL = "plural"


class LengthBudget(str, Enum):
    STANDARD = "standard"
    COMPACT = "compact"


@dataclass(frozen=True)
class NormalizedObservation:
    """Stage 1 atomic observation record."""

    name: str
    canonical_code: str
    panel: str
    value: str
    unit: str
    range_text: str
    severity: Severity
    direction: Direction
    candidate_causes: tuple[CauseId, ...]
    primary_cause: CauseId
    previous_value: str | None = None
    previous_unit: str = ""
    previous_was_out_of_range: bool = False
    change_direction: ChangeDirection = ChangeDirection.SAME
    is_qualitative: bool = False
    improved_to_normal: bool = False
    date: str = ""
    source_kind: str = "report"


@dataclass(frozen=True)
class ReportContentPlan:
    """Stage 2 content plan for report_summary with normals collapsed."""

    total_count: int
    normal_count: int
    unknown_count: int
    has_prior_results: bool
    critical_observations: tuple[NormalizedObservation, ...]
    outside_observations: tuple[NormalizedObservation, ...]
    non_actionable_observations: tuple[NormalizedObservation, ...]
    improved_to_normal: tuple[NormalizedObservation, ...]
    around_context: tuple[dict[str, Any], ...] = ()


@dataclass(frozen=True)
class VisitContentPlan:
    """Stage 2 content plan for visit_prep with normal changes collapsed."""

    critical_changes: tuple[NormalizedObservation, ...]
    outside_changes: tuple[NormalizedObservation, ...]
    unretested: tuple[NormalizedObservation, ...]
    in_range_trends: tuple[dict[str, Any], ...] = ()
    home_metric_changes: tuple[dict[str, Any], ...] = ()
    hba1c: dict[str, Any] | None = None
    between_visits: tuple[dict[str, Any], ...] = ()
    gaps: tuple[dict[str, Any], ...] = ()


@dataclass(frozen=True)
class ObservationCluster:
    """Stage 3 grouped cluster keyed strictly by (severity, cause_id)."""

    severity: Severity
    cause_id: CauseId
    high_bucket: tuple[NormalizedObservation, ...] = ()
    low_bucket: tuple[NormalizedObservation, ...] = ()
    abnormal_bucket: tuple[NormalizedObservation, ...] = ()
    medlineplus_correlated: bool = False
    source_kind: str = "report"
    budget: LengthBudget = LengthBudget.STANDARD

    @property
    def all_observations(self) -> tuple[NormalizedObservation, ...]:
        return self.high_bucket + self.low_bucket + self.abnormal_bucket


@dataclass(frozen=True)
class SummaryArea:
    """Typed summary area key & localized label metadata."""

    cause_id: CauseId
    label: str
    number: GrammaticalNumber
    has_conjunction: bool = False


@dataclass(frozen=True)
class ReportMicroPlan:
    """Stage 3 microplan for report_summary."""

    total_count: int
    normal_count: int
    unknown_count: int
    has_prior_results: bool
    critical_areas: tuple[SummaryArea, ...]
    critical_direction: Direction | None
    outside_areas: tuple[SummaryArea, ...]
    has_extra_outside_areas: bool
    qualitative_only_abnormal: bool
    clusters: tuple[ObservationCluster, ...]
    overflow_clusters: tuple[ObservationCluster, ...] = ()
    non_actionable_note_items: tuple[NormalizedObservation, ...] = ()
    improved_to_normal: tuple[NormalizedObservation, ...] = ()
    around_groups: tuple[tuple[str, tuple[dict[str, Any], ...]], ...] = ()
    seed: int = 0


@dataclass(frozen=True)
class VisitMicroPlan:
    """Stage 3 microplan for visit_prep (strictly <= 4 question slots)."""

    critical_areas: tuple[SummaryArea, ...]
    has_additional_critical_others: bool
    shift_areas: tuple[SummaryArea, ...]
    unretested_areas: tuple[SummaryArea, ...]
    has_extra_areas: bool
    question_clusters: tuple[ObservationCluster, ...]
    merged_overflow_clusters: tuple[ObservationCluster, ...] = ()
    extra_slots: tuple[tuple[str, Any], ...] = ()
    seed: int = 0


@dataclass(frozen=True)
class ReportNarrative:
    """Structured report summary output matching Flutter `ReportExplanationSection`."""

    summary: str
    highlights: tuple[str, ...]

    def to_wire_text(self) -> str:
        lines = ["SUMMARY:", self.summary, "HIGHLIGHTS:"]
        lines.extend(f"- {h}" for h in self.highlights)
        return "\n".join(lines)


@dataclass(frozen=True)
class VisitQuestionItem:
    """Structured visit question with stable deterministic ID and kind."""

    id: str
    kind: str
    text: str


@dataclass(frozen=True)
class VisitNarrative:
    """Structured visit prep output matching Flutter `VisitPrep`."""

    summary: str
    questions: tuple[VisitQuestionItem, ...]

    def to_wire_text(self) -> str:
        lines = ["SUMMARY:", self.summary, "QUESTIONS:"]
        lines.extend(f"- {q.text}" for q in self.questions)
        return "\n".join(lines)
