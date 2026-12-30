"""Typed semantic schema for the 4-stage Reiter & Dale NLG pipeline."""

from __future__ import annotations

from dataclasses import dataclass, field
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


class CausalityDirection(str, Enum):
    OBSERVATION_TO_DOMAIN = "observation_to_domain"
    DOMAIN_TO_OBSERVATION = "domain_to_observation"
    TEMPORAL_SHIFT = "temporal_shift"


class Certainty(str, Enum):
    HIGH = "high"
    MODERATE = "moderate"
    TENTATIVE = "tentative"


class SentenceLengthBudget(str, Enum):
    SHORT = "short"
    MEDIUM = "medium"
    COMPACT = "compact"


class Audience(str, Enum):
    LAYPERSON = "layperson"
    CLINICIAN_QUESTION = "clinician_question"


@dataclass(frozen=True)
class NormalizedObservation:
    """Stage 1 atomic record representing a single lab or metric observation."""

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
    previous_date: str | None = None
    change_direction: ChangeDirection = ChangeDirection.SAME
    change_amount: str = ""
    is_qualitative: bool = False
    improved_to_normal: bool = False
    medlineplus_page_id: str | None = None
    context: tuple[str, ...] = ()
    date: str = ""
    source_kind: str = "report"


@dataclass(frozen=True)
class ReportContentPlan:
    """Stage 2 content plan for report_summary with normals collapsed."""

    report: str
    date: str
    total_count: int
    normal_count: int
    all_normal_flag: bool
    critical_observations: tuple[NormalizedObservation, ...]
    outside_observations: tuple[NormalizedObservation, ...]
    non_actionable_observations: tuple[NormalizedObservation, ...]
    improved_to_normal: tuple[NormalizedObservation, ...]
    around_context: tuple[dict[str, Any], ...] = ()


@dataclass(frozen=True)
class VisitContentPlan:
    """Stage 2 content plan for visit_prep with normal changes collapsed."""

    period_start: str
    period_end: str
    critical_changes: tuple[NormalizedObservation, ...]
    outside_changes: tuple[NormalizedObservation, ...]
    normal_changes_count: int
    improved_changes: tuple[NormalizedObservation, ...]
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
    certainty: Certainty = Certainty.MODERATE
    covered_panels: frozenset[str] = field(default_factory=frozenset)
    medlineplus_correlated: bool = False
    source_kind: str = "report"

    @property
    def all_observations(self) -> tuple[NormalizedObservation, ...]:
        return self.high_bucket + self.low_bucket + self.abnormal_bucket


@dataclass(frozen=True)
class ReportMicroPlan:
    """Stage 3 microplan for report_summary."""

    report: str
    date: str
    total_count: int
    normal_count: int
    all_normal_flag: bool
    clusters: tuple[ObservationCluster, ...]
    overflow_clusters: tuple[ObservationCluster, ...] = ()
    improved_to_normal: tuple[NormalizedObservation, ...] = ()
    around_groups: tuple[tuple[str, tuple[dict[str, Any], ...]], ...] = ()


@dataclass(frozen=True)
class VisitMicroPlan:
    """Stage 3 microplan for visit_prep (strictly <= 4 question slots)."""

    period_start: str
    period_end: str
    question_clusters: tuple[ObservationCluster, ...]
    merged_overflow_clusters: tuple[ObservationCluster, ...] = ()
    extra_slots: tuple[tuple[str, Any], ...] = ()
    has_critical: bool = False
    has_actionable: bool = False
    has_unretested: bool = False
    all_actionable_causes: tuple[CauseId, ...] = ()
    critical_causes: tuple[CauseId, ...] = ()
