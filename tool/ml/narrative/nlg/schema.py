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


class BoundKind(str, Enum):
    EXACT = "exact"
    LT = "lt"
    LTE = "lte"
    GT = "gt"
    GTE = "gte"


class ObservationSourceKind(str, Enum):
    REPORT = "report"
    VISIT_CHANGE = "visit_change"
    VISIT_UNRETESTED = "visit_unretested"


class CbcLineage(str, Enum):
    NONE = "none"
    RBC = "rbc"
    WBC = "wbc"
    PLATELET = "platelet"


class TopicFrameKey(str, Enum):
    GENERIC = "generic"
    LIPIDS = "lipids"
    CHOLESTEROL = "cholesterol"
    TRIGLYCERIDES = "triglycerides"


class ReportSummaryKind(str, Enum):
    EMPTY = "empty"
    CRITICAL = "critical"
    OUTSIDE = "outside"
    NOTABLE_SHIFT = "notable_shift"
    NON_ACTIONABLE_WITH_IMPROVED = "non_actionable_with_improved"
    NON_ACTIONABLE_ONLY = "non_actionable_only"
    UNKNOWN_WITH_IMPROVED = "unknown_with_improved"
    UNKNOWN_ONLY = "unknown_only"
    NORMAL_WITH_UNKNOWN = "normal_with_unknown"
    IMPROVED = "improved"
    ALL_NORMAL = "all_normal"


class VisitSummaryKind(str, Enum):
    CRITICAL = "critical"
    SHIFTS_AND_UNRETESTED = "shifts_and_unretested"
    SHIFTS_ONLY = "shifts_only"
    UNRETESTED_ONLY = "unretested_only"
    HBA1C_ONLY = "hba1c_only"
    TRENDS_ONLY = "trends_only"
    HOMES_ONLY = "homes_only"
    QUIET = "quiet"


class CauseId(str, Enum):
    CARDIAC_MARKERS = "cardiac_markers"
    RENAL_FILTRATION = "renal_filtration"
    HEPATIC_FUNCTION = "hepatic_function"
    GLYCEMIC_CONTROL = "glycemic_control"
    LIPID_METABOLISM = "lipid_metabolism"
    HEMATOLOGIC_CELLS = "hematologic_cells"
    THYROID_REGULATION = "thyroid_regulation"
    ELECTROLYTE_FLUID = "electrolyte_fluid"
    URINARY_FINDINGS = "urinary_findings"
    COAGULATION = "coagulation"
    INFLAMMATION_MARKERS = "inflammation_markers"
    IRON_STUDIES = "iron_studies"
    VITAMINS_NUTRIENTS = "vitamins_nutrients"
    PANCREATIC_ENZYMES = "pancreatic_enzymes"
    URIC_ACID = "uric_acid"
    METABOLIC_MARKERS = "metabolic_markers"
    OTHER_CLINICAL = "other_clinical"


class SummaryAreaKey(str, Enum):
    CARDIAC_MARKERS = "cardiac_markers"
    RENAL_FILTRATION = "renal_filtration"
    HEPATIC_FUNCTION = "hepatic_function"
    GLYCEMIC_CONTROL = "glycemic_control"
    LIPID_METABOLISM = "lipid_metabolism"
    HEMATOLOGIC_CELLS = "hematologic_cells"
    THYROID_REGULATION = "thyroid_regulation"
    ELECTROLYTE_FLUID = "electrolyte_fluid"
    URINARY_FINDINGS = "urinary_findings"
    COAGULATION = "coagulation"
    INFLAMMATION_MARKERS = "inflammation_markers"
    IRON_STUDIES = "iron_studies"
    VITAMINS_NUTRIENTS = "vitamins_nutrients"
    PANCREATIC_ENZYMES = "pancreatic_enzymes"
    URIC_ACID = "uric_acid"
    METABOLIC_MARKERS = "metabolic_markers"
    OTHER_CLINICAL = "other_clinical"
    HEMOGLOBIN = "hemoglobin"
    WHITE_BLOOD_CELLS = "white_blood_cells"
    PLATELETS = "platelets"
    TRIGLYCERIDES = "triglycerides"
    LIPID_LEVELS = "lipid_levels"
    CHOLESTEROL = "cholesterol"
    HBA1C = "hba1c"
    BLOOD_GLUCOSE = "blood_glucose"
    CUSTOM_ANALYTES = "custom_analytes"


class NonActionableReason(str, Enum):
    NONE = "none"
    PROTECTIVE_HIGH_HDL = "protective_high_hdl"
    LOW_CREATININE = "low_creatinine"
    NON_ACTIONABLE_SIDE = "non_actionable_side"


class GrammaticalNumber(str, Enum):
    SINGULAR = "singular"
    PLURAL = "plural"


class LengthBudget(str, Enum):
    STANDARD = "standard"
    COMPACT = "compact"


class HomeMetricPolarity(str, Enum):
    ADVERSE = "adverse"
    BENIGN_IMPROVEMENT = "benign_improvement"
    NEUTRAL = "neutral"


class ClinicalPolarity(str, Enum):
    HIGH_ONLY = "high_only"
    LOW_ONLY = "low_only"
    TWO_SIDED = "two_sided"


class RangeKind(str, Enum):
    NONE = "none"
    PAIR = "pair"
    UPPER = "upper"
    LOWER = "lower"


@dataclass(frozen=True)
class ParsedRange:
    kind: RangeKind = RangeKind.NONE
    low: float | None = None
    high: float | None = None
    inclusive: bool = True
    unit: str = ""


class TrajectoryKind(str, Enum):
    NONE = "none"
    NEWLY_ABNORMAL = "newly_abnormal"
    WORSENING = "worsening"
    PARTIAL_IMPROVEMENT = "partial_improvement"
    PERSISTENT = "persistent"
    IMPROVED_TO_NORMAL = "improved_to_normal"


class HomeMetricKind(str, Enum):
    BLOOD_PRESSURE = "blood_pressure"
    DIASTOLIC_BP = "diastolic_bp"
    RESTING_HR = "resting_hr"
    WEIGHT = "weight"
    SLEEP = "sleep"
    STEPS = "steps"
    EXERCISE = "exercise"
    OTHER = "other"


class HomeChangeSummaryKind(str, Enum):
    NONE = "none"
    SINGLE_WEIGHT = "single_weight"
    SINGLE_VITAL = "single_vital"
    SINGLE_MEASUREMENT = "single_measurement"
    MULTI_VITALS = "multi_vitals"
    MULTI_MEASUREMENTS = "multi_measurements"


@dataclass(frozen=True)
class AroundContextItem:
    label: str
    value: str
    window: str = ""

    def to_dict(self) -> dict[str, Any]:
        return {"label": self.label, "value": self.value, "window": self.window}

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> AroundContextItem:
        return cls(
            label=str(data.get("label", "")),
            value=str(data.get("value", "")),
            window=str(data.get("window", "")),
        )


@dataclass(frozen=True)
class TrendPoint:
    value: str
    unit: str = ""
    date: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {"value": self.value}
        if self.unit:
            out["unit"] = self.unit
        if self.date:
            out["date"] = self.date
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> TrendPoint:
        return cls(
            value=str(data.get("value", "")) if data.get("value") is not None else "",
            unit=str(data.get("unit", "")),
            date=str(data.get("date", "")),
        )


@dataclass(frozen=True)
class InRangeTrend:
    test: str
    direction: str = ""
    unit: str = ""
    range_text: str = ""
    panel: str = "Other Results"
    canonical_code: str = ""
    points: tuple[TrendPoint, ...] = ()
    parsed_range: ParsedRange = ParsedRange()
    polarity: ClinicalPolarity = ClinicalPolarity.TWO_SIDED

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "test": self.test,
            "direction": self.direction,
            "panel": self.panel,
            "points": [p.to_dict() for p in self.points],
        }
        if self.canonical_code:
            out["canonicalCode"] = self.canonical_code
        if self.unit:
            out["unit"] = self.unit
        if self.range_text:
            out["range"] = self.range_text
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> InRangeTrend:
        return cls(
            test=str(data.get("test", "")),
            direction=str(data.get("direction", "")),
            unit=str(data.get("unit", "")),
            range_text=str(data.get("range", "")),
            panel=str(data.get("panel", "Other Results")),
            canonical_code=str(data.get("canonicalCode", "")),
            points=tuple(TrendPoint.from_dict(p) for p in data.get("points", ()) if isinstance(p, dict)),
        )


@dataclass(frozen=True)
class HomeMetricChange:
    metric: str
    previous_average: str = ""
    previous_period: str = ""
    current_average: str = ""
    current_period: str = ""
    unit: str = ""
    polarity: HomeMetricPolarity = HomeMetricPolarity.NEUTRAL
    is_clinically_salient: bool = False
    direction: ChangeDirection = ChangeDirection.SAME
    is_high_acuity_vital: bool = False
    metric_kind: HomeMetricKind = HomeMetricKind.OTHER

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "metric": self.metric,
            "previousAverage": self.previous_average,
            "previousPeriod": self.previous_period,
            "currentAverage": self.current_average,
            "currentPeriod": self.current_period,
        }
        if self.unit:
            out["unit"] = self.unit
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> HomeMetricChange:
        return cls(
            metric=str(data.get("metric", "")),
            previous_average=str(data.get("previousAverage", "")),
            previous_period=str(data.get("previousPeriod", "")),
            current_average=str(data.get("currentAverage", "")),
            current_period=str(data.get("currentPeriod", "")),
            unit=str(data.get("unit", "")),
        )


@dataclass(frozen=True)
class Hba1cDiscordance:
    hba1c_percent: str = ""
    date: str = ""
    estimated_average_glucose: str = ""
    home_average_glucose: str = ""
    glucose_unit: str = ""
    home_readings_window: str = ""
    exceeds_margin: bool = True
    home_window_days: int | None = None

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {
            "hba1cPercent": self.hba1c_percent,
            "date": self.date,
            "estimatedAverageGlucose": self.estimated_average_glucose,
            "homeAverageGlucose": self.home_average_glucose,
            "glucoseUnit": self.glucose_unit,
            "homeReadingsWindow": self.home_readings_window,
            "exceedsMargin": self.exceeds_margin,
        }
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> Hba1cDiscordance:
        win = str(data.get("homeReadingsWindow", ""))
        days: int | None = None
        if win:
            for tok in win.split():
                if tok.isdigit():
                    days = int(tok)
                    break
        return cls(
            hba1c_percent=str(data.get("hba1cPercent", "")).strip().rstrip("%"),
            date=str(data.get("date", "")),
            estimated_average_glucose=str(data.get("estimatedAverageGlucose", "")),
            home_average_glucose=str(data.get("homeAverageGlucose", "")),
            glucose_unit=str(data.get("glucoseUnit", "")),
            home_readings_window=win,
            exceeds_margin=data.get("exceedsMargin", True) is not False,
            home_window_days=days,
        )


@dataclass(frozen=True)
class BetweenVisitMetric:
    metric: str
    average: str = ""
    unit: str = ""
    days: int | None = None
    min_value: str = ""
    max_value: str = ""

    def to_dict(self) -> dict[str, Any]:
        out: dict[str, Any] = {"metric": self.metric, "average": self.average}
        if self.unit:
            out["unit"] = self.unit
        if self.days is not None:
            out["days"] = self.days
        if self.min_value:
            out["min"] = self.min_value
        if self.max_value:
            out["max"] = self.max_value
        return out

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> BetweenVisitMetric:
        days_raw = data.get("days")
        days: int | None = None
        if days_raw is not None and str(days_raw).strip():
            try:
                days = int(days_raw)
            except (ValueError, TypeError):
                days = None
        return cls(
            metric=str(data.get("metric", "")),
            average=str(data.get("average", "")),
            unit=str(data.get("unit", "")),
            days=days,
            min_value=str(data.get("min", "")),
            max_value=str(data.get("max", "")),
        )


@dataclass(frozen=True)
class TrackingGap:
    metric: str
    last_reading: str = ""

    def to_dict(self) -> dict[str, Any]:
        return {"metric": self.metric, "lastReading": self.last_reading}

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> TrackingGap:
        return cls(
            metric=str(data.get("metric", "")),
            last_reading=str(data.get("lastReading", "")),
        )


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
    source_kind: ObservationSourceKind | str = ObservationSourceKind.REPORT
    non_actionable_reason: NonActionableReason = NonActionableReason.NONE
    numeric_value: float | None = None
    value_bound_kind: BoundKind | str = BoundKind.EXACT
    canonical_value: float | None = None
    unit_compatible: bool = False
    previous_severity: Severity = Severity.UNKNOWN
    previous_date: str = ""
    raw_status: str = ""
    change_context: tuple[str, ...] = ()
    is_hba1c: bool = False
    is_blood_glucose: bool = False
    cbc_lineage: CbcLineage = CbcLineage.NONE
    parsed_range: ParsedRange = ParsedRange()
    polarity: ClinicalPolarity = ClinicalPolarity.TWO_SIDED
    trajectory: TrajectoryKind = TrajectoryKind.NONE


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
    around_context: tuple[AroundContextItem, ...] = ()
    notable_in_range_shifts: tuple[NormalizedObservation, ...] = ()


@dataclass(frozen=True)
class VisitContentPlan:
    """Stage 2 content plan for visit_prep with normal changes collapsed."""

    critical_changes: tuple[NormalizedObservation, ...]
    outside_changes: tuple[NormalizedObservation, ...]
    unretested: tuple[NormalizedObservation, ...]
    in_range_trends: tuple[InRangeTrend, ...] = ()
    home_metric_changes: tuple[HomeMetricChange, ...] = ()
    hba1c: Hba1cDiscordance | None = None
    between_visits: tuple[BetweenVisitMetric, ...] = ()
    gaps: tuple[TrackingGap, ...] = ()
    has_non_actionable_only_labs: bool = False


@dataclass(frozen=True)
class AroundContextGroup:
    """Stage 3 window-grouped around-draw context items."""

    window: str
    items: tuple[AroundContextItem, ...]


class VisitExtraSlotKind(str, Enum):
    HBA1C = "hba1c"
    TRENDS = "trends"
    HOMES = "homes"
    BETWEEN_VISITS = "between_visits"
    GAP = "gap"
    ROUTINE = "routine"


@dataclass(frozen=True)
class VisitExtraSlot:
    """Typed non-lab visit question slot for 1:1 Dart portability."""

    kind: VisitExtraSlotKind
    hba1c: Hba1cDiscordance | None = None
    trends: tuple[InRangeTrend, ...] = ()
    homes: tuple[HomeMetricChange, ...] = ()
    between_visits: tuple[BetweenVisitMetric, ...] = ()
    gap: TrackingGap | None = None


@dataclass(frozen=True)
class ObservationCluster:
    """Stage 3 grouped cluster keyed strictly by (severity, cause_id)."""

    severity: Severity
    cause_id: CauseId
    high_bucket: tuple[NormalizedObservation, ...] = ()
    low_bucket: tuple[NormalizedObservation, ...] = ()
    abnormal_bucket: tuple[NormalizedObservation, ...] = ()
    medlineplus_correlated: bool = False
    source_kind: ObservationSourceKind | str = ObservationSourceKind.REPORT
    budget: LengthBudget = LengthBudget.STANDARD
    include_reference_range: bool = True
    include_lay_gloss: bool = True
    include_values: bool = True
    topic_frame_key: TopicFrameKey = TopicFrameKey.GENERIC

    @property
    def all_observations(self) -> tuple[NormalizedObservation, ...]:
        return self.high_bucket + self.low_bucket + self.abnormal_bucket


@dataclass(frozen=True)
class OverflowPlan:
    """Typed overflow bucket keeping severity and shift vs. unretested isolated."""

    severity: Severity
    shift_observations: tuple[NormalizedObservation, ...] = ()
    unretested_observations: tuple[NormalizedObservation, ...] = ()

    @property
    def all_observations(self) -> tuple[NormalizedObservation, ...]:
        return self.shift_observations + self.unretested_observations


@dataclass(frozen=True)
class SummaryArea:
    """Typed summary area key resolved to localized label & number in Stage 4."""

    cause_id: CauseId
    key: SummaryAreaKey
    analyte_names: tuple[str, ...] = ()
    is_other_prefix: bool = False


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
    overflow_plans: tuple[OverflowPlan, ...] = ()
    non_actionable_note_items: tuple[NormalizedObservation, ...] = ()
    improved_to_normal: tuple[NormalizedObservation, ...] = ()
    notable_in_range_shifts: tuple[NormalizedObservation, ...] = ()
    around_groups: tuple[AroundContextGroup, ...] = ()
    has_extra_critical_areas: bool = False
    summary_kind: ReportSummaryKind = ReportSummaryKind.ALL_NORMAL
    seed: int = 0


@dataclass(frozen=True)
class VisitQuestionPlan:
    """Single ordered visit question item emitted by Stage 3."""

    cluster: ObservationCluster | None = None
    extra_slot: VisitExtraSlot | None = None
    overflow: OverflowPlan | None = None


@dataclass(frozen=True)
class VisitMicroPlan:
    """Stage 3 microplan for visit_prep (strictly <= 4 question slots)."""

    critical_areas: tuple[SummaryArea, ...]
    has_additional_critical_others: bool
    shift_areas: tuple[SummaryArea, ...]
    unretested_areas: tuple[SummaryArea, ...]
    has_extra_areas: bool
    question_clusters: tuple[ObservationCluster, ...]
    merged_overflow_plans: tuple[OverflowPlan, ...] = ()
    extra_slots: tuple[VisitExtraSlot, ...] = ()
    has_extra_critical_areas: bool = False
    has_hba1c_discordance: bool = False
    has_salient_home_change: bool = False
    has_non_actionable_only_labs: bool = False
    summary_kind: VisitSummaryKind = VisitSummaryKind.QUIET
    seed: int = 0
    home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE
    questions: tuple[VisitQuestionPlan, ...] = ()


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
