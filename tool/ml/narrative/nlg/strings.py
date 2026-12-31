"""ARB-friendly NarrativeStrings protocol & concise English implementation.

Adopts B1 (pre-nominal REG, microcopy compression, syntactic aggregation),
B2 (clean metric-first context), and B3 (Gricean compact range pruning).
Pure stdlib — 1:1 blueprint for Dart `ExplanationStrings` / `app_en.arb`.
"""

from __future__ import annotations

import re
from typing import Protocol, Sequence

from narrative.nlg.schema import (
    AroundContextGroup,
    AroundContextItem,
    BetweenVisitMetric,
    CauseId,
    ChangeDirection,
    Direction,
    GrammaticalNumber,
    Hba1cDiscordance,
    HomeChangeSummaryKind,
    HomeMetricChange,
    HomeMetricKind,
    HomeMetricPolarity,
    InRangeTrend,
    NonActionableReason,
    NormalizedObservation,
    ObservationCluster,
    OverflowPlan,
    ParsedRange,
    RangeKind,
    Severity,
    SummaryArea,
    SummaryAreaKey,
    TopicFrameKey,
    TrackingGap,
    TrajectoryKind,
)

_PLAIN_CAPITALIZED_WORD_RE = re.compile(r"^[A-Z][a-z]+$")
_INT_STR_RE = re.compile(r"^(<=|>=|[<>≤≥])?(\d{4,})$")

_S = GrammaticalNumber.SINGULAR
_P = GrammaticalNumber.PLURAL

# Pre-nominal REG referring expressions (moved here from cause_registry.py so Stage 1 stays locale-free).
METRIC_LAY_PHRASE_BY_CODE: dict[str, tuple[str, GrammaticalNumber]] = {
    "2160-0": ("kidney marker creatinine", _S),
    "38483-4": ("kidney marker creatinine", _S),
    "33914-3": ("kidney filtration (eGFR)", _S),
    "98979-8": ("kidney filtration (eGFR)", _S),
    "62238-1": ("kidney filtration (eGFR)", _S),
    "48643-1": ("kidney filtration (eGFR)", _S),
    "48642-3": ("kidney filtration (eGFR)", _S),
    "3094-0": ("kidney marker BUN", _S),
    "1742-6": ("liver enzyme ALT", _S),
    "1743-4": ("liver enzyme ALT", _S),
    "1744-2": ("liver enzyme ALT", _S),
    "1920-8": ("liver enzyme AST", _S),
    "30239-8": ("liver enzyme AST", _S),
    "6768-6": ("liver enzyme ALP", _S),
    "1975-2": ("liver marker bilirubin", _S),
    "1968-7": ("liver marker bilirubin", _S),
    "718-7": ("oxygen-carrying hemoglobin", _S),
    "20509-6": ("oxygen-carrying hemoglobin", _S),
    "6690-2": ("immune white blood cells", _P),
    "26464-8": ("immune white blood cells", _P),
    "777-3": ("clotting platelets", _P),
    "26515-7": ("clotting platelets", _P),
    "4548-4": ("average blood sugar (HbA1c)", _S),
    "17856-6": ("average blood sugar (HbA1c)", _S),
    "2345-7": ("fasting blood sugar", _S),
    "2339-0": ("blood sugar (glucose)", _S),
    "1558-6": ("fasting blood sugar", _S),
    "41653-7": ("blood sugar (glucose)", _S),
    "2093-3": ("total cholesterol", _S),
    "13457-7": ("LDL cholesterol", _S),
    "2089-1": ("LDL cholesterol", _S),
    "2085-9": ("protective HDL cholesterol", _S),
    "2571-8": ("blood fats (triglycerides)", _P),
    "3016-3": ("thyroid hormone TSH", _S),
    "3024-7": ("thyroid hormone Free T4", _S),
    "3051-0": ("thyroid hormone Free T3", _S),
    "2823-3": ("electrolyte potassium", _S),
    "6298-4": ("electrolyte potassium", _S),
    "2951-2": ("electrolyte sodium", _S),
    "2947-0": ("electrolyte sodium", _S),
}

METRIC_LAY_PHRASE_BY_NAME: dict[str, tuple[str, GrammaticalNumber]] = {
    "creatinine": ("kidney marker creatinine", _S),
    "egfr": ("kidney filtration (eGFR)", _S),
    "bun": ("kidney marker BUN", _S),
    "alt": ("liver enzyme ALT", _S),
    "ast": ("liver enzyme AST", _S),
    "alp": ("liver enzyme ALP", _S),
    "alkaline phosphatase": ("liver enzyme ALP", _S),
    "total bilirubin": ("liver marker bilirubin", _S),
    "direct bilirubin": ("liver marker bilirubin", _S),
    "hemoglobin": ("oxygen-carrying hemoglobin", _S),
    "white blood cell count": ("immune white blood cells", _P),
    "wbc": ("immune white blood cells", _P),
    "platelet count": ("clotting platelets", _P),
    "platelets": ("clotting platelets", _P),
    "hemoglobin a1c": ("average blood sugar (HbA1c)", _S),
    "hba1c": ("average blood sugar (HbA1c)", _S),
    "fasting glucose": ("fasting blood sugar", _S),
    "glucose": ("blood sugar (glucose)", _S),
    "total cholesterol": ("total cholesterol", _S),
    "ldl cholesterol": ("LDL cholesterol", _S),
    "hdl cholesterol": ("protective HDL cholesterol", _S),
    "triglycerides": ("blood fats (triglycerides)", _P),
    "tsh": ("thyroid hormone TSH", _S),
    "free t4": ("thyroid hormone Free T4", _S),
    "potassium": ("electrolyte potassium", _S),
    "sodium": ("electrolyte sodium", _S),
}


def resolve_lay_metric_phrase(
    canonical_code: str,
    test_name: str,
) -> tuple[str, GrammaticalNumber] | None:
    """Return a concise pre-nominal layperson (phrase, grammatical_number), or None."""
    if canonical_code and canonical_code in METRIC_LAY_PHRASE_BY_CODE:
        return METRIC_LAY_PHRASE_BY_CODE[canonical_code]
    return METRIC_LAY_PHRASE_BY_NAME.get(test_name.strip().lower())


# Short acronym glosses used inside multi-item / improved bullets for layperson clarity.
_SHORT_ACRONYM_GLOSS_BY_CODE: dict[str, str] = {
    "33914-3": "kidney filtration (eGFR)",
    "98979-8": "kidney filtration (eGFR)",
    "62238-1": "kidney filtration (eGFR)",
    "48643-1": "kidney filtration (eGFR)",
    "48642-3": "kidney filtration (eGFR)",
    "3016-3": "thyroid hormone TSH",
    "3024-7": "thyroid hormone Free T4",
    "3051-0": "thyroid hormone Free T3",
    "1742-6": "liver enzyme ALT",
    "1743-4": "liver enzyme ALT",
    "1744-2": "liver enzyme ALT",
    "1920-8": "liver enzyme AST",
    "30239-8": "liver enzyme AST",
    "6768-6": "liver enzyme ALP",
    "3094-0": "kidney marker BUN",
}

_PRESERVE_CASE_METRICS: dict[str, str] = {
    "free t4": "Free T4",
    "free t3": "Free T3",
}

_PLURAL_METRIC_NAMES = frozenset(
    {
        "triglycerides",
        "platelets",
        "urine ketones",
        "ketones",
        "white blood cells",
        "red blood cells",
        "neutrophils",
        "lymphocytes",
        "monocytes",
        "eosinophils",
        "basophils",
        "reticulocytes",
        "lipids",
        "electrolytes",
        "bilirubins",
        "daily steps",
        "steps",
        "exercise minutes",
    }
)

_URINE_PATIENT_PHRASES: dict[str, str] = {
    "urine blood": "blood in my urine",
    "urine glucose": "glucose in my urine",
    "urine protein": "protein in my urine",
    "urine ketones": "ketones in my urine",
    "urine nitrite": "nitrites in my urine",
    "urine nitrites": "nitrites in my urine",
    "urine bilirubin": "bilirubin in my urine",
    "urine leukocyte esterase": "leukocyte esterase in my urine",
}

_URINE_PLURAL_KEYS = frozenset({"urine ketones", "urine nitrite", "urine nitrites"})

_WINDOW_SHORT_TAG: dict[str, str] = {
    "7 days before": "prior 7 days",
    "average over the 7 days before": "prior 7 days",
    "total over the 7 days before": "prior 7 days",
    "30 days before": "prior 30 days",
    "average over the 30 days before": "prior 30 days",
    "nearest within 7 days": "within 7 days",
    "nearest reading within 7 days": "within 7 days",
    "nearest reading within 30 days": "within 30 days",
    "latest height and nearest weight": "nearest",
    "at draw date": "draw day",
    "since the latest period start": "draw day",
}

_S = GrammaticalNumber.SINGULAR
_P = GrammaticalNumber.PLURAL

_SUMMARY_AREA_LABELS: dict[SummaryAreaKey, tuple[str, GrammaticalNumber]] = {
    SummaryAreaKey.CARDIAC_MARKERS: ("heart markers", _P),
    SummaryAreaKey.RENAL_FILTRATION: ("kidney function", _S),
    SummaryAreaKey.ELECTROLYTE_FLUID: ("electrolyte levels", _P),
    SummaryAreaKey.HEMATOLOGIC_CELLS: ("blood cell levels", _P),
    SummaryAreaKey.GLYCEMIC_CONTROL: ("blood sugar", _S),
    SummaryAreaKey.HEPATIC_FUNCTION: ("liver tests", _P),
    SummaryAreaKey.LIPID_METABOLISM: ("cholesterol levels", _P),
    SummaryAreaKey.THYROID_REGULATION: ("thyroid tests", _P),
    SummaryAreaKey.URINARY_FINDINGS: ("urine test results", _P),
    SummaryAreaKey.COAGULATION: ("clotting tests", _P),
    SummaryAreaKey.INFLAMMATION_MARKERS: ("inflammation tests", _P),
    SummaryAreaKey.IRON_STUDIES: ("iron levels", _P),
    SummaryAreaKey.VITAMINS_NUTRIENTS: ("vitamin levels", _P),
    SummaryAreaKey.PANCREATIC_ENZYMES: ("pancreas enzymes", _P),
    SummaryAreaKey.URIC_ACID: ("uric acid", _S),
    SummaryAreaKey.METABOLIC_MARKERS: ("metabolic tests", _P),
    SummaryAreaKey.OTHER_CLINICAL: ("other lab results", _P),
    SummaryAreaKey.HEMOGLOBIN: ("hemoglobin", _S),
    SummaryAreaKey.WHITE_BLOOD_CELLS: ("white blood cells", _P),
    SummaryAreaKey.PLATELETS: ("platelets", _P),
    SummaryAreaKey.TRIGLYCERIDES: ("triglycerides", _P),
    SummaryAreaKey.LIPID_LEVELS: ("cholesterol and triglycerides", _P),
    SummaryAreaKey.CHOLESTEROL: ("cholesterol levels", _P),
    SummaryAreaKey.HBA1C: ("HbA1c", _S),
    SummaryAreaKey.BLOOD_GLUCOSE: ("blood glucose", _S),
}

_DOMAIN_LABELS: dict[CauseId, str] = {
    CauseId.CARDIAC_MARKERS: "Heart tests:",
    CauseId.RENAL_FILTRATION: "Kidney tests:",
    CauseId.ELECTROLYTE_FLUID: "Electrolytes:",
    CauseId.HEMATOLOGIC_CELLS: "Blood cell levels:",
    CauseId.GLYCEMIC_CONTROL: "Blood sugar:",
    CauseId.HEPATIC_FUNCTION: "Liver tests:",
    CauseId.LIPID_METABOLISM: "Cholesterol:",
    CauseId.THYROID_REGULATION: "Thyroid tests:",
    CauseId.URINARY_FINDINGS: "Urine tests:",
    CauseId.COAGULATION: "Clotting tests:",
    CauseId.INFLAMMATION_MARKERS: "Inflammation tests:",
    CauseId.IRON_STUDIES: "Iron tests:",
    CauseId.VITAMINS_NUTRIENTS: "Vitamin levels:",
    CauseId.PANCREATIC_ENZYMES: "Pancreas enzymes:",
    CauseId.URIC_ACID: "Uric acid:",
    CauseId.METABOLIC_MARKERS: "Metabolic tests:",
    CauseId.OTHER_CLINICAL: "Other lab results:",
}

_QUAL_QUANTITY_VALUES = frozenset({"trace", "small", "moderate", "large"})


def humanize_unit(unit: str) -> str:
    u = unit.strip()
    if not u:
        return ""
    u = u.replace("mm[Hg]", "mmHg")
    u = u.replace("10*3/uL", "K/µL").replace("10^3/uL", "K/µL")
    u = u.replace("10*6/uL", "M/µL").replace("10^6/uL", "M/µL")
    u = u.replace("10*9/L", "×10⁹/L").replace("10^9/L", "×10⁹/L")
    u = u.replace("uIU/mL", "µIU/mL")
    u = u.replace("umol/L", "µmol/L")
    u = u.replace("mL/min/1.73m2", "mL/min/1.73m²")
    if u == "/min":
        return "bpm"
    return u


def format_numeric_token(value: str) -> str:
    v = value.strip()
    m = _INT_STR_RE.match(v)
    if m:
        prefix = m.group(1) or ""
        return f"{prefix}{int(m.group(2)):,}"
    return v


def format_value_unit(value: str, unit: str) -> str:
    v = format_numeric_token(value)
    u = humanize_unit(unit)
    if not u:
        return v
    if u == "%":
        return f"{v}%"
    return f"{v} {u}"


def format_value_span(prev_value: str, prev_unit: str, curr_value: str, curr_unit: str) -> str:
    """Shared span formatter used by lab shifts, in-range trends, and notable shifts."""
    hu_curr = humanize_unit(curr_unit)
    hu_prev = humanize_unit(prev_unit) if prev_unit else hu_curr
    if hu_prev and hu_curr and hu_prev != hu_curr:
        return f"{format_value_unit(prev_value, prev_unit)} to {format_value_unit(curr_value, curr_unit)}"
    if hu_curr == "%":
        return f"{format_numeric_token(prev_value)}% to {format_value_unit(curr_value, curr_unit)}"
    return f"{format_numeric_token(prev_value)} to {format_value_unit(curr_value, curr_unit)}"


def _format_range_num(val: float) -> str:
    if val == int(val):
        return format_numeric_token(str(int(val)))
    return f"{val:g}"


def format_parsed_range_lay(parsed: ParsedRange, fallback_text: str = "", unit: str = "") -> str:
    """Format a Stage 1 ParsedRange without re-parsing range strings in Stage 4."""
    parsed_u = humanize_unit(parsed.unit)
    obs_u = humanize_unit(unit)
    if parsed_u == "%" or obs_u == "%":
        unit_suffix = "%"
    elif parsed_u and parsed_u != obs_u:
        unit_suffix = f" {parsed_u}"
    else:
        unit_suffix = ""
    if parsed.kind == RangeKind.UPPER and parsed.high is not None:
        num = _format_range_num(parsed.high)
        if parsed.inclusive:
            return f"normal {num}{unit_suffix} or below"
        return f"normal under {num}{unit_suffix}"
    if parsed.kind == RangeKind.LOWER and parsed.low is not None:
        num = _format_range_num(parsed.low)
        if parsed.inclusive:
            return f"normal {num}{unit_suffix} or above"
        return f"normal over {num}{unit_suffix}"
    if parsed.kind == RangeKind.PAIR and parsed.low is not None and parsed.high is not None:
        return f"normal {_format_range_num(parsed.low)}–{_format_range_num(parsed.high)}{unit_suffix}"
    r = fallback_text.strip()
    return f"normal {r}" if r else ""


def metric_number(name: str) -> GrammaticalNumber:
    return GrammaticalNumber.PLURAL if name.strip().lower() in _PLURAL_METRIC_NAMES else GrammaticalNumber.SINGULAR


def in_sentence_metric_name(name: str) -> str:
    stripped = name.strip()
    preserved = _PRESERVE_CASE_METRICS.get(stripped.lower())
    if preserved is not None:
        return preserved
    return " ".join(
        w.lower() if _PLAIN_CAPITALIZED_WORD_RE.match(w) else w
        for w in stripped.split()
    )


def sentence_start_metric_name(name: str) -> str:
    mid = in_sentence_metric_name(name)
    if not mid:
        return mid
    first = mid.split()[0]
    if any(ch.isupper() for ch in first[1:]):
        return mid
    return mid[0].upper() + mid[1:]


def urine_patient_phrase(name: str, *, with_my: bool = True) -> str:
    key = name.strip().lower()
    if key in _URINE_PATIENT_PHRASES:
        phrase = _URINE_PATIENT_PHRASES[key]
        return phrase if with_my else phrase.replace(" in my urine", " in urine")
    base = in_sentence_metric_name(name)
    return f"my {base}" if with_my else base


def urine_phrase_number(name: str) -> GrammaticalNumber:
    return GrammaticalNumber.PLURAL if name.strip().lower() in _URINE_PLURAL_KEYS else GrammaticalNumber.SINGULAR


def strip_urine_prefix(name: str) -> str:
    if name.strip().lower() == "urine nitrite":
        return "nitrites"
    n = in_sentence_metric_name(name)
    return n[6:].strip() if n.lower().startswith("urine ") else n


def capitalize_first(text: str) -> str:
    s = text.strip()
    if not s:
        return s
    first = s.split()[0]
    if any(ch.isupper() for ch in first[1:]):
        return s
    return s[0].upper() + s[1:]


class NarrativeStrings(Protocol):
    def list_items(self, items: Sequence[str], *, conjunction: str = "and") -> str: ...
    def be_present(self, number: GrammaticalNumber) -> str: ...
    def be_past(self, number: GrammaticalNumber) -> str: ...
    def pronoun_obj(self, number: GrammaticalNumber) -> str: ...
    def summary_area_label(self, area: SummaryArea) -> str: ...
    def summary_area_number(self, area: SummaryArea) -> GrammaticalNumber: ...
    def topic_frame(
        self,
        cause_id: CauseId,
        obs_list: Sequence[NormalizedObservation],
        frame_key: TopicFrameKey = TopicFrameKey.GENERIC,
    ) -> str: ...

    # Report summary methods
    def report_empty_summary(self) -> str: ...
    def report_unknown_only_summary(self) -> str: ...
    def report_normal_with_unknown_summary(self, normal_count: int, unknown_count: int) -> str: ...
    def report_non_actionable_only_summary(
        self,
        count: int,
        normal_count: int = 0,
        unknown_count: int = 0,
    ) -> str: ...
    def report_non_actionable_with_improved_summary(self, non_actionable_count: int, improved_count: int) -> str: ...
    def report_unknown_with_improved_summary(
        self,
        normal_count: int,
        unknown_count: int,
        improved_count: int,
    ) -> str: ...
    def report_critical_summary(
        self,
        areas: Sequence[SummaryArea],
        direction: Direction | None,
        extra_outside_count: int,
        *,
        has_extra_critical: bool = False,
    ) -> str: ...
    def report_outside_summary(
        self,
        areas: Sequence[SummaryArea],
        *,
        qualitative_only: bool,
        has_extra_areas: bool,
    ) -> str: ...
    def report_improved_summary(self, improved_count: int, total_count: int) -> str: ...
    def report_notable_shift_summary(
        self,
        total_count: int,
        shifts: Sequence[NormalizedObservation],
    ) -> str: ...
    def report_all_normal_summary(self, total_count: int, *, has_prior: bool) -> str: ...
    def report_no_flags_bullet(self) -> str: ...
    def report_non_actionable_bullet(self, obs: NormalizedObservation) -> str: ...
    def report_single_observation(
        self,
        obs: NormalizedObservation,
        lay_phrase: tuple[str, GrammaticalNumber] | None,
        *,
        compact: bool,
        include_ref: bool | None = None,
        include_lay_gloss: bool | None = None,
    ) -> str: ...
    def report_cluster_bullet(
        self,
        cluster: ObservationCluster,
        *,
        max_words: int = 34,
    ) -> str: ...
    def report_overflow_bullet(
        self,
        overflow: OverflowPlan,
        *,
        max_words: int = 34,
    ) -> str: ...
    def report_improved_bullet(
        self,
        improved: Sequence[NormalizedObservation],
        lay_phrase_for_solo: tuple[str, GrammaticalNumber] | None,
    ) -> str: ...
    def report_notable_shift_bullet(
        self,
        shifts: Sequence[NormalizedObservation],
        lay_phrase_for_solo: tuple[str, GrammaticalNumber] | None,
    ) -> str: ...
    def report_around_groups(
        self,
        groups: Sequence[AroundContextGroup],
        *,
        max_words: int = 34,
    ) -> str: ...

    # Visit prep methods
    def visit_critical_summary(
        self,
        crit_areas: Sequence[SummaryArea],
        has_others: bool,
        *,
        has_extra_critical: bool = False,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str: ...
    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str: ...
    def visit_shifts_only_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        has_extra: bool,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str: ...
    def visit_unretested_only_summary(
        self,
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str: ...
    def visit_hba1c_only_summary(self) -> str: ...
    def visit_trends_only_summary(
        self,
        trends: Sequence[InRangeTrend],
        *,
        has_non_actionable_only_labs: bool = False,
    ) -> str: ...
    def visit_homes_only_summary(
        self,
        homes: Sequence[HomeMetricChange],
        *,
        has_non_actionable_only_labs: bool = False,
    ) -> str: ...
    def visit_quiet_summary(self) -> str: ...
    def visit_single_shift_question(
        self,
        obs: NormalizedObservation,
        frame_index: int,
        *,
        compact: bool,
    ) -> str: ...
    def visit_multi_shift_question(
        self,
        cluster: ObservationCluster,
        frame_index: int,
        *,
        compact: bool,
        max_words: int = 26,
    ) -> str: ...
    def visit_single_unretested_question(
        self,
        obs: NormalizedObservation,
        frame_index: int,
        *,
        compact: bool,
    ) -> str: ...
    def visit_multi_unretested_question(
        self,
        obs_list: Sequence[NormalizedObservation],
        frame_index: int,
        *,
        compact: bool,
    ) -> str: ...
    def visit_overflow_question(
        self,
        overflow: OverflowPlan,
        *,
        max_words: int = 26,
    ) -> str: ...
    def visit_hba1c_question(
        self,
        hba1c: Hba1cDiscordance,
        *,
        compact: bool = False,
    ) -> str: ...
    def visit_trends_question(
        self,
        trends: Sequence[InRangeTrend],
        *,
        frame_index: int = 0,
        compact: bool = False,
    ) -> str: ...
    def visit_homes_question(
        self,
        homes: Sequence[HomeMetricChange],
        *,
        has_actionable: bool,
        frame_index: int = 0,
        compact: bool = False,
    ) -> str: ...
    def visit_between_visits_question(
        self,
        items: Sequence[BetweenVisitMetric],
        *,
        compact: bool = False,
    ) -> str: ...
    def visit_gap_question(
        self,
        gap: TrackingGap,
        *,
        compact: bool = False,
    ) -> str: ...
    def visit_routine_question(self) -> str: ...


class EnglishNarrativeStrings:
    """Concise, ARB-friendly English realization strings."""

    def list_items(self, items: Sequence[str], *, conjunction: str = "and") -> str:
        if not items:
            return ""
        if len(items) == 1:
            return items[0]
        if len(items) == 2:
            return f"{items[0]} {conjunction} {items[1]}"
        return ", ".join(items[:-1]) + f", {conjunction} {items[-1]}"

    def summary_area_label(self, area: SummaryArea) -> str:
        if area.key == SummaryAreaKey.CUSTOM_ANALYTES and area.analyte_names:
            base = self.list_items([in_sentence_metric_name(n) for n in area.analyte_names])
        else:
            base = _SUMMARY_AREA_LABELS[area.key][0]
        return f"other {base}" if area.is_other_prefix else base

    def summary_area_number(self, area: SummaryArea) -> GrammaticalNumber:
        if area.key == SummaryAreaKey.CUSTOM_ANALYTES:
            if len(area.analyte_names) == 1:
                return metric_number(area.analyte_names[0])
            return GrammaticalNumber.PLURAL
        return _SUMMARY_AREA_LABELS[area.key][1]

    def _area_labels(self, areas: Sequence[SummaryArea]) -> list[str]:
        if len(areas) > 1:
            return [
                "other blood lipids" if a.is_other_prefix else "blood lipids"
                if a.key == SummaryAreaKey.LIPID_LEVELS
                else self.summary_area_label(a)
                for a in areas
            ]
        return [self.summary_area_label(a) for a in areas]

    def be_present(self, number: GrammaticalNumber) -> str:
        return "are" if number == GrammaticalNumber.PLURAL else "is"

    def be_past(self, number: GrammaticalNumber) -> str:
        return "were" if number == GrammaticalNumber.PLURAL else "was"

    def pronoun_obj(self, number: GrammaticalNumber) -> str:
        return "them" if number == GrammaticalNumber.PLURAL else "it"

    def topic_frame(self, cause_id: CauseId, obs_list: Sequence[NormalizedObservation], frame_key: TopicFrameKey = TopicFrameKey.GENERIC) -> str:
        if cause_id == CauseId.LIPID_METABOLISM:
            if frame_key == TopicFrameKey.LIPIDS:
                return "Cholesterol and triglycerides:"
            if frame_key == TopicFrameKey.TRIGLYCERIDES:
                return "Triglycerides:"
            if frame_key == TopicFrameKey.CHOLESTEROL:
                return "Cholesterol:"
        return _DOMAIN_LABELS[cause_id]

    # --- Report Summary ---

    def report_empty_summary(self) -> str:
        return "No lab results were recorded in this report."

    def report_unknown_only_summary(self) -> str:
        return "Reference ranges were missing, so range status could not be checked."

    def report_normal_with_unknown_summary(self, normal_count: int, unknown_count: int) -> str:
        n_word = "result is" if normal_count == 1 else "results are"
        u_word = "lacked a range" if unknown_count == 1 else "lacked ranges"
        return f"{normal_count} {n_word} within range, while {unknown_count} {u_word}."

    def report_non_actionable_only_summary(
        self,
        count: int,
        normal_count: int = 0,
        unknown_count: int = 0,
    ) -> str:
        note = "a non-urgent note is" if count == 1 else "non-urgent notes are"
        if unknown_count > 0:
            if normal_count > 0:
                n_word = "result is" if normal_count == 1 else "results are"
                u_word = "lacked a range" if unknown_count == 1 else "lacked ranges"
                return f"{normal_count} {n_word} within range, {unknown_count} {u_word}, and {note} listed below."
            u_word = "result lacked a range" if unknown_count == 1 else "results lacked ranges"
            return f"{unknown_count} {u_word}; {note} listed below."
        if normal_count == 1:
            return f"The other result is within range; {note} listed below."
        if normal_count > 1:
            return f"All other {normal_count} results are within range; {note} listed below."
        return f"No results needed action; {note} listed below."

    def report_non_actionable_with_improved_summary(self, non_actionable_count: int, improved_count: int) -> str:
        note = "a non-urgent note is" if non_actionable_count == 1 else "non-urgent notes are"
        imp = (
            "A previously out-of-range result returned to normal."
            if improved_count == 1
            else "Previously out-of-range results returned to normal."
        )
        return f"No results needed action; {note} listed below. {imp}"

    def report_unknown_with_improved_summary(
        self,
        normal_count: int,
        unknown_count: int,
        improved_count: int,
    ) -> str:
        imp = (
            "A previously out-of-range result returned to normal."
            if improved_count == 1
            else "Previously out-of-range results returned to normal."
        )
        if normal_count == 0:
            return f"Reference ranges were missing, so range status could not be checked. {imp}"
        n_word = "result is" if normal_count == 1 else "results are"
        u_word = "lacked a range" if unknown_count == 1 else "lacked ranges"
        return f"{normal_count} {n_word} within range, while {unknown_count} {u_word}. {imp}"

    def report_critical_summary(
        self,
        areas: Sequence[SummaryArea],
        direction: Direction | None,
        extra_outside_count: int,
        *,
        has_extra_critical: bool = False,
    ) -> str:
        labels = self._area_labels(areas)
        if has_extra_critical:
            area_text = ", ".join(labels) + ", and other areas"
            verb = self.be_present(GrammaticalNumber.PLURAL)
        else:
            area_text = self.list_items(labels)
            verb = self.be_present(
                GrammaticalNumber.PLURAL if len(areas) > 1 else self.summary_area_number(areas[0])
            )
        if direction == Direction.LOW:
            crit_phrase = "critically low"
        elif direction == Direction.HIGH:
            crit_phrase = "critically high"
        else:
            crit_phrase = "critically outside range"
        tail = ""
        if extra_outside_count == 1:
            tail = ", with another area outside range below"
        elif extra_outside_count > 1:
            tail = ", with other areas outside range below"
        return f"Urgent consultation needed — {area_text} {verb} {crit_phrase}{tail}."

    def report_outside_summary(
        self,
        areas: Sequence[SummaryArea],
        *,
        qualitative_only: bool,
        has_extra_areas: bool,
    ) -> str:
        labels = self._area_labels(areas)
        if has_extra_areas:
            area_text = ", ".join(labels) + ", and other areas"
            verb_num = GrammaticalNumber.PLURAL
        else:
            area_text = self.list_items(labels)
            verb_num = GrammaticalNumber.PLURAL if len(areas) > 1 else self.summary_area_number(areas[0])
        if qualitative_only:
            return f"{capitalize_first(area_text)} {self.be_past(verb_num)} abnormal — review with your doctor."
        return f"{capitalize_first(area_text)} {self.be_present(verb_num)} outside range — review with your doctor."

    def report_improved_summary(self, improved_count: int, total_count: int) -> str:
        if total_count == 1:
            return "A result that was previously outside range is back to normal."
        if improved_count == 1:
            return f"A result that was previously outside range is back to normal; all {total_count} results are in range."
        return f"Previously out-of-range results are back to normal; all {total_count} results are in range."

    def report_notable_shift_summary(
        self,
        total_count: int,
        shifts: Sequence[NormalizedObservation],
    ) -> str:
        prefix = "Your result remained within range" if total_count == 1 else f"All {total_count} results remained within range"
        if len(shifts) == 1:
            o = shifts[0]
            edge = "lower" if o.change_direction == ChangeDirection.DOWN else "upper"
            return f"{prefix}, though {in_sentence_metric_name(o.name)} shifted close to the {edge} limit."
        names = [in_sentence_metric_name(o.name) for o in shifts[:2]]
        if len(shifts) > 2:
            return f"{prefix}, though {', '.join(names)}, and other results shifted close to a range limit."
        return f"{prefix}, though {self.list_items(names)} shifted close to a range limit."

    def report_all_normal_summary(self, total_count: int, *, has_prior: bool) -> str:
        if total_count == 1:
            return "Your result remained within range." if has_prior else "Your result is within range."
        verb = "remained" if has_prior else "are"
        return f"All {total_count} results {verb} within range."

    def report_no_flags_bullet(self) -> str:
        return "No results were outside range."

    def report_non_actionable_bullet(self, obs: NormalizedObservation) -> str:
        name = sentence_start_metric_name(obs.name)
        val = format_value_unit(obs.value, obs.unit)
        rng_txt = format_parsed_range_lay(obs.parsed_range, obs.range_text, unit=obs.unit)
        rng = f" ({rng_txt})" if rng_txt else ""
        verb = self.be_present(metric_number(obs.name))
        if obs.non_actionable_reason == NonActionableReason.PROTECTIVE_HIGH_HDL:
            return f"Protective {in_sentence_metric_name(obs.name)} {verb} above range at {val}{rng}, generally favorable."
        if obs.non_actionable_reason == NonActionableReason.LOW_CREATININE:
            return f"{name} {verb} below range at {val}{rng}, often seen with lower muscle mass — typically non-urgent."
        side = "below" if obs.direction == Direction.LOW else "above"
        return f"{name} {verb} slightly {side} range at {val}{rng} — typically non-urgent."

    def _prev_pair_text(self, obs: NormalizedObservation) -> str:
        assert obs.previous_value is not None
        return f"from {format_value_span(obs.previous_value, obs.previous_unit or obs.unit, obs.value, obs.unit)}"

    def _qualitative_urine_report(self, obs: NormalizedObservation) -> str:
        key = obs.name.strip().lower()
        val_l = obs.value.lower()
        prev_part = f" (previously {obs.previous_value.lower()})" if obs.previous_value is not None else ""
        if key == "urine blood" and val_l == "small":
            return f"A small amount of blood was detected in urine{prev_part}."
        if key in _URINE_PATIENT_PHRASES:
            analyte = strip_urine_prefix(obs.name)
            verb = "were" if key in _URINE_PLURAL_KEYS else "was"
            if val_l in _QUAL_QUANTITY_VALUES:
                return f"{capitalize_first(val_l)} {analyte} {verb} detected in urine{prev_part}."
            return f"{capitalize_first(analyte)} tested {val_l} in urine{prev_part}."
        name = sentence_start_metric_name(obs.name)
        if obs.trajectory == TrajectoryKind.PERSISTENT or (
            obs.previous_value is not None and obs.previous_value.strip().lower() == val_l
        ):
            return f"{name} remained {val_l}."
        if obs.previous_value is not None:
            return f"{name} changed from {obs.previous_value.lower()} to {val_l}."
        return f"{name} tested {val_l}."

    def report_single_observation(
        self,
        obs: NormalizedObservation,
        lay_phrase: tuple[str, GrammaticalNumber] | None,
        *,
        compact: bool,
        include_ref: bool | None = None,
        include_lay_gloss: bool | None = None,
    ) -> str:
        if obs.is_qualitative:
            if obs.severity == Severity.CRITICAL:
                name = sentence_start_metric_name(obs.name)
                num = metric_number(obs.name)
                prev_p = f" (previously {obs.previous_value.lower()})" if obs.previous_value is not None else ""
                return f"{name} tested {obs.value.lower()} and {self.be_past(num)} flagged critical{prev_p}."
            return self._qualitative_urine_report(obs)

        use_gloss = (not compact) if include_lay_gloss is None else include_lay_gloss
        use_ref = (not compact) if include_ref is None else include_ref

        if lay_phrase and use_gloss:
            raw_subj, num = lay_phrase
            subject = capitalize_first(raw_subj)
        else:
            subject = sentence_start_metric_name(obs.name)
            num = metric_number(obs.name)

        val = format_value_unit(obs.value, obs.unit)
        rng_txt = format_parsed_range_lay(obs.parsed_range, obs.range_text, unit=obs.unit) if use_ref else ""
        rng = f" ({rng_txt})" if rng_txt else ""

        traj = obs.trajectory
        if obs.severity == Severity.CRITICAL:
            if obs.direction not in {Direction.HIGH, Direction.LOW}:
                return f"{subject} {self.be_present(num)} critically outside range at {val}{rng}."
            dir_word = "high" if obs.direction == Direction.HIGH else "low"
            if obs.previous_value is not None and traj == TrajectoryKind.WORSENING:
                verb = "rose" if obs.change_direction == ChangeDirection.UP else "dropped"
                return f"{subject} {verb} critically {dir_word} {self._prev_pair_text(obs)}{rng}."
            if obs.previous_value is not None and traj == TrajectoryKind.PARTIAL_IMPROVEMENT:
                return f"{subject} improved {self._prev_pair_text(obs)}, though still critically {dir_word}{rng}."
            return f"{subject} {self.be_present(num)} critically {dir_word} at {val}{rng}."

        if traj == TrajectoryKind.PERSISTENT and obs.direction in {Direction.HIGH, Direction.LOW}:
            side = "above" if obs.direction == Direction.HIGH else "below"
            return f"{subject} stayed {side} range at {val}{rng}."

        if traj == TrajectoryKind.WORSENING and obs.previous_value is not None and obs.direction in {Direction.HIGH, Direction.LOW}:
            verb = "rose" if obs.direction == Direction.HIGH else "fell"
            side = "above" if obs.direction == Direction.HIGH else "below"
            qualifier = "further " if obs.previous_was_out_of_range else ""
            return f"{subject} {verb} {qualifier}{side} range {self._prev_pair_text(obs)}{rng}."

        if traj == TrajectoryKind.PARTIAL_IMPROVEMENT and obs.previous_value is not None and obs.direction in {Direction.HIGH, Direction.LOW}:
            side = "above" if obs.direction == Direction.HIGH else "below"
            return f"{subject} improved {self._prev_pair_text(obs)}, still {side} range{rng}."

        if obs.direction == Direction.HIGH:
            return f"{subject} {self.be_present(num)} above range at {val}{rng}."
        if obs.direction == Direction.LOW:
            return f"{subject} {self.be_present(num)} below range at {val}{rng}."
        return f"{subject} {self.be_present(num)} outside range at {val}{rng}."

    def _strip_inner_parens(self, name: str) -> str:
        if name.endswith(")") and " (" in name:
            return name.replace(" (", " ")[:-1]
        return name

    def _report_metric_token(
        self,
        obs: NormalizedObservation,
        *,
        is_urine_frame: bool,
        include_ref: bool,
        include_prev: bool,
        include_short_gloss: bool = True,
        cluster_cause: CauseId | None = None,
    ) -> str:
        if is_urine_frame:
            name = strip_urine_prefix(obs.name)
        elif cluster_cause in {CauseId.HEPATIC_FUNCTION, CauseId.THYROID_REGULATION, CauseId.RENAL_FILTRATION}:
            name = in_sentence_metric_name(obs.name)
        elif include_short_gloss and obs.canonical_code in _SHORT_ACRONYM_GLOSS_BY_CODE:
            name = _SHORT_ACRONYM_GLOSS_BY_CODE[obs.canonical_code]
        else:
            name = in_sentence_metric_name(obs.name)
        name = self._strip_inner_parens(name)
        if obs.is_qualitative:
            if include_prev and obs.previous_value is not None:
                return f"{name} ({obs.value.lower()}, previously {obs.previous_value.lower()})"
            return f"{name} ({obs.value.lower()})"
        parts = [format_value_unit(obs.value, obs.unit)]
        if include_ref:
            rng_txt = format_parsed_range_lay(obs.parsed_range, obs.range_text, unit=obs.unit)
            if rng_txt:
                parts.append(rng_txt)
        if include_prev and obs.previous_value is not None and obs.previous_value != obs.value:
            prev_u = humanize_unit(obs.previous_unit) if obs.previous_unit else humanize_unit(obs.unit)
            curr_u = humanize_unit(obs.unit)
            prev_txt = (
                format_value_unit(obs.previous_value, obs.previous_unit)
                if prev_u and curr_u and prev_u != curr_u
                else (f"{format_numeric_token(obs.previous_value)}%" if curr_u == "%" else format_numeric_token(obs.previous_value))
            )
            parts.append(f"previously {prev_txt}")
        return f"{name} ({', '.join(parts)})"

    def _urine_detected_phrase(self, obs: NormalizedObservation, *, include_prev: bool) -> str:
        analyte = strip_urine_prefix(obs.name)
        val_l = obs.value.lower()
        if obs.name.strip().lower() == "urine blood" and val_l == "small":
            base = "a small amount of blood"
        else:
            base = f"{val_l} {analyte}"
        if include_prev and obs.previous_value is not None:
            return f"{base} (previously {obs.previous_value.lower()})"
        return base

    def _report_bucket_clause(
        self,
        obs_list: Sequence[NormalizedObservation],
        *,
        severity: Severity,
        direction_word: str,
        is_urine_frame: bool,
        include_ref: bool,
        include_prev: bool,
        cluster_cause: CauseId | None = None,
    ) -> str:
        if direction_word == "abnormal":
            if is_urine_frame and all(o.is_qualitative for o in obs_list):
                prevs = {o.previous_value.lower() for o in obs_list if o.previous_value is not None}
                all_have_prev = all(o.previous_value is not None for o in obs_list)
                shared_prev_tail = ""
                per_item_prev = include_prev
                if include_prev and all_have_prev and len(prevs) == 1:
                    shared = next(iter(prevs))
                    quant = "both" if len(obs_list) == 2 else "all"
                    shared_prev_tail = f" ({quant} previously {shared})"
                    per_item_prev = False
                qty_items = [o for o in obs_list if o.value.lower() in _QUAL_QUANTITY_VALUES]
                pos_items = [o for o in obs_list if o.value.lower() not in _QUAL_QUANTITY_VALUES]
                clauses: list[str] = []
                if qty_items:
                    qty_phrases = [self._urine_detected_phrase(o, include_prev=per_item_prev) for o in qty_items]
                    clauses.append(f"detected {self.list_items(qty_phrases)}")
                if pos_items:
                    all_positive = all(o.value.lower() == "positive" for o in pos_items)
                    if all_positive and len(pos_items) > 1 and not per_item_prev:
                        analytes = [strip_urine_prefix(o.name) for o in pos_items]
                        clauses.append(f"tested positive for {self.list_items(analytes)}")
                    else:
                        pos_phrases = []
                        for o in pos_items:
                            analyte = strip_urine_prefix(o.name)
                            val_l = o.value.lower()
                            prev_s = f" (previously {o.previous_value.lower()})" if (per_item_prev and o.previous_value) else ""
                            if val_l == "positive":
                                pos_phrases.append(f"positive for {analyte}{prev_s}")
                            else:
                                pos_phrases.append(f"{val_l} for {analyte}{prev_s}")
                        clauses.append(f"tested {self.list_items(pos_phrases)}")
                return f"{' and '.join(clauses)}{shared_prev_tail}"
            tokens = [
                self._report_metric_token(
                    o,
                    is_urine_frame=is_urine_frame,
                    include_ref=include_ref,
                    include_prev=include_prev,
                    cluster_cause=cluster_cause,
                )
                for o in obs_list
            ]
            num = GrammaticalNumber.PLURAL if len(obs_list) > 1 else metric_number(obs_list[0].name)
            subj = self.list_items(tokens)
            return f"{subj} {self.be_past(num)} abnormal"

        tokens = [
            self._report_metric_token(
                o,
                is_urine_frame=is_urine_frame,
                include_ref=include_ref,
                include_prev=include_prev,
                cluster_cause=cluster_cause,
            )
            for o in obs_list
        ]
        num = GrammaticalNumber.PLURAL if len(obs_list) > 1 else metric_number(obs_list[0].name)
        subj = self.list_items(tokens)
        if severity == Severity.CRITICAL:
            return f"{subj} {self.be_present(num)} critically {direction_word}"
        return f"{subj} {self.be_present(num)} {direction_word}"

    def report_cluster_bullet(
        self,
        cluster: ObservationCluster,
        *,
        max_words: int = 34,
    ) -> str:
        obs_all = cluster.all_observations
        is_urine = cluster.cause_id == CauseId.URINARY_FINDINGS
        lead = self.topic_frame(cluster.cause_id, obs_all, cluster.topic_frame_key)

        buckets: list[tuple[str, tuple[NormalizedObservation, ...]]] = []
        if cluster.high_bucket:
            buckets.append(("high", cluster.high_bucket))
        if cluster.low_bucket:
            buckets.append(("low", cluster.low_bucket))
        if cluster.abnormal_bucket:
            buckets.append(("abnormal", cluster.abnormal_bucket))

        def _render(inc_ref: bool, inc_prev: bool) -> str:
            clauses = [
                self._report_bucket_clause(
                    b_obs,
                    severity=cluster.severity,
                    direction_word=dw,
                    is_urine_frame=is_urine,
                    include_ref=inc_ref,
                    include_prev=inc_prev,
                    cluster_cause=cluster.cause_id,
                )
                for dw, b_obs in buckets
            ]
            if len(clauses) == 1:
                body = clauses[0]
            elif len(clauses) == 2:
                conn = " and " if ("abnormal" in {buckets[0][0], buckets[1][0]}) else " while "
                body = f"{clauses[0]}{conn}{clauses[1]}"
            else:
                body = f"{clauses[0]}, {clauses[1]}, and {clauses[2]}"
            if len(clauses) == 1 and is_urine and (clauses[0].startswith("detected ") or clauses[0].startswith("tested ")):
                if clauses[0].startswith("tested "):
                    return f"Urine tests were {clauses[0][len('tested '):]}."
                return f"Urine tests {clauses[0]}."
            return f"{lead} {body}."

        attempts = (
            [(True, True), (False, True), (True, False), (False, False)]
            if cluster.include_reference_range
            else [(False, True), (False, False)]
        )
        line = ""
        for inc_ref, inc_prev in attempts:
            line = _render(inc_ref, inc_prev)
            if len(line.split()) <= max_words:
                return line
        return line

    def _compact_overflow_obs_token(
        self,
        obs: NormalizedObservation,
        *,
        include_dir: bool,
        include_val: bool,
        first_person: bool,
    ) -> str:
        key = obs.name.strip().lower()
        if obs.is_qualitative and key in _URINE_PATIENT_PHRASES:
            val_l = obs.value.lower()
            analyte = strip_urine_prefix(obs.name)
            loc = "in my urine" if first_person else "in urine"
            if key == "urine blood" and val_l == "small" and include_val:
                return f"a small amount of blood {loc}"
            if include_val:
                if val_l in _QUAL_QUANTITY_VALUES:
                    return f"{val_l} {analyte} {loc}"
                if val_l == "positive":
                    return f"{analyte} {loc}"
                return f"{analyte} ({val_l}) {loc}"
            return urine_patient_phrase(obs.name, with_my=first_person)

        if first_person:
            name = self._visit_metric_name(obs)
        elif obs.canonical_code == "3016-3" or obs.name.strip().lower() == "tsh":
            name = "thyroid hormone TSH"
        else:
            name = in_sentence_metric_name(obs.name)
        dir_prefix = ""
        if include_dir and not obs.is_qualitative:
            if obs.direction == Direction.HIGH:
                dir_prefix = "high "
            elif obs.direction == Direction.LOW:
                dir_prefix = "low "
        if not include_val:
            return f"{dir_prefix}{name}"
        if obs.is_qualitative:
            return f"{name} ({obs.value.lower()})"
        return f"{dir_prefix}{name} ({format_value_unit(obs.value, obs.unit)})"

    def report_overflow_bullet(
        self,
        overflow: OverflowPlan,
        *,
        max_words: int = 34,
    ) -> str:
        prefix = "Also critically flagged" if overflow.severity == Severity.CRITICAL else "Also outside range"
        obs_all = overflow.all_observations
        line = ""
        for inc_dir, inc_val in ((True, True), (True, False), (False, False)):
            tokens = [
                self._compact_overflow_obs_token(
                    o, include_dir=inc_dir, include_val=inc_val, first_person=False
                )
                for o in obs_all
            ]
            line = f"{prefix}: {self.list_items(tokens)}."
            if len(line.split()) <= max_words:
                return line
        return line

    def report_improved_bullet(
        self,
        improved: Sequence[NormalizedObservation],
        lay_phrase_for_solo: tuple[str, GrammaticalNumber] | None,
    ) -> str:
        if len(improved) == 1:
            o = improved[0]
            subject = capitalize_first(lay_phrase_for_solo[0]) if lay_phrase_for_solo else sentence_start_metric_name(o.name)
            if o.previous_value is not None and o.previous_value != o.value:
                return f"{subject} improved {self._prev_pair_text(o)}, back in range."
            return f"{subject} ({format_value_unit(o.value, o.unit)}) returned to normal."
        parts = [
            f"{self._strip_inner_parens(_SHORT_ACRONYM_GLOSS_BY_CODE.get(o.canonical_code, in_sentence_metric_name(o.name)))} ({format_value_unit(o.value, o.unit)})"
            for o in improved
        ]
        return f"{capitalize_first(self.list_items(parts))} returned to normal."

    def report_notable_shift_bullet(
        self,
        shifts: Sequence[NormalizedObservation],
        lay_phrase_for_solo: tuple[str, GrammaticalNumber] | None,
    ) -> str:
        if len(shifts) == 1:
            o = shifts[0]
            subject = capitalize_first(lay_phrase_for_solo[0]) if lay_phrase_for_solo else sentence_start_metric_name(o.name)
            rng_txt = format_parsed_range_lay(o.parsed_range, o.range_text, unit=o.unit)
            rng = f" ({rng_txt})" if rng_txt else ""
            if o.previous_value is not None:
                return f"{subject} stayed in range, shifting {self._prev_pair_text(o)}{rng}."
            return f"{subject} stayed in range at {format_value_unit(o.value, o.unit)}{rng}."
        parts = [
            f"{in_sentence_metric_name(o.name)} ({self._prev_pair_text(o).removeprefix('from ')})"
            if o.previous_value is not None
            else f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})"
            for o in shifts[:2]
        ]
        if len(shifts) > 2:
            return f"In-range shifts near limits: {', '.join(parts)}, and others."
        return f"In-range shifts near limits: {self.list_items(parts)}."

    def _short_around_item(self, item: AroundContextItem) -> str:
        label = item.label.strip()
        value = item.value.strip()
        if not label or not value:
            return ""
        ll = label.lower()
        if "sleep" in ll:
            return f"sleep {value}"
        if "blood pressure" in ll:
            return f"blood pressure {value}"
        if "step" in ll:
            return f"steps {value}"
        if "resting heart" in ll:
            return f"resting heart rate {value}"
        if "heart rate" in ll:
            return f"heart rate {value}"
        if "exercise" in ll:
            return f"exercise {value}"
        if "weight" in ll:
            return f"weight {value}"
        if "cycle day" in ll:
            day_val = re.sub(r"^day\s+", "", value, flags=re.IGNORECASE).strip()
            return f"cycle day {day_val}"
        return f"{ll} {value}"

    def report_around_groups(
        self,
        groups: Sequence[AroundContextGroup],
        *,
        max_words: int = 34,
    ) -> str:
        rendered_groups: list[tuple[str, list[str]]] = []
        for grp in groups:
            tag = _WINDOW_SHORT_TAG.get(grp.window.strip().lower(), grp.window.strip().lower())
            vals = [tok for it in grp.items if (tok := self._short_around_item(it))]
            if vals:
                rendered_groups.append((tag, vals))
        if not rendered_groups:
            return ""

        def _format(grps: Sequence[tuple[str, list[str]]]) -> str:
            parts = [f"{', '.join(vals)} ({tag})" if tag else ", ".join(vals) for tag, vals in grps]
            return f"Around this test: {'; '.join(parts)}."

        line = _format(rendered_groups)
        while len(line.split()) > max_words and sum(len(v) for _, v in rendered_groups) > 1:
            last_tag, last_vals = rendered_groups[-1]
            if len(last_vals) > 1:
                rendered_groups[-1] = (last_tag, last_vals[:-1])
            else:
                rendered_groups.pop()
            line = _format(rendered_groups)
        return line

    # --- Visit Prep ---

    def _visit_extra_signal_tail(
        self,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str:
        extras: list[str] = []
        if has_hba1c_discordance:
            extras.append("an HbA1c–home glucose gap")
        if has_salient_home_change or home_change_summary_kind != HomeChangeSummaryKind.NONE:
            home_tail_map = {
                HomeChangeSummaryKind.SINGLE_WEIGHT: "a notable weight change",
                HomeChangeSummaryKind.SINGLE_VITAL: "a notable home vital change",
                HomeChangeSummaryKind.SINGLE_MEASUREMENT: "a notable home measurement change",
                HomeChangeSummaryKind.MULTI_VITALS: "notable home vital changes",
                HomeChangeSummaryKind.MULTI_MEASUREMENTS: "notable home health changes",
            }
            extras.append(home_tail_map.get(home_change_summary_kind, "notable home vital changes"))
        if not extras:
            return ""
        return f", alongside {self.list_items(extras)}"

    def visit_critical_summary(
        self,
        crit_areas: Sequence[SummaryArea],
        has_others: bool,
        *,
        has_extra_critical: bool = False,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str:
        labels = self._area_labels(crit_areas)
        if has_extra_critical:
            area_text = ", ".join(labels) + ", and other critical areas"
        else:
            area_text = self.list_items(labels)
        tail = ", plus other areas outside range" if has_others else ""
        extra = self._visit_extra_signal_tail(
            has_hba1c_discordance=has_hba1c_discordance,
            has_salient_home_change=has_salient_home_change,
            home_change_summary_kind=home_change_summary_kind,
        )
        return f"Urgent review needed for {area_text}{tail}{extra}."

    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str:
        extra = self._visit_extra_signal_tail(
            has_hba1c_discordance=has_hba1c_discordance,
            has_salient_home_change=has_salient_home_change,
            home_change_summary_kind=home_change_summary_kind,
        )
        if has_extra:
            labels = self._area_labels([*shift_areas, *unret_areas])
            return f"{capitalize_first(', '.join(labels))}, and other areas need review at this visit{extra}."
        s_text = capitalize_first(self.list_items(self._area_labels(shift_areas)))
        u_text = self.list_items(self._area_labels(unret_areas))
        u_num = GrammaticalNumber.PLURAL if len(unret_areas) > 1 else self.summary_area_number(unret_areas[0])
        need_verb = "need" if u_num == GrammaticalNumber.PLURAL else "needs"
        return f"{s_text} shifted outside range; earlier {u_text} still {need_verb} follow-up{extra}."

    def visit_shifts_only_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        has_extra: bool,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str:
        labels = self._area_labels(shift_areas)
        extra = self._visit_extra_signal_tail(
            has_hba1c_discordance=has_hba1c_discordance,
            has_salient_home_change=has_salient_home_change,
            home_change_summary_kind=home_change_summary_kind,
        )
        if has_extra:
            return f"{capitalize_first(', '.join(labels))}, and other areas shifted outside range{extra} — review at this visit."
        return f"{capitalize_first(self.list_items(labels))} shifted outside range{extra} — review at this visit."

    def visit_unretested_only_summary(
        self,
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
        *,
        has_hba1c_discordance: bool = False,
        has_salient_home_change: bool = False,
        home_change_summary_kind: HomeChangeSummaryKind = HomeChangeSummaryKind.NONE,
    ) -> str:
        extra = self._visit_extra_signal_tail(
            has_hba1c_discordance=has_hba1c_discordance,
            has_salient_home_change=has_salient_home_change,
            home_change_summary_kind=home_change_summary_kind,
        )
        if has_extra:
            labels = self._area_labels(unret_areas)
            return f"Earlier {', '.join(labels)}, and other areas were outside range and haven't been rechecked{extra}."
        u_text = self.list_items(self._area_labels(unret_areas))
        u_num = GrammaticalNumber.PLURAL if len(unret_areas) > 1 else self.summary_area_number(unret_areas[0])
        be_v = self.be_past(u_num)
        have_v = "haven't" if u_num == GrammaticalNumber.PLURAL else "hasn't"
        return f"Earlier {u_text} {be_v} outside range and {have_v} been rechecked{extra}."

    def visit_hba1c_only_summary(self) -> str:
        return "Your HbA1c and home glucose averages differ — review at this visit."

    def _visit_trend_metric_name(self, trend: InRangeTrend) -> str:
        if trend.canonical_code in {"4548-4", "17856-6"} or "a1c" in trend.test.strip().lower():
            return "HbA1c"
        return in_sentence_metric_name(trend.test or "a result")

    def visit_trends_only_summary(
        self,
        trends: Sequence[InRangeTrend],
        *,
        has_non_actionable_only_labs: bool = False,
    ) -> str:
        names = [self._visit_trend_metric_name(t) for t in trends]
        prefix = "Your labs needed no follow-up" if has_non_actionable_only_labs else "Your results stayed in range"
        return f"{prefix}, though {self.list_items(names)} shifted — worth watching."

    def visit_homes_only_summary(
        self,
        homes: Sequence[HomeMetricChange],
        *,
        has_non_actionable_only_labs: bool = False,
    ) -> str:
        names = [self._friendly_home_metric(h.metric) for h in homes]
        prefix = "Your labs needed no follow-up" if has_non_actionable_only_labs else "Your labs stayed in range"
        return f"{prefix}, while {self.list_items(names)} shifted — worth talking about."

    def visit_quiet_summary(self) -> str:
        return "Your lab results stayed steady since your last visit."

    def _visit_metric_name(self, obs: NormalizedObservation) -> str:
        if obs.is_hba1c:
            return "HbA1c"
        return in_sentence_metric_name(obs.name)

    def _visit_subject(self, obs: NormalizedObservation) -> tuple[str, GrammaticalNumber]:
        if obs.is_qualitative and obs.name.strip().lower() in _URINE_PATIENT_PHRASES:
            return (urine_patient_phrase(obs.name, with_my=True), urine_phrase_number(obs.name))
        return (f"my {self._visit_metric_name(obs)}", metric_number(obs.name))

    def _visit_clause_text(
        self,
        obs: NormalizedObservation,
        *,
        with_my: bool,
        include_val: bool,
        is_critical: bool = False,
    ) -> str:
        key = obs.name.strip().lower()
        crit_qual = " (critically abnormal)" if is_critical else ""
        if obs.is_qualitative and key in _URINE_PATIENT_PHRASES:
            subj = urine_patient_phrase(obs.name, with_my=with_my)
            num = urine_phrase_number(obs.name)
            if not include_val:
                abn_w = "critically abnormal" if is_critical else "abnormal"
                return f"{subj} tested {abn_w}"
            val_l = obs.value.lower()
            if key == "urine blood" and val_l == "small":
                loc = "in my urine" if with_my else "in urine"
                return f"a small amount of blood appeared {loc}{crit_qual}"
            if val_l in _QUAL_QUANTITY_VALUES:
                analyte = strip_urine_prefix(obs.name)
                loc = "in my urine" if with_my else "in urine"
                return f"{val_l} {analyte} {self.be_past(num)} detected {loc}{crit_qual}"
            return f"{subj} tested {val_l}{crit_qual}"

        nm = in_sentence_metric_name(obs.name)
        subj = f"my {nm}" if with_my else nm
        num = metric_number(obs.name)
        if obs.is_qualitative:
            if not include_val:
                abn_w = "critically abnormal" if is_critical else "abnormal"
                return f"{subj} tested {abn_w}"
            return f"{subj} tested {obs.value.lower()}{crit_qual}"

        val = format_value_unit(obs.value, obs.unit)
        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
        if aligned_up:
            if is_critical:
                return f"{subj} rose critically high to {val}" if include_val else f"{subj} rose critically high"
            return f"{subj} rose to {val}" if include_val else f"{subj} rose above range"
        if aligned_down:
            if is_critical:
                return f"{subj} dropped critically low to {val}" if include_val else f"{subj} dropped critically low"
            return f"{subj} fell to {val}" if include_val else f"{subj} dropped below range"
        if is_critical:
            side = (
                "critically high"
                if obs.direction == Direction.HIGH
                else ("critically low" if obs.direction == Direction.LOW else "critically outside range")
            )
        else:
            side = "high" if obs.direction == Direction.HIGH else ("low" if obs.direction == Direction.LOW else "outside range")
        return f"{subj} {self.be_present(num)} {side} at {val}" if include_val else f"{subj} {self.be_present(num)} {side}"

    def _visit_noncrit_tail(self, frame_index: int) -> str:
        tails = (
            "— should we follow up?",
            "— should we look into that?",
            "— should we talk about that?",
        )
        return tails[frame_index % len(tails)]

    def visit_single_shift_question(
        self,
        obs: NormalizedObservation,
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        if obs.is_qualitative:
            key = obs.name.strip().lower()
            val_l = obs.value.lower()
            is_crit = obs.severity == Severity.CRITICAL
            if key in _URINE_PATIENT_PHRASES:
                analyte = strip_urine_prefix(obs.name)
                prev_p = f" (previously {obs.previous_value.lower()})" if (obs.previous_value and not compact) else ""
                if key == "urine blood" and val_l == "small":
                    base = "a small amount of blood was detected in my urine"
                elif val_l in _QUAL_QUANTITY_VALUES:
                    verb = "were" if key in _URINE_PLURAL_KEYS else "was"
                    base = f"{val_l} {analyte} {verb} detected in my urine"
                else:
                    base = f"{analyte} tested {val_l} in my urine"
                if is_crit:
                    return f"{capitalize_first(base)} and flagged critical{prev_p} — do I need urgent follow-up?"
                slot = frame_index % 3
                if slot == 0:
                    return f"{capitalize_first(base)}{prev_p} — should we check why?"
                if slot == 1:
                    return f"Could we check why {base}{prev_p}?"
                return f"Should we follow up because {base}{prev_p}?"
            subj, _ = self._visit_subject(obs)
            if is_crit:
                return f"{capitalize_first(subj)} tested {val_l} and was flagged critical — do I need urgent follow-up?"
            if obs.trajectory == TrajectoryKind.PERSISTENT or (
                obs.previous_value is not None and obs.previous_value.strip().lower() == val_l
            ):
                return f"{capitalize_first(subj)} remained {val_l} — should we check why?"
            if obs.previous_value is not None and not compact:
                return f"{capitalize_first(subj)} changed from {obs.previous_value.lower()} to {val_l} — should we check why?"
            return f"Should we check why {subj} tested {val_l}?"

        subj, num = self._visit_subject(obs)
        val = format_value_unit(obs.value, obs.unit)
        traj = obs.trajectory

        if obs.severity == Severity.CRITICAL:
            if obs.direction not in {Direction.HIGH, Direction.LOW}:
                return f"{capitalize_first(subj)} {self.be_present(num)} critically outside range at {val} — do I need urgent follow-up?"
            dir_word = "high" if obs.direction == Direction.HIGH else "low"
            if obs.previous_value is not None and not compact and traj == TrajectoryKind.WORSENING:
                verb = "rose" if obs.change_direction == ChangeDirection.UP else "dropped"
                if frame_index % 2 == 0:
                    return f"{capitalize_first(subj)} {verb} critically {dir_word} {self._prev_pair_text(obs)} — do I need urgent follow-up?"
                return f"How urgently should we act since {subj} {verb} critically {dir_word} {self._prev_pair_text(obs)}?"
            if obs.previous_value is not None and not compact and traj == TrajectoryKind.PARTIAL_IMPROVEMENT:
                return f"{capitalize_first(subj)} improved {self._prev_pair_text(obs)}, though still critically {dir_word} — how urgently should we act?"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} {self.be_present(num)} critically {dir_word} at {val} — do I need urgent follow-up?"
            return f"Do I need urgent follow-up for {subj} at {val} (critically {dir_word})?"

        if traj == TrajectoryKind.WORSENING and obs.direction in {Direction.HIGH, Direction.LOW}:
            verb = "rose" if obs.direction == Direction.HIGH else "fell"
            verb_ing = "rising" if obs.direction == Direction.HIGH else "dropping"
            span = (
                self._prev_pair_text(obs)
                if (not compact and obs.previous_value is not None)
                else f"to {val}"
            )
            slot = frame_index % 4
            if slot == 0:
                return f"{capitalize_first(subj)} {verb} {span} — should we follow up?"
            if slot == 1:
                return f"Could we review {subj}, which {verb} {span}?"
            if slot == 2:
                return f"Should we check why {subj} {verb} {span}?"
            return (
                f"What might explain {subj} {verb_ing} {span}?"
                if (not compact and obs.previous_value is not None)
                else f"Why did {subj} shift {span}?"
            )

        if traj == TrajectoryKind.PARTIAL_IMPROVEMENT and obs.previous_value is not None and not compact and obs.direction in {Direction.HIGH, Direction.LOW}:
            side = "high" if obs.direction == Direction.HIGH else "low"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} improved {self._prev_pair_text(obs)}, still {side} — should we follow up?"
            return (
                f"Since {subj} improved {self._prev_pair_text(obs)} but {self.be_present(num)} still {side}, "
                f"should we keep checking {self.pronoun_obj(num)}?"
            )

        side = "above" if obs.direction == Direction.HIGH else ("below" if obs.direction == Direction.LOW else "outside")
        if traj == TrajectoryKind.PERSISTENT:
            return f"{capitalize_first(subj)} stayed {side} range at {val} — should we follow up?"
        if frame_index % 2 == 0:
            return f"Could we check why {subj} {self.be_present(num)} {side} range at {val}?"
        return f"{capitalize_first(subj)} {self.be_present(num)} {side} range at {val} — should we follow up?"

    def _bucket_shift_verb(
        self,
        obs_list: Sequence[NormalizedObservation],
        direction: Direction,
        *,
        is_critical: bool = False,
    ) -> str:
        if direction == Direction.HIGH:
            if is_critical:
                if all(o.change_direction == ChangeDirection.UP for o in obs_list):
                    return "rose critically high"
                return "are critically high"
            if all(o.change_direction == ChangeDirection.UP for o in obs_list):
                return "rose above range"
            return "are high"
        if is_critical:
            if all(o.change_direction == ChangeDirection.DOWN for o in obs_list):
                return "dropped critically low"
            return "are critically low"
        if all(o.change_direction == ChangeDirection.DOWN for o in obs_list):
            return "dropped below range"
        return "are low"

    def visit_multi_shift_question(
        self,
        cluster: ObservationCluster,
        frame_index: int,
        *,
        compact: bool,
        max_words: int = 26,
    ) -> str:
        is_crit = cluster.severity == Severity.CRITICAL

        def _render(include_val: bool) -> str:
            bucket_parts: list[str] = []
            has_opposite_pair = bool(cluster.high_bucket and cluster.low_bucket and not cluster.abnormal_bucket)

            if cluster.high_bucket:
                if len(cluster.high_bucket) == 1:
                    bucket_parts.append(
                        self._visit_clause_text(
                            cluster.high_bucket[0],
                            with_my=True,
                            include_val=include_val,
                            is_critical=is_crit,
                        )
                    )
                else:
                    items = [
                        f"{self._visit_metric_name(o)} ({format_value_unit(o.value, o.unit)})"
                        if include_val
                        else self._visit_metric_name(o)
                        for o in cluster.high_bucket
                    ]
                    verb = self._bucket_shift_verb(cluster.high_bucket, Direction.HIGH, is_critical=is_crit)
                    bucket_parts.append(f"my {self.list_items(items)} {verb}")

            if cluster.low_bucket:
                if len(cluster.low_bucket) == 1:
                    keep_my = (not bucket_parts) or has_opposite_pair
                    bucket_parts.append(
                        self._visit_clause_text(
                            cluster.low_bucket[0],
                            with_my=keep_my,
                            include_val=include_val,
                            is_critical=is_crit,
                        )
                    )
                else:
                    items = [
                        f"{self._visit_metric_name(o)} ({format_value_unit(o.value, o.unit)})"
                        if include_val
                        else self._visit_metric_name(o)
                        for o in cluster.low_bucket
                    ]
                    prefix = "my " if (not bucket_parts or has_opposite_pair) else ""
                    verb = self._bucket_shift_verb(cluster.low_bucket, Direction.LOW, is_critical=is_crit)
                    bucket_parts.append(f"{prefix}{self.list_items(items)} {verb}")

            if cluster.abnormal_bucket:
                if len(cluster.abnormal_bucket) == 1:
                    bucket_parts.append(
                        self._visit_clause_text(
                            cluster.abnormal_bucket[0],
                            with_my=(not bucket_parts),
                            include_val=include_val,
                            is_critical=is_crit,
                        )
                    )
                else:
                    abn_label = "tested critically abnormal" if is_crit else "tested abnormal"
                    if all(o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES for o in cluster.abnormal_bucket):
                        items = [
                            self._compact_overflow_obs_token(
                                o, include_dir=False, include_val=include_val, first_person=True
                            )
                            for o in cluster.abnormal_bucket
                        ]
                        crit_tail = " (critically abnormal)" if is_crit else ""
                        bucket_parts.append(f"urine tests detected {self.list_items(items)}{crit_tail}")
                    else:
                        has_non_qual = any(not o.is_qualitative for o in cluster.abnormal_bucket)
                        items = [
                            (
                                self._compact_overflow_obs_token(
                                    o, include_dir=False, include_val=include_val, first_person=True
                                )
                                if o.is_qualitative
                                else (
                                    f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})"
                                    if include_val
                                    else in_sentence_metric_name(o.name)
                                )
                            )
                            for o in cluster.abnormal_bucket
                        ]
                        prefix = "my " if (has_non_qual and not bucket_parts) else ""
                        bucket_parts.append(f"{prefix}{self.list_items(items)} {abn_label}")

            if len(bucket_parts) == 1:
                body = bucket_parts[0]
            elif len(bucket_parts) == 2:
                conn = " while " if (cluster.high_bucket and cluster.low_bucket) else " and "
                body = f"{bucket_parts[0]}{conn}{bucket_parts[1]}"
            else:
                body = f"{bucket_parts[0]}, {bucket_parts[1]}, and {bucket_parts[2]}"

            if cluster.severity == Severity.CRITICAL:
                return f"{capitalize_first(body)} — do I need urgent follow-up?"
            slot = frame_index % 4
            if slot == 1 and not body.startswith("urine "):
                return f"Could we review why {body}?"
            if slot == 2:
                return f"{capitalize_first(body)} — should we look into that?"
            if slot == 3 and not body.startswith("urine "):
                return f"Should we check why {body}?"
            return f"{capitalize_first(body)} {self._visit_noncrit_tail(frame_index)}"

        q = _render(include_val=(not compact))
        if len(q.split()) > max_words:
            q = _render(include_val=False)
        return q

    def visit_single_unretested_question(
        self,
        obs: NormalizedObservation,
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        subj, num = self._visit_subject(obs)
        val = format_value_unit(obs.value, obs.unit)
        pron = self.pronoun_obj(num)
        pron_subj = "they" if num == GrammaticalNumber.PLURAL else "it"
        date_part = "" if compact else (f" on {obs.date}" if (obs.severity == Severity.CRITICAL and obs.date) else "")

        if obs.severity == Severity.CRITICAL:
            if obs.is_qualitative:
                crit_clause = f"tested {obs.value.lower()} and {self.be_past(num)} flagged critical"
            elif obs.direction == Direction.HIGH:
                crit_clause = f"{self.be_past(num)} critically high at {val}"
            elif obs.direction == Direction.LOW:
                crit_clause = f"{self.be_past(num)} critically low at {val}"
            else:
                crit_clause = f"{self.be_past(num)} critically outside range at {val}"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} {crit_clause}{date_part} — should we recheck {pron} right away?"
            return f"Do we need to repeat {subj} right away since {pron_subj} {crit_clause}{date_part}?"

        if obs.is_qualitative:
            return f"{capitalize_first(subj)} tested {obs.value.lower()} — should we recheck {pron}?"
        if obs.direction == Direction.HIGH:
            flag_txt = f"high at {val}"
            side = "high"
        elif obs.direction == Direction.LOW:
            flag_txt = f"low at {val}"
            side = "low"
        else:
            flag_txt = f"outside range at {val}"
            side = "abnormal"
        if frame_index % 2 == 0:
            return f"Should we recheck my {side} {self._visit_metric_name(obs)} ({val})?"
        return f"Could we repeat {subj}, which {self.be_past(num)} {flag_txt}?"

    def visit_multi_unretested_question(
        self,
        obs_list: Sequence[NormalizedObservation],
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        is_critical = any(o.severity == Severity.CRITICAL for o in obs_list)
        all_urine_qual = all(
            o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES for o in obs_list
        )
        has_urine_qual = any(
            o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES for o in obs_list
        )
        dirs = {o.direction for o in obs_list}
        if not all_urine_qual and not is_critical:
            if len(dirs) == 1 and Direction.HIGH in dirs:
                adj = "high "
            elif len(dirs) == 1 and Direction.LOW in dirs:
                adj = "low "
            else:
                adj = ""
        else:
            adj = ""

        items: list[str] = []
        for o in obs_list:
            if o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES:
                items.append(
                    self._compact_overflow_obs_token(
                        o, include_dir=False, include_val=(not compact), first_person=True
                    )
                )
            else:
                nm = self._visit_metric_name(o)
                tok = f"{nm} ({format_value_unit(o.value, o.unit)})" if not compact else nm
                if has_urine_qual:
                    items.append(f"my {adj}{tok}")
                else:
                    items.append(tok)

        if has_urine_qual:
            rendered = self.list_items(items)
        else:
            rendered = f"my {adj}{self.list_items(items)}"

        if is_critical:
            return f"{capitalize_first(rendered)} were critically flagged — should we recheck them right away?"
        if frame_index % 2 == 0:
            return f"Should we recheck {rendered}?"
        return f"Could we repeat {rendered}?"

    def visit_overflow_question(
        self,
        overflow: OverflowPlan,
        *,
        max_words: int = 26,
    ) -> str:
        prefix = "Do we also need to urgently check" if overflow.severity == Severity.CRITICAL else "Could we also check"
        shifts = overflow.shift_observations
        unret = overflow.unretested_observations
        line = ""
        for inc_dir, inc_val in ((True, True), (True, False), (False, False)):
            combined_tokens: list[str] = []
            if shifts:
                for idx_s, o in enumerate(shifts):
                    tok = self._compact_overflow_obs_token(
                        o, include_dir=inc_dir, include_val=inc_val, first_person=True
                    )
                    if idx_s == 0 and not (o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES):
                        tok = f"my {tok}"
                    combined_tokens.append(tok)
            if unret:
                unret_tokens = [
                    self._compact_overflow_obs_token(
                        o, include_dir=inc_dir, include_val=inc_val, first_person=True
                    )
                    for o in unret
                ]
                shifts_all_urine = bool(shifts) and all(
                    o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES for o in shifts
                )
                first_unret_is_urine = bool(
                    unret[0].is_qualitative and unret[0].name.strip().lower() in _URINE_PATIENT_PHRASES
                )
                my_prefix = "my " if (shifts_all_urine and not first_unret_is_urine) else ""
                combined_tokens.append(f"{my_prefix}earlier {self.list_items(unret_tokens)}")
            line = f"{prefix} {self.list_items(combined_tokens)}?"
            if len(line.split()) <= max_words:
                return line
        return line

    def visit_hba1c_question(
        self,
        hba1c: Hba1cDiscordance,
        *,
        compact: bool = False,
    ) -> str:
        pct = hba1c.hba1c_percent.strip()
        eag = hba1c.estimated_average_glucose.strip()
        home = hba1c.home_average_glucose.strip()
        unit = humanize_unit(hba1c.glucose_unit or "mg/dL")
        win_days = hba1c.home_window_days if hba1c.home_window_days is not None else 90
        if eag and not compact:
            return (
                f"My HbA1c of {pct}% points to an average glucose around {eag} {unit}, "
                f"while my {win_days}-day home average is {home} {unit} — why might they differ?"
            )
        return f"My HbA1c of {pct}% and {win_days}-day home glucose average of {home} {unit} differ — why might that be?"

    def _trend_span(self, t: InRangeTrend, *, with_from: bool = True) -> str:
        pts = t.points
        if len(pts) >= 2 and pts[0].value and pts[-1].value:
            u0 = pts[0].unit or t.unit
            u1 = pts[-1].unit or t.unit
            span = format_value_span(pts[0].value, u0, pts[-1].value, u1)
            return f"from {span}" if with_from else f"({span})"
        return ""

    def visit_trends_question(
        self,
        trends: Sequence[InRangeTrend],
        *,
        frame_index: int = 0,
        compact: bool = False,
    ) -> str:
        if len(trends) == 1:
            t = trends[0]
            nm = self._visit_trend_metric_name(t)
            d = t.direction.strip()
            verb = "trended up" if d == "up" else ("trended down" if d == "down" else "shifted")
            sp = "" if compact else self._trend_span(t, with_from=True)
            clauses = [c for c in (f"{nm} {verb}", sp, "while still in range") if c]
            body = " ".join(clauses)
            if frame_index % 2 == 0:
                return f"My {body} — is that trend worth watching?"
            rel_clauses = [c for c in (verb, sp, "while still in range") if c]
            return f"Could we talk about my {nm}, which {' '.join(rel_clauses)}?"

        dirs = {t.direction.strip() for t in trends}
        if len(dirs) == 1:
            d = next(iter(dirs))
            verb = "trended up" if d == "up" else ("trended down" if d == "down" else "shifted")
            parts = []
            for t in trends:
                nm = self._visit_trend_metric_name(t)
                sp = "" if compact else self._trend_span(t, with_from=False)
                parts.append(f"{nm} {sp}".strip())
            return f"My {self.list_items(parts)} {verb} while still in range — is either trend worth watching?"

        if not compact:
            parts = []
            for t in trends:
                nm = self._visit_trend_metric_name(t)
                d = t.direction.strip()
                verb = "rose" if d == "up" else ("dropped" if d == "down" else "shifted")
                sp = self._trend_span(t, with_from=False)
                parts.append(f"my {nm} {verb} {sp}".strip())
            candidate = f"While still in range, {self.list_items(parts)} — should we keep an eye on either?"
            if len(candidate.split()) <= 26:
                return candidate

        verb_parts = []
        for t in trends:
            nm = self._visit_trend_metric_name(t)
            d = t.direction.strip()
            verb = "rose" if d == "up" else ("dropped" if d == "down" else "shifted")
            verb_parts.append(f"{nm} {verb}")
        return f"While still in range, my {self.list_items(verb_parts)} — should we watch either?"

    def _friendly_home_metric(self, raw_metric: str) -> str:
        ml = raw_metric.strip().lower()
        if "step" in ml:
            return "daily steps"
        if "exercise" in ml:
            return "daily exercise"
        if "sleep" in ml:
            return "sleep"
        return in_sentence_metric_name(raw_metric)

    def _home_clause(self, h: HomeMetricChange, *, compact: bool, with_my: bool) -> str:
        raw_m = h.metric
        ml = raw_m.strip().lower()
        is_weight = "weight" in ml
        m = self._friendly_home_metric(raw_m)
        span = "" if compact else f" from {self._home_val_span(raw_m, h.previous_average, h.current_average, h.unit)}"
        paren_span = "" if compact else f" ({self._home_val_span(raw_m, h.previous_average, h.current_average, h.unit)})"
        if is_weight and h.direction == ChangeDirection.UP:
            return f"I gained weight{span}" if with_my else f"I gained weight{paren_span}"
        if is_weight and h.direction == ChangeDirection.DOWN:
            return f"I lost weight{span}" if with_my else f"I lost weight{paren_span}"
        verb = self._home_verb(h)
        subj = f"my {m}" if with_my else m
        return f"{subj} {verb}{span}" if with_my else f"{subj} {verb}{paren_span}"

    def _home_verb(self, h: HomeMetricChange) -> str:
        ml = h.metric.strip().lower()
        use_inc_dec = any(k in ml for k in ("sleep", "exercise", "step"))
        if h.direction == ChangeDirection.UP:
            return "increased" if use_inc_dec else "rose"
        if h.direction == ChangeDirection.DOWN:
            return "decreased" if use_inc_dec else "dropped"
        return "shifted"

    def _home_val_span(self, raw_metric: str, prev_avg: str, curr_avg: str, unit: str) -> str:
        u = "" if ("step" in raw_metric.lower() and unit.strip().lower() == "steps") else unit
        return f"{format_numeric_token(prev_avg)} to {format_value_unit(curr_avg, u)}"

    def visit_homes_question(
        self,
        homes: Sequence[HomeMetricChange],
        *,
        has_actionable: bool,
        frame_index: int = 0,
        compact: bool = False,
    ) -> str:
        if len(homes) == 1:
            h = homes[0]
            clause = self._home_clause(h, compact=compact, with_my=True)
            if h.polarity == HomeMetricPolarity.BENIGN_IMPROVEMENT and not has_actionable:
                return f"{capitalize_first(clause)} — does that look good?"
            slot = frame_index % 3
            if slot == 0:
                return f"{capitalize_first(clause)} — should we talk about that?"
            if slot == 1 and "I gained" not in clause and "I lost" not in clause:
                m = self._friendly_home_metric(h.metric)
                verb = self._home_verb(h)
                span = "" if compact else f" from {self._home_val_span(h.metric, h.previous_average, h.current_average, h.unit)}"
                return f"Could we talk about my {m}, which {verb}{span}?"
            return f"{capitalize_first(clause)} — is that worth discussing?"

        parts: list[str] = []
        prev_was_my = False
        for idx_h, h in enumerate(homes):
            is_weight = h.metric_kind == HomeMetricKind.WEIGHT
            if is_weight and h.direction in {ChangeDirection.UP, ChangeDirection.DOWN}:
                verb_w = "I gained weight" if h.direction == ChangeDirection.UP else "I lost weight"
                span_w = "" if compact else f" ({self._home_val_span(h.metric, h.previous_average, h.current_average, h.unit)})"
                parts.append(f"{verb_w}{span_w}")
                prev_was_my = False
            else:
                m = self._friendly_home_metric(h.metric)
                verb = self._home_verb(h)
                prefix = "my " if (idx_h == 0 or not prev_was_my) else ""
                if compact:
                    parts.append(f"{prefix}{m} {verb}")
                else:
                    span = self._home_val_span(h.metric, h.previous_average, h.current_average, h.unit)
                    parts.append(f"{prefix}{m} {verb} ({span})")
                prev_was_my = True
        body = self.list_items(parts)
        if frame_index % 2 == 0:
            return f"{capitalize_first(body)} — should we talk about those?"
        return f"Could we talk about why {body}?"

    def visit_between_visits_question(
        self,
        items: Sequence[BetweenVisitMetric],
        *,
        compact: bool = False,
    ) -> str:
        parts = []
        for it in items:
            raw_m = it.metric.strip()
            ml = raw_m.lower()
            m = self._friendly_home_metric(raw_m)
            raw_u = it.unit
            u = "" if ("step" in ml and raw_u.strip().lower() == "steps") else raw_u
            if compact:
                parts.append(f"my {m}")
            else:
                avg = format_value_unit(it.average, u)
                parts.append(f"my {m} averaged {avg}")
        if compact:
            return f"Between visits, how do {self.list_items(parts)} look?"
        pron_demo = "do those" if len(parts) > 1 else "does that"
        return f"{capitalize_first(self.list_items(parts))} between visits — {pron_demo} look on track?"

    def visit_gap_question(
        self,
        gap: TrackingGap,
        *,
        compact: bool = False,
    ) -> str:
        raw_m = gap.metric
        m = self._friendly_home_metric(raw_m)
        pron = self.pronoun_obj(metric_number(raw_m))
        last = gap.last_reading.strip()
        if last and not compact:
            return f"I haven't logged my {m} since {last} — should I start tracking {pron} again?"
        return f"I haven't logged my {m} recently — should I start tracking {pron} again?"

    def visit_routine_question(self) -> str:
        return "Are there any routine checks to keep in mind before the next visit?"


ENGLISH_STRINGS = EnglishNarrativeStrings()
