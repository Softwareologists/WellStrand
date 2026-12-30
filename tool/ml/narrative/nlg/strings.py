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
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    NonActionableReason,
    NormalizedObservation,
    ObservationCluster,
    OverflowPlan,
    Severity,
    SummaryArea,
    SummaryAreaKey,
    TrackingGap,
)

_PLAIN_CAPITALIZED_WORD_RE = re.compile(r"^[A-Z][a-z]+$")
_INT_STR_RE = re.compile(r"^\d{4,}$")
_NUM_RE = re.compile(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?")
_NUM_PART = r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?"
_RANGE_PAIR_RE = re.compile(rf"^\s*({_NUM_PART})\s*(?:[-–]|to)\s*({_NUM_PART})(%)?(?:\s+.*)?$", re.IGNORECASE)
_RANGE_UPPER_RE = re.compile(rf"^\s*(<=|≤|<)\s*({_NUM_PART})(%)?(?:\s+.*)?$")
_RANGE_LOWER_RE = re.compile(rf"^\s*(>=|≥|>)\s*({_NUM_PART})(%)?(?:\s+.*)?$")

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
    SummaryAreaKey.METABOLIC_MARKERS: ("metabolic tests", _P),
    SummaryAreaKey.OTHER_CLINICAL: ("other lab results", _P),
    SummaryAreaKey.HEMOGLOBIN: ("hemoglobin", _S),
    SummaryAreaKey.WHITE_BLOOD_CELLS: ("white blood cells", _P),
    SummaryAreaKey.PLATELETS: ("platelets", _P),
    SummaryAreaKey.TRIGLYCERIDES: ("triglycerides", _P),
    SummaryAreaKey.LIPID_LEVELS: ("lipid levels", _P),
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
    if _INT_STR_RE.match(v):
        return f"{int(v):,}"
    return v


def format_value_unit(value: str, unit: str) -> str:
    v = format_numeric_token(value)
    u = humanize_unit(unit)
    if not u:
        return v
    if u == "%":
        return f"{v}%"
    return f"{v} {u}"


def format_range_lay(range_text: str) -> str:
    """Format ASCII & Dart Unicode ranges cleanly, preserving inclusive vs. strict bounds."""
    r = range_text.strip()
    if not r:
        return ""
    m = _RANGE_UPPER_RE.match(r)
    if m:
        op, num, pct = m.group(1), m.group(2), m.group(3) or ""
        if op in {"<=", "≤"}:
            return f"normal {num}{pct} or below"
        return f"normal under {num}{pct}"
    m = _RANGE_LOWER_RE.match(r)
    if m:
        op, num, pct = m.group(1), m.group(2), m.group(3) or ""
        if op in {">=", "≥"}:
            return f"normal {num}{pct} or above"
        return f"normal over {num}{pct}"
    m = _RANGE_PAIR_RE.match(r)
    if m:
        pct = m.group(3) or ""
        return f"normal {m.group(1)}–{m.group(2)}{pct}"
    return f"normal {r}"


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
    def topic_frame(self, cause_id: CauseId, obs_list: Sequence[NormalizedObservation]) -> str: ...

    # Report summary methods
    def report_empty_summary(self) -> str: ...
    def report_unknown_only_summary(self) -> str: ...
    def report_normal_with_unknown_summary(self, normal_count: int, unknown_count: int) -> str: ...
    def report_non_actionable_only_summary(self, count: int) -> str: ...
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
    ) -> str: ...
    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
    ) -> str: ...
    def visit_shifts_only_summary(self, shift_areas: Sequence[SummaryArea], has_extra: bool) -> str: ...
    def visit_unretested_only_summary(self, unret_areas: Sequence[SummaryArea], has_extra: bool) -> str: ...
    def visit_hba1c_only_summary(self) -> str: ...
    def visit_trends_only_summary(self, trends: Sequence[InRangeTrend]) -> str: ...
    def visit_homes_only_summary(self, homes: Sequence[HomeMetricChange]) -> str: ...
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
        return [self.summary_area_label(a) for a in areas]

    def be_present(self, number: GrammaticalNumber) -> str:
        return "are" if number == GrammaticalNumber.PLURAL else "is"

    def be_past(self, number: GrammaticalNumber) -> str:
        return "were" if number == GrammaticalNumber.PLURAL else "was"

    def pronoun_obj(self, number: GrammaticalNumber) -> str:
        return "them" if number == GrammaticalNumber.PLURAL else "it"

    def topic_frame(self, cause_id: CauseId, obs_list: Sequence[NormalizedObservation]) -> str:
        if cause_id == CauseId.LIPID_METABOLISM:
            has_tg = any(
                o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides"
                for o in obs_list
            )
            return "Lipids:" if has_tg else "Cholesterol:"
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

    def report_non_actionable_only_summary(self, count: int) -> str:
        note = "a non-urgent note is" if count == 1 else "non-urgent notes are"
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
        rng = f" ({format_range_lay(obs.range_text)})" if obs.range_text else ""
        verb = self.be_present(metric_number(obs.name))
        if obs.non_actionable_reason == NonActionableReason.PROTECTIVE_HIGH_HDL:
            return f"Protective {in_sentence_metric_name(obs.name)} {verb} above range at {val}{rng}, generally favorable."
        if obs.non_actionable_reason == NonActionableReason.LOW_CREATININE:
            return f"{name} {verb} below the limit at {val}{rng}, often seen with lower muscle mass — typically non-urgent."
        side = "below" if obs.direction == Direction.LOW else "above"
        return f"{name} {verb} slightly {side} the limit at {val}{rng} — typically non-urgent."

    def _prev_pair_text(self, obs: NormalizedObservation) -> str:
        assert obs.previous_value is not None
        curr_u = humanize_unit(obs.unit)
        prev_u = humanize_unit(obs.previous_unit) if obs.previous_unit else curr_u
        if prev_u and curr_u and prev_u != curr_u:
            return f"from {format_value_unit(obs.previous_value, obs.previous_unit)} to {format_value_unit(obs.value, obs.unit)}"
        return f"from {format_numeric_token(obs.previous_value)} to {format_value_unit(obs.value, obs.unit)}"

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
        rng = f" ({format_range_lay(obs.range_text)})" if (use_ref and obs.range_text) else ""

        same_unit = (
            obs.previous_value is not None
            and (not obs.previous_unit or not obs.unit or humanize_unit(obs.previous_unit) == humanize_unit(obs.unit))
        )
        same_val = same_unit and obs.previous_value.strip() == obs.value.strip()

        if obs.severity == Severity.CRITICAL:
            if obs.direction not in {Direction.HIGH, Direction.LOW}:
                return f"{subject} {self.be_present(num)} critically outside range at {val}{rng}."
            dir_word = "high" if obs.direction == Direction.HIGH else "low"
            aligned = (
                (obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP)
                or (obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN)
            )
            partial_improve = (
                (obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.DOWN)
                or (obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.UP)
            )
            if obs.previous_value is not None and not same_val and aligned:
                verb = "rose" if obs.change_direction == ChangeDirection.UP else "dropped"
                return f"{subject} {verb} critically {dir_word} {self._prev_pair_text(obs)}{rng}."
            if obs.previous_value is not None and not same_val and partial_improve:
                return f"{subject} improved {self._prev_pair_text(obs)}, though still critically {dir_word}{rng}."
            return f"{subject} {self.be_present(num)} critically {dir_word} at {val}{rng}."

        if same_val and obs.previous_was_out_of_range and obs.direction in {Direction.HIGH, Direction.LOW}:
            side = "above" if obs.direction == Direction.HIGH else "below"
            return f"{subject} stayed {side} range at {val}{rng}."

        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP and obs.previous_value is not None
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN and obs.previous_value is not None
        if aligned_up or aligned_down:
            verb = "rose" if aligned_up else "fell"
            side = "above" if aligned_up else "below"
            qualifier = "further " if obs.previous_was_out_of_range else ""
            return f"{subject} {verb} {qualifier}{side} range {self._prev_pair_text(obs)}{rng}."

        partial_improve = (
            obs.previous_value is not None
            and obs.previous_was_out_of_range
            and (
                (obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.DOWN)
                or (obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.UP)
            )
        )
        if partial_improve:
            side = "above" if obs.direction == Direction.HIGH else "below"
            return f"{subject} improved {self._prev_pair_text(obs)}, still {side} range{rng}."

        if obs.direction == Direction.HIGH:
            return f"{subject} {self.be_present(num)} above range at {val}{rng}."
        if obs.direction == Direction.LOW:
            return f"{subject} {self.be_present(num)} below range at {val}{rng}."
        return f"{subject} {self.be_present(num)} outside range at {val}{rng}."

    def _report_metric_token(
        self,
        obs: NormalizedObservation,
        *,
        is_urine_frame: bool,
        include_ref: bool,
        include_prev: bool,
    ) -> str:
        name = strip_urine_prefix(obs.name) if is_urine_frame else in_sentence_metric_name(obs.name)
        if obs.is_qualitative:
            if include_prev and obs.previous_value is not None:
                return f"{name} ({obs.value.lower()}, previously {obs.previous_value.lower()})"
            return f"{name} ({obs.value.lower()})"
        parts = [format_value_unit(obs.value, obs.unit)]
        if include_ref and obs.range_text:
            parts.append(format_range_lay(obs.range_text))
        if include_prev and obs.previous_value is not None and obs.previous_value != obs.value:
            prev_u = humanize_unit(obs.previous_unit) if obs.previous_unit else humanize_unit(obs.unit)
            curr_u = humanize_unit(obs.unit)
            prev_txt = (
                format_value_unit(obs.previous_value, obs.previous_unit)
                if prev_u and curr_u and prev_u != curr_u
                else format_numeric_token(obs.previous_value)
            )
            parts.append(f"previously {prev_txt}")
        return f"{name} ({', '.join(parts)})"

    def _urine_detected_phrase(self, obs: NormalizedObservation, *, include_prev: bool) -> str:
        analyte = strip_urine_prefix(obs.name)
        val_l = obs.value.lower()
        if obs.name.strip().lower() == "urine blood" and val_l == "small":
            base = "small amount of blood"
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
    ) -> str:
        if direction_word == "abnormal":
            if is_urine_frame and all(o.is_qualitative for o in obs_list):
                prevs = {o.previous_value.lower() for o in obs_list if o.previous_value is not None}
                all_have_prev = all(o.previous_value is not None for o in obs_list)
                if include_prev and all_have_prev and len(prevs) == 1:
                    shared = next(iter(prevs))
                    items = [self._urine_detected_phrase(o, include_prev=False) for o in obs_list]
                    quant = "both" if len(obs_list) == 2 else "all"
                    return f"detected {self.list_items(items)} ({quant} previously {shared})"
                items = [self._urine_detected_phrase(o, include_prev=include_prev) for o in obs_list]
                return f"detected {self.list_items(items)}"
            tokens = [
                self._report_metric_token(
                    o, is_urine_frame=is_urine_frame, include_ref=include_ref, include_prev=include_prev
                )
                for o in obs_list
            ]
            num = GrammaticalNumber.PLURAL if len(obs_list) > 1 else metric_number(obs_list[0].name)
            subj = self.list_items(tokens)
            return f"{subj} {self.be_past(num)} abnormal"

        tokens = [
            self._report_metric_token(
                o, is_urine_frame=is_urine_frame, include_ref=include_ref, include_prev=include_prev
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
        lead = self.topic_frame(cluster.cause_id, obs_all)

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
            if len(clauses) == 1 and is_urine and clauses[0].startswith("detected "):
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
                return f"{analyte} ({val_l}) {loc}"
            return urine_patient_phrase(obs.name, with_my=first_person)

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
        parts = [f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" for o in improved[:3]]
        if len(improved) > 3:
            parts.append(f"{len(improved) - 3} more")
        return f"{capitalize_first(self.list_items(parts))} returned to normal."

    def report_notable_shift_bullet(
        self,
        shifts: Sequence[NormalizedObservation],
        lay_phrase_for_solo: tuple[str, GrammaticalNumber] | None,
    ) -> str:
        if len(shifts) == 1:
            o = shifts[0]
            subject = capitalize_first(lay_phrase_for_solo[0]) if lay_phrase_for_solo else sentence_start_metric_name(o.name)
            rng = f" ({format_range_lay(o.range_text)})" if o.range_text else ""
            if o.previous_value is not None:
                return f"{subject} stayed in range, shifting {self._prev_pair_text(o)}{rng}."
            return f"{subject} stayed in range at {format_value_unit(o.value, o.unit)}{rng}."
        parts = [
            f"{in_sentence_metric_name(o.name)} ({format_numeric_token(o.previous_value)} to {format_value_unit(o.value, o.unit)})"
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
        seen = 0
        for grp in groups:
            if seen >= 5:
                break
            tag = _WINDOW_SHORT_TAG.get(grp.window.strip().lower(), grp.window.strip().lower())
            vals: list[str] = []
            for it in grp.items:
                if seen >= 5:
                    break
                tok = self._short_around_item(it)
                if tok:
                    vals.append(tok)
                    seen += 1
            if vals:
                rendered_groups.append((tag, vals))
        if not rendered_groups:
            return ""

        def _format(grps: Sequence[tuple[str, list[str]]]) -> str:
            parts = [f"{', '.join(vals)} ({tag})" if tag else ", ".join(vals) for tag, vals in grps]
            return f"Context: {'; '.join(parts)}."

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

    def visit_critical_summary(
        self,
        crit_areas: Sequence[SummaryArea],
        has_others: bool,
        *,
        has_extra_critical: bool = False,
    ) -> str:
        labels = self._area_labels(crit_areas)
        if has_extra_critical:
            area_text = ", ".join(labels) + ", and other critical areas"
        else:
            area_text = self.list_items(labels)
        tail = ", plus other areas outside range." if has_others else "."
        return f"Urgent review needed for {area_text}{tail}"

    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
    ) -> str:
        if has_extra:
            labels = self._area_labels([*shift_areas, *unret_areas])
            return f"{capitalize_first(', '.join(labels))}, and other areas need review at this visit."
        s_text = capitalize_first(self.list_items(self._area_labels(shift_areas)))
        u_text = self.list_items(self._area_labels(unret_areas))
        u_num = GrammaticalNumber.PLURAL if len(unret_areas) > 1 else self.summary_area_number(unret_areas[0])
        need_verb = "need" if u_num == GrammaticalNumber.PLURAL else "needs"
        return f"{s_text} shifted outside range; earlier {u_text} still {need_verb} follow-up."

    def visit_shifts_only_summary(self, shift_areas: Sequence[SummaryArea], has_extra: bool) -> str:
        labels = self._area_labels(shift_areas)
        if has_extra:
            return f"{capitalize_first(', '.join(labels))}, and other areas shifted outside range — review at this visit."
        return f"{capitalize_first(self.list_items(labels))} shifted outside range — review at this visit."

    def visit_unretested_only_summary(self, unret_areas: Sequence[SummaryArea], has_extra: bool) -> str:
        if has_extra:
            labels = self._area_labels(unret_areas)
            return f"Earlier {', '.join(labels)}, and other areas were outside range and haven't been rechecked."
        u_text = self.list_items(self._area_labels(unret_areas))
        u_num = GrammaticalNumber.PLURAL if len(unret_areas) > 1 else self.summary_area_number(unret_areas[0])
        be_v = self.be_past(u_num)
        have_v = "haven't" if u_num == GrammaticalNumber.PLURAL else "hasn't"
        return f"Earlier {u_text} {be_v} outside range and {have_v} been rechecked."

    def visit_hba1c_only_summary(self) -> str:
        return "Your HbA1c and home glucose averages differ — review at this visit."

    def visit_trends_only_summary(self, trends: Sequence[InRangeTrend]) -> str:
        names = [in_sentence_metric_name(t.test or "a result") for t in trends[:2]]
        return f"Your results stayed in range, though {self.list_items(names)} shifted — worth watching."

    def visit_homes_only_summary(self, homes: Sequence[HomeMetricChange]) -> str:
        names = [self._friendly_home_metric(h.metric) for h in homes[:2]]
        return f"Your labs stayed in range, while {self.list_items(names)} shifted — worth talking about."

    def visit_quiet_summary(self) -> str:
        return "Your lab results stayed steady since your last visit."

    def _visit_subject(self, obs: NormalizedObservation) -> tuple[str, GrammaticalNumber]:
        if obs.is_qualitative and obs.name.strip().lower() in _URINE_PATIENT_PHRASES:
            return (urine_patient_phrase(obs.name, with_my=True), urine_phrase_number(obs.name))
        return (f"my {in_sentence_metric_name(obs.name)}", metric_number(obs.name))

    def _visit_clause_text(
        self,
        obs: NormalizedObservation,
        *,
        with_my: bool,
        include_val: bool,
    ) -> str:
        key = obs.name.strip().lower()
        if obs.is_qualitative and key in _URINE_PATIENT_PHRASES:
            subj = urine_patient_phrase(obs.name, with_my=with_my)
            num = urine_phrase_number(obs.name)
            if not include_val:
                return f"{subj} tested abnormal"
            val_l = obs.value.lower()
            if key == "urine blood" and val_l == "small":
                loc = "in my urine" if with_my else "in urine"
                return f"a small amount of blood appeared {loc}"
            if val_l in _QUAL_QUANTITY_VALUES:
                analyte = strip_urine_prefix(obs.name)
                loc = "in my urine" if with_my else "in urine"
                return f"{val_l} {analyte} {self.be_past(num)} detected {loc}"
            return f"{subj} tested {val_l}"

        nm = in_sentence_metric_name(obs.name)
        subj = f"my {nm}" if with_my else nm
        num = metric_number(obs.name)
        if obs.is_qualitative:
            return f"{subj} tested {obs.value.lower()}" if include_val else f"{subj} tested abnormal"

        val = format_value_unit(obs.value, obs.unit)
        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
        if aligned_up:
            return f"{subj} rose to {val}" if include_val else f"{subj} rose above range"
        if aligned_down:
            return f"{subj} fell to {val}" if include_val else f"{subj} dropped below range"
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
                slot = frame_index % 3
                if slot == 0:
                    return f"{capitalize_first(base)}{prev_p} — should we check why?"
                if slot == 1:
                    return f"Could we check why {base}{prev_p}?"
                return f"Should we follow up because {base}{prev_p}?"
            subj, _ = self._visit_subject(obs)
            if obs.previous_value is not None and not compact:
                return f"{capitalize_first(subj)} changed from {obs.previous_value.lower()} to {val_l} — should we check why?"
            return f"Should we check why {subj} tested {val_l}?"

        subj, num = self._visit_subject(obs)
        val = format_value_unit(obs.value, obs.unit)

        if obs.severity == Severity.CRITICAL:
            if obs.direction not in {Direction.HIGH, Direction.LOW}:
                return f"{capitalize_first(subj)} {self.be_present(num)} critically outside range at {val} — do I need urgent follow-up?"
            dir_word = "high" if obs.direction == Direction.HIGH else "low"
            aligned = (
                (obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP)
                or (obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN)
            )
            partial = (
                (obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.DOWN)
                or (obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.UP)
            )
            if obs.previous_value is not None and not compact and aligned:
                verb = "rose" if obs.change_direction == ChangeDirection.UP else "dropped"
                if frame_index % 2 == 0:
                    return f"{capitalize_first(subj)} {verb} critically {dir_word} {self._prev_pair_text(obs)} — do I need urgent follow-up?"
                return f"How urgently should we act since {subj} {verb} critically {dir_word} {self._prev_pair_text(obs)}?"
            if obs.previous_value is not None and not compact and partial:
                return f"{capitalize_first(subj)} improved {self._prev_pair_text(obs)}, though still critically {dir_word} — how urgently should we act?"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} {self.be_present(num)} critically {dir_word} at {val} — do I need urgent follow-up?"
            return f"Do I need urgent follow-up for {subj} at {val} (critically {dir_word})?"

        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
        if aligned_up or aligned_down:
            verb = "rose" if aligned_up else "fell"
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
            return f"What could explain {subj} going {span}?" if (not compact and obs.previous_value is not None) else f"{capitalize_first(subj)} {verb} {span} — should we look into that?"

        partial_improve = (
            obs.previous_value is not None
            and obs.previous_was_out_of_range
            and (
                (obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.DOWN)
                or (obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.UP)
            )
        )
        if partial_improve and not compact:
            side = "high" if obs.direction == Direction.HIGH else "low"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} improved {self._prev_pair_text(obs)}, still {side} — should we follow up?"
            return f"Since {subj} improved {self._prev_pair_text(obs)} but is still {side}, should we keep checking it?"

        side = "above" if obs.direction == Direction.HIGH else ("below" if obs.direction == Direction.LOW else "outside")
        if obs.previous_was_out_of_range and obs.previous_value == obs.value:
            return f"{capitalize_first(subj)} stayed {side} range at {val} — should we follow up?"
        if frame_index % 2 == 0:
            return f"Could we check why {subj} {self.be_present(num)} {side} range at {val}?"
        return f"{capitalize_first(subj)} {self.be_present(num)} {side} range at {val} — should we follow up?"

    def _bucket_shift_verb(
        self,
        obs_list: Sequence[NormalizedObservation],
        direction: Direction,
    ) -> str:
        if direction == Direction.HIGH:
            if all(o.change_direction == ChangeDirection.UP for o in obs_list):
                return "rose above range"
            return "are high"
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
        def _render(include_val: bool) -> str:
            bucket_parts: list[str] = []
            has_opposite_pair = bool(cluster.high_bucket and cluster.low_bucket and not cluster.abnormal_bucket)

            if cluster.high_bucket:
                if len(cluster.high_bucket) == 1:
                    bucket_parts.append(
                        self._visit_clause_text(cluster.high_bucket[0], with_my=True, include_val=include_val)
                    )
                else:
                    items = [
                        f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})"
                        if include_val
                        else in_sentence_metric_name(o.name)
                        for o in cluster.high_bucket
                    ]
                    verb = self._bucket_shift_verb(cluster.high_bucket, Direction.HIGH)
                    bucket_parts.append(f"my {self.list_items(items)} {verb}")

            if cluster.low_bucket:
                if len(cluster.low_bucket) == 1:
                    keep_my = (not bucket_parts) or has_opposite_pair
                    bucket_parts.append(
                        self._visit_clause_text(cluster.low_bucket[0], with_my=keep_my, include_val=include_val)
                    )
                else:
                    items = [
                        f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})"
                        if include_val
                        else in_sentence_metric_name(o.name)
                        for o in cluster.low_bucket
                    ]
                    prefix = "my " if (not bucket_parts or has_opposite_pair) else ""
                    verb = self._bucket_shift_verb(cluster.low_bucket, Direction.LOW)
                    bucket_parts.append(f"{prefix}{self.list_items(items)} {verb}")

            if cluster.abnormal_bucket:
                if len(cluster.abnormal_bucket) == 1:
                    bucket_parts.append(
                        self._visit_clause_text(
                            cluster.abnormal_bucket[0], with_my=(not bucket_parts), include_val=include_val
                        )
                    )
                else:
                    if all(o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES for o in cluster.abnormal_bucket):
                        items = [
                            self._compact_overflow_obs_token(
                                o, include_dir=False, include_val=include_val, first_person=True
                            )
                            for o in cluster.abnormal_bucket
                        ]
                        bucket_parts.append(f"urine tests detected {self.list_items(items)}")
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
                        bucket_parts.append(f"{prefix}{self.list_items(items)} tested abnormal")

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
            return f"Should we recheck my {side} {in_sentence_metric_name(obs.name)} ({val})?"
        return f"Could we repeat {subj}, which {self.be_past(num)} {flag_txt}?"

    def visit_multi_unretested_question(
        self,
        obs_list: Sequence[NormalizedObservation],
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        is_critical = any(o.severity == Severity.CRITICAL for o in obs_list)
        items = [
            self._compact_overflow_obs_token(
                o, include_dir=False, include_val=(not compact), first_person=True
            )
            if (o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES)
            else (
                f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})"
                if not compact
                else in_sentence_metric_name(o.name)
            )
            for o in obs_list
        ]
        all_urine_qual = all(
            o.is_qualitative and o.name.strip().lower() in _URINE_PATIENT_PHRASES for o in obs_list
        )
        prefix = "" if all_urine_qual else "my "
        dirs = {o.direction for o in obs_list}
        if is_critical:
            return f"{capitalize_first(prefix + self.list_items(items))} were critically flagged — should we recheck them right away?"
        if all_urine_qual:
            return f"Should we recheck {self.list_items(items)}?"
        if len(dirs) == 1 and Direction.HIGH in dirs:
            adj = "high "
        elif len(dirs) == 1 and Direction.LOW in dirs:
            adj = "low "
        else:
            adj = ""
        if frame_index % 2 == 0:
            return f"Should we recheck my {adj}{self.list_items(items)}?"
        return f"Could we repeat my {adj}{self.list_items(items)}?"

    def visit_overflow_question(
        self,
        overflow: OverflowPlan,
        *,
        max_words: int = 26,
    ) -> str:
        prefix = "Also urgently review" if overflow.severity == Severity.CRITICAL else "Also review"
        shifts = overflow.shift_observations
        unret = overflow.unretested_observations
        line = ""
        for inc_dir, inc_val in ((True, True), (True, False), (False, False)):
            parts: list[str] = []
            if shifts:
                shift_tokens = [
                    self._compact_overflow_obs_token(
                        o, include_dir=inc_dir, include_val=inc_val, first_person=True
                    )
                    for o in shifts
                ]
                parts.append(self.list_items(shift_tokens))
            if unret:
                unret_tokens = [
                    self._compact_overflow_obs_token(
                        o, include_dir=inc_dir, include_val=inc_val, first_person=True
                    )
                    for o in unret
                ]
                parts.append(f"earlier {self.list_items(unret_tokens)}")
            line = f"{prefix} {'; '.join(parts)}?"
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
        if eag and not compact:
            return (
                f"My HbA1c of {pct}% points to an average glucose around {eag} {unit}, "
                f"while my 90-day home average is {home} {unit} — why might they differ?"
            )
        return f"My HbA1c of {pct}% and 90-day home glucose average of {home} {unit} differ — why might that be?"

    def _trend_span(self, t: InRangeTrend, *, with_from: bool = True) -> str:
        pts = t.points
        unit = humanize_unit(t.unit)
        if len(pts) >= 2 and pts[0].value and pts[-1].value:
            span = f"{format_numeric_token(pts[0].value)} to {format_value_unit(pts[-1].value, unit)}"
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
            nm = in_sentence_metric_name(t.test)
            d = t.direction.strip()
            verb = f"moved {d}" if d else "shifted"
            sp = "" if compact else self._trend_span(t, with_from=True)
            clauses = [c for c in (f"{nm} {verb}", sp, "while still in range") if c]
            body = " ".join(clauses)
            if frame_index % 2 == 0:
                return f"My {body} — is that trend worth watching?"
            rel_clauses = [c for c in (verb, sp, "while still in range") if c]
            return f"Could we talk about my {nm}, which {' '.join(rel_clauses)}?"

        dirs = {t.direction.strip() for t in trends[:2]}
        if len(dirs) == 1:
            d = next(iter(dirs))
            verb = f"moved {d}" if d else "shifted"
            parts = []
            for t in trends[:2]:
                nm = in_sentence_metric_name(t.test)
                sp = "" if compact else self._trend_span(t, with_from=False)
                parts.append(f"{nm} {sp}".strip())
            return f"My {self.list_items(parts)} {verb} while still in range — is either trend worth watching?"

        # Opposite directions: always include explicit verbs for each metric.
        if not compact:
            parts = []
            for t in trends[:2]:
                nm = in_sentence_metric_name(t.test)
                d = t.direction.strip()
                verb = f"moved {d}" if d else "shifted"
                sp = self._trend_span(t, with_from=False)
                parts.append(f"my {nm} {verb} {sp}".strip())
            candidate = f"{capitalize_first(self.list_items(parts))} while still in range — is either trend worth watching?"
            if len(candidate.split()) <= 26:
                return candidate
            compact_parts = []
            for t in trends[:2]:
                nm = in_sentence_metric_name(t.test)
                d = t.direction.strip()
                verb = "rose" if d == "up" else ("dropped" if d == "down" else "shifted")
                sp = self._trend_span(t, with_from=False)
                compact_parts.append(f"{nm} {verb} {sp}".strip())
            short = f"My {self.list_items(compact_parts)} in range — should we watch either?"
            if len(short.split()) <= 26:
                return short

        verb_parts = []
        for t in trends[:2]:
            nm = in_sentence_metric_name(t.test)
            d = t.direction.strip()
            verb = "rose" if d == "up" else ("dropped" if d == "down" else "shifted")
            verb_parts.append(f"{nm} {verb}")
        return f"My {self.list_items(verb_parts)} in range — should we watch either?"

    def _friendly_home_metric(self, raw_metric: str) -> str:
        ml = raw_metric.strip().lower()
        if "step" in ml:
            return "daily steps"
        if "exercise" in ml:
            return "daily exercise"
        if "sleep" in ml:
            return "sleep"
        return in_sentence_metric_name(raw_metric)

    def _home_verb(self, raw_metric: str, prev_avg: str, curr_avg: str) -> str:
        ml = raw_metric.strip().lower()
        use_inc_dec = any(k in ml for k in ("sleep", "exercise", "step"))
        mp = _NUM_RE.search(prev_avg.replace(",", ""))
        mc = _NUM_RE.search(curr_avg.replace(",", ""))
        if mp and mc:
            pv = float(mp.group(0).replace(",", ""))
            cv = float(mc.group(0).replace(",", ""))
            if cv > pv:
                return "increased" if use_inc_dec else "rose"
            if cv < pv:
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
            raw_m = h.metric
            m = self._friendly_home_metric(raw_m)
            verb = self._home_verb(raw_m, h.previous_average, h.current_average)
            span = "" if compact else f" from {self._home_val_span(raw_m, h.previous_average, h.current_average, h.unit)}"
            if h.polarity == HomeMetricPolarity.BENIGN_IMPROVEMENT and not has_actionable:
                return f"My {m} {verb}{span} — does that look good?"
            slot = frame_index % 3
            if slot == 0:
                return f"My {m} {verb}{span} — should we talk about that?"
            if slot == 1:
                return f"Could we talk about my {m}, which {verb}{span}?"
            return f"My {m} {verb}{span} — is that worth discussing?"

        parts = []
        for h in homes[:2]:
            raw_m = h.metric
            m = self._friendly_home_metric(raw_m)
            verb = self._home_verb(raw_m, h.previous_average, h.current_average)
            if compact:
                parts.append(f"{m} {verb}")
            else:
                span = self._home_val_span(raw_m, h.previous_average, h.current_average, h.unit)
                parts.append(f"{m} {verb} ({span})")
        if frame_index % 2 == 0:
            return f"My {self.list_items(parts)} — should we talk about those?"
        return f"Could we review why my {self.list_items(parts)}?"

    def visit_between_visits_question(
        self,
        items: Sequence[BetweenVisitMetric],
        *,
        compact: bool = False,
    ) -> str:
        parts = []
        for it in items[:2]:
            raw_m = it.metric.strip()
            ml = raw_m.lower()
            m = self._friendly_home_metric(raw_m)
            raw_u = it.unit
            u = "" if ("step" in ml and raw_u.strip().lower() == "steps") else raw_u
            if compact:
                parts.append(m)
            else:
                avg = format_value_unit(it.average, u)
                parts.append(f"{m} averaged {avg}")
        if compact:
            return f"Between visits, how do my {self.list_items(parts)} look?"
        return f"Between visits, {self.list_items(parts)} — does that look on track?"

    def visit_gap_question(
        self,
        gap: TrackingGap,
        *,
        compact: bool = False,
    ) -> str:
        raw_m = gap.metric
        m = in_sentence_metric_name(raw_m)
        pron = self.pronoun_obj(metric_number(raw_m))
        last = gap.last_reading.strip()
        if last and not compact:
            return f"I haven't logged {m} since {last} — should I track {pron} again?"
        return f"I haven't logged {m} recently — should I track {pron} again?"

    def visit_routine_question(self) -> str:
        return "Are there any routine checks to keep in mind before the next visit?"


ENGLISH_STRINGS = EnglishNarrativeStrings()
