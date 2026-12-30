"""ARB-friendly NarrativeStrings protocol & concise English implementation.

Adopts B1 (pre-nominal REG, microcopy compression, syntactic aggregation),
B2 (clean metric-first context), and B3 (Gricean compact range pruning).
Pure stdlib — 1:1 blueprint for Dart `ExplanationStrings` / `app_en.arb`.
"""

from __future__ import annotations

import re
from typing import Any, Protocol, Sequence

from narrative.nlg.schema import (
    AroundContextItem,
    BetweenVisitMetric,
    ChangeDirection,
    Direction,
    GrammaticalNumber,
    Hba1cDiscordance,
    HomeMetricChange,
    HomeMetricPolarity,
    InRangeTrend,
    NormalizedObservation,
    Severity,
    SummaryArea,
    TrackingGap,
)

_PLAIN_CAPITALIZED_WORD_RE = re.compile(r"^[A-Z][a-z]+$")
_INT_STR_RE = re.compile(r"^\d{4,}$")
_NUM_RE = re.compile(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?")
_NUM_PART = r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?"
# Supports ASCII and Dart MetricDisplayFormatter Unicode ranges (with optional trailing unit).
_RANGE_PAIR_RE = re.compile(rf"^\s*({_NUM_PART})\s*(?:[-–]|to)\s*({_NUM_PART})(?:\s+.*)?$", re.IGNORECASE)
_RANGE_UPPER_RE = re.compile(rf"^\s*(?:<|<=|≤)\s*({_NUM_PART})(?:\s+.*)?$")
_RANGE_LOWER_RE = re.compile(rf"^\s*(?:>|>=|≥)\s*({_NUM_PART})(?:\s+.*)?$")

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
}

_URINE_PLURAL_KEYS = frozenset({"urine ketones", "urine nitrite", "urine nitrites"})

_WINDOW_SHORT_TAG: dict[str, str] = {
    "7 days before": "prior 7d",
    "average over the 7 days before": "prior 7d",
    "total over the 7 days before": "prior 7d",
    "30 days before": "prior 30d",
    "average over the 30 days before": "prior 30d",
    "nearest within 7 days": "within 7d",
    "nearest reading within 7 days": "within 7d",
    "nearest reading within 30 days": "within 30d",
    "latest height and nearest weight": "nearest",
    "at draw date": "draw day",
    "since the latest period start": "draw day",
}

_TOPIC_FRAMES_STANDARD = ("{domain}:", "For {domain},", "In {domain},")
_TOPIC_FRAMES_URINE = ("In urine tests:", "Urine tests:")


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
    """Format ASCII & Dart Unicode ranges cleanly without trailing unit duplication."""
    r = range_text.strip()
    if not r:
        return ""
    m = _RANGE_UPPER_RE.match(r)
    if m:
        return f"normal <{m.group(1)}"
    m = _RANGE_LOWER_RE.match(r)
    if m:
        return f"normal >{m.group(1)}"
    m = _RANGE_PAIR_RE.match(r)
    if m:
        return f"normal {m.group(1)}–{m.group(2)}"
    return f"normal {r}"


def metric_number(name: str) -> GrammaticalNumber:
    return GrammaticalNumber.PLURAL if name.strip().lower() in _PLURAL_METRIC_NAMES else GrammaticalNumber.SINGULAR


def in_sentence_metric_name(name: str) -> str:
    return " ".join(
        w.lower() if _PLAIN_CAPITALIZED_WORD_RE.match(w) else w
        for w in name.strip().split()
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
    def topic_frame(self, domain_label: str, index: int, *, is_urine: bool = False) -> str: ...

    # Report summary methods
    def report_empty_summary(self) -> str: ...
    def report_unknown_only_summary(self) -> str: ...
    def report_normal_with_unknown_summary(self, normal_count: int, unknown_count: int) -> str: ...
    def report_non_actionable_only_summary(self, count: int) -> str: ...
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
    def report_around_bullet(self, window: str, items: Sequence[AroundContextItem]) -> str: ...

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
    def visit_merged_overflow_question(
        self,
        names: Sequence[str],
        *,
        all_shifts: bool,
        has_critical: bool,
    ) -> str: ...
    def visit_hba1c_question(self, hba1c: Hba1cDiscordance) -> str: ...
    def visit_trends_question(self, trends: Sequence[InRangeTrend]) -> str: ...
    def visit_homes_question(self, homes: Sequence[HomeMetricChange], *, has_actionable: bool) -> str: ...
    def visit_between_visits_question(self, items: Sequence[BetweenVisitMetric]) -> str: ...
    def visit_gap_question(self, gap: TrackingGap) -> str: ...
    def visit_routine_question(self) -> str: ...


class EnglishNarrativeStrings:
    """Concise, ARB-friendly English realization strings."""

    def list_items(self, items: Sequence[str], *, conjunction: str = "and") -> str:
        if not items:
            return ""
        if len(items) == 1:
            return items[0]
        return ", ".join(items[:-1]) + f" {conjunction} {items[-1]}"

    def _area_labels(self, areas: Sequence[SummaryArea]) -> list[str]:
        return [a.label for a in areas]

    def be_present(self, number: GrammaticalNumber) -> str:
        return "are" if number == GrammaticalNumber.PLURAL else "is"

    def be_past(self, number: GrammaticalNumber) -> str:
        return "were" if number == GrammaticalNumber.PLURAL else "was"

    def pronoun_obj(self, number: GrammaticalNumber) -> str:
        return "them" if number == GrammaticalNumber.PLURAL else "it"

    def topic_frame(self, domain_label: str, index: int, *, is_urine: bool = False) -> str:
        if is_urine:
            return _TOPIC_FRAMES_URINE[index % len(_TOPIC_FRAMES_URINE)]
        return capitalize_first(_TOPIC_FRAMES_STANDARD[index % len(_TOPIC_FRAMES_STANDARD)].format(domain=domain_label))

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
        flag = "a non-urgent flag" if count == 1 else "non-urgent flags"
        return f"No results of concern were flagged, with {flag} noted below."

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
            area_text = ", ".join(labels) + " and other areas"
            verb = self.be_present(GrammaticalNumber.PLURAL)
        else:
            area_text = self.list_items(labels)
            verb = self.be_present(GrammaticalNumber.PLURAL if len(areas) > 1 else areas[0].number)
        if direction == Direction.LOW:
            crit_phrase = "critically low"
        elif direction == Direction.HIGH:
            crit_phrase = "critically high"
        else:
            crit_phrase = "critically outside range"
        tail = ""
        if extra_outside_count == 1:
            tail = ", with another flagged area below"
        elif extra_outside_count > 1:
            tail = ", with other flagged areas below"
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
            area_text = ", ".join(labels) + " and other areas"
            verb_num = GrammaticalNumber.PLURAL
        else:
            area_text = self.list_items(labels)
            verb_num = GrammaticalNumber.PLURAL if len(areas) > 1 else areas[0].number
        if qualitative_only:
            return f"{capitalize_first(area_text)} {self.be_past(verb_num)} flagged — review with your doctor."
        return f"{capitalize_first(area_text)} {self.be_present(verb_num)} outside range — review with your doctor."

    def report_improved_summary(self, improved_count: int, total_count: int) -> str:
        if total_count == 1:
            return "A previously flagged marker returned to normal."
        if improved_count == 1:
            return f"A previously flagged marker returned to normal; all {total_count} results are in range."
        return f"Previously flagged markers returned to normal; all {total_count} results are in range."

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
            return f"{prefix}, though {', '.join(names)} and other results shifted close to a range limit."
        return f"{prefix}, though {self.list_items(names)} shifted close to a range limit."

    def report_all_normal_summary(self, total_count: int, *, has_prior: bool) -> str:
        if total_count == 1:
            return "Your result remained within range." if has_prior else "Your result is within range."
        verb = "remained" if has_prior else "are"
        return f"All {total_count} results {verb} within range."

    def report_no_flags_bullet(self) -> str:
        return "No abnormal markers were flagged."

    def report_non_actionable_bullet(self, obs: NormalizedObservation) -> str:
        name = sentence_start_metric_name(obs.name)
        val = format_value_unit(obs.value, obs.unit)
        rng = f" ({format_range_lay(obs.range_text)})" if obs.range_text else ""
        verb = self.be_present(metric_number(obs.name))
        name_l = obs.name.lower()
        is_hdl = (
            obs.canonical_code == "2085-9"
            or (not obs.canonical_code and "hdl" in name_l and "non-hdl" not in name_l and "non hdl" not in name_l)
        )
        if is_hdl and obs.direction == Direction.HIGH:
            return f"Protective {in_sentence_metric_name(obs.name)} {verb} above range at {val}{rng}, generally favorable."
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
        prev_part = f" (prev {obs.previous_value.lower()})" if obs.previous_value is not None else ""
        if key == "urine blood" and val_l == "small":
            return f"A small amount of blood appeared in urine{prev_part}."
        if key in _URINE_PATIENT_PHRASES:
            analyte = strip_urine_prefix(obs.name)
            verb = "were" if key in _URINE_PLURAL_KEYS else "was"
            if val_l in {"trace", "positive", "moderate", "large", "small"}:
                if obs.previous_value is not None and obs.previous_value.lower() in {"negative", "absent"}:
                    return f"{capitalize_first(val_l)} {analyte} appeared in urine (prev {obs.previous_value.lower()})."
                return f"{capitalize_first(val_l)} {analyte} {verb} detected in urine{prev_part}."
        name = sentence_start_metric_name(obs.name)
        num = metric_number(obs.name)
        if obs.previous_value is not None:
            return f"{name} changed from {obs.previous_value.lower()} to {val_l}."
        return f"{name} {self.be_past(num)} flagged {val_l}."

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
                prev_p = f" (prev {obs.previous_value.lower()})" if obs.previous_value is not None else ""
                return f"{name} {self.be_present(num)} critically flagged {obs.value.lower()}{prev_p}."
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
            # Handle unmapped ABNORMAL critical safely (never default to "critically low").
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
            return f"BP {value}"
        if "step" in ll:
            return f"steps {value}"
        if "resting heart" in ll:
            return f"RHR {value}"
        if "heart rate" in ll:
            return f"HR {value}"
        if "exercise" in ll:
            return f"exercise {value}"
        if "weight" in ll:
            return f"weight {value}"
        if "cycle day" in ll:
            day_val = re.sub(r"^day\s+", "", value, flags=re.IGNORECASE).strip()
            return f"cycle day {day_val}"
        return f"{ll} {value}"

    def report_around_bullet(self, window: str, items: Sequence[AroundContextItem]) -> str:
        grouped: dict[str, list[str]] = {}
        for it in items[:5]:
            tok = self._short_around_item(it)
            if not tok:
                continue
            win = (window or it.window).strip().lower()
            tag = _WINDOW_SHORT_TAG.get(win, win)
            grouped.setdefault(tag, []).append(tok)
        if not grouped:
            return ""
        parts = [
            f"{', '.join(vals)} ({tag})" if tag else ", ".join(vals)
            for tag, vals in grouped.items()
        ]
        return f"Context: {'; '.join(parts)}."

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
            area_text = ", ".join(labels) + " and other critical areas"
        else:
            area_text = self.list_items(labels)
        tail = ", plus other flagged areas." if has_others else "."
        return f"Urgent review needed for {area_text}{tail}"

    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
    ) -> str:
        if has_extra:
            labels = self._area_labels([*shift_areas, *unret_areas])
            return f"{capitalize_first(', '.join(labels))} and other areas need review at this visit."
        s_text = capitalize_first(self.list_items(self._area_labels(shift_areas)))
        u_text = self.list_items(self._area_labels(unret_areas))
        u_num = GrammaticalNumber.PLURAL if len(unret_areas) > 1 else unret_areas[0].number
        need_verb = "need" if u_num == GrammaticalNumber.PLURAL else "needs"
        return f"{s_text} shifted outside range; earlier {u_text} still {need_verb} follow-up."

    def visit_shifts_only_summary(self, shift_areas: Sequence[SummaryArea], has_extra: bool) -> str:
        labels = self._area_labels(shift_areas)
        if has_extra:
            return f"{capitalize_first(', '.join(labels))} and other areas shifted outside range — review at this visit."
        return f"{capitalize_first(self.list_items(labels))} shifted outside range — review at this visit."

    def visit_unretested_only_summary(self, unret_areas: Sequence[SummaryArea], has_extra: bool) -> str:
        if has_extra:
            labels = self._area_labels(unret_areas)
            return f"Earlier {', '.join(labels)} and other areas were flagged and haven't been rechecked."
        u_text = self.list_items(self._area_labels(unret_areas))
        u_num = GrammaticalNumber.PLURAL if len(unret_areas) > 1 else unret_areas[0].number
        be_v = self.be_past(u_num)
        have_v = "haven't" if u_num == GrammaticalNumber.PLURAL else "hasn't"
        return f"Earlier {u_text} {be_v} flagged and {have_v} been rechecked."

    def visit_hba1c_only_summary(self) -> str:
        return "Your HbA1c and home glucose averages differ — review at this visit."

    def visit_trends_only_summary(self, trends: Sequence[InRangeTrend]) -> str:
        names = [in_sentence_metric_name(t.test or "a marker") for t in trends[:2]]
        return f"Your results stayed in range, though {self.list_items(names)} drifted — worth watching."

    def visit_homes_only_summary(self, homes: Sequence[HomeMetricChange]) -> str:
        names = [self._friendly_home_metric(h.metric) for h in homes[:2]]
        return f"Your labs stayed in range, while {self.list_items(names)} shifted — worth discussing."

    def visit_quiet_summary(self) -> str:
        return "Your lab results stayed steady since your last visit."

    def _visit_subject(self, obs: NormalizedObservation) -> tuple[str, GrammaticalNumber]:
        if obs.is_qualitative and obs.name.strip().lower() in _URINE_PATIENT_PHRASES:
            return (urine_patient_phrase(obs.name, with_my=True), urine_phrase_number(obs.name))
        return (f"my {in_sentence_metric_name(obs.name)}", metric_number(obs.name))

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
                if key == "urine blood" and val_l == "small":
                    base = "A small amount of blood showed up in my urine"
                else:
                    base = f"{capitalize_first(val_l)} {analyte} showed up in my urine"
                prev_p = f" (prev {obs.previous_value.lower()})" if (obs.previous_value and not compact) else ""
                tail = "— is this a concern?" if frame_index % 2 == 0 else "— should we check why?"
                return f"{base}{prev_p} {tail}"
            subj, num = self._visit_subject(obs)
            if obs.previous_value is not None and not compact:
                return f"{capitalize_first(subj)} changed from {obs.previous_value.lower()} to {val_l} — is this a concern?"
            return f"{capitalize_first(subj)} {self.be_past(num)} flagged {val_l} — should we check why?"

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
                return f"{capitalize_first(subj)} {verb} critically {dir_word} {self._prev_pair_text(obs)} — do I need urgent follow-up?"
            if obs.previous_value is not None and not compact and partial:
                return f"{capitalize_first(subj)} improved {self._prev_pair_text(obs)}, though still critically {dir_word} — how urgently should we act?"
            return f"{capitalize_first(subj)} {self.be_present(num)} critically {dir_word} at {val} — do I need urgent follow-up?"

        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
        if aligned_up or aligned_down:
            verb = "rose" if aligned_up else "fell"
            span = (
                self._prev_pair_text(obs)
                if (not compact and obs.previous_value is not None)
                else f"to {val}"
            )
            tail = "— should we follow up?" if frame_index % 2 == 0 else "— is this a concern?"
            return f"{capitalize_first(subj)} {verb} {span} {tail}"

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
            return f"{capitalize_first(subj)} improved {self._prev_pair_text(obs)}, still {side} — should we follow up?"

        side = "above" if obs.direction == Direction.HIGH else ("below" if obs.direction == Direction.LOW else "outside")
        if obs.previous_was_out_of_range and obs.previous_value == obs.value:
            return f"{capitalize_first(subj)} stayed {side} range at {val} — should we follow up?"
        return f"{capitalize_first(subj)} {self.be_present(num)} {side} range at {val} — is this a concern?"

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

        if obs.is_qualitative:
            flag_txt = f"flagged {obs.value.lower()}"
        elif obs.direction == Direction.HIGH:
            flag_txt = f"high at {val}"
        elif obs.direction == Direction.LOW:
            flag_txt = f"low at {val}"
        else:
            flag_txt = f"outside range at {val}"

        if obs.severity == Severity.CRITICAL:
            crit_txt = f"critically {flag_txt}" if obs.direction in {Direction.HIGH, Direction.LOW} else f"critically {flag_txt}"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} {self.be_past(num)} {crit_txt}{date_part} — should we recheck {pron} right away?"
            return f"Do we need to repeat {subj} right away since {pron_subj} {self.be_past(num)} {crit_txt}{date_part}?"

        if frame_index % 2 == 0:
            if obs.is_qualitative:
                return f"{capitalize_first(subj)} {self.be_past(num)} {flag_txt} — should we recheck {pron}?"
            side = "high" if obs.direction == Direction.HIGH else ("low" if obs.direction == Direction.LOW else "flagged")
            return f"Should we recheck my {side} {in_sentence_metric_name(obs.name)} ({val})?"
        return f"{capitalize_first(subj)} {self.be_past(num)} {flag_txt} — should we recheck {pron}?"

    def visit_multi_unretested_question(
        self,
        obs_list: Sequence[NormalizedObservation],
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        is_critical = any(o.severity == Severity.CRITICAL for o in obs_list)
        items = [
            f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" if not compact else in_sentence_metric_name(o.name)
            for o in obs_list
        ]
        dirs = {o.direction for o in obs_list}
        if is_critical:
            return f"My {self.list_items(items)} were critically flagged — should we recheck them right away?"
        if len(dirs) == 1 and Direction.HIGH in dirs:
            adj = "high "
        elif len(dirs) == 1 and Direction.LOW in dirs:
            adj = "low "
        else:
            adj = ""
        if frame_index % 2 == 0:
            return f"Should we recheck my {adj}{self.list_items(items)}?"
        return f"Should we repeat my {adj}{self.list_items(items)}?"

    def visit_merged_overflow_question(
        self,
        names: Sequence[str],
        *,
        all_shifts: bool,
        has_critical: bool,
    ) -> str:
        joined = self.list_items(names)
        if has_critical:
            return f"Should we also urgently review my {joined}?"
        suffix = "changes" if all_shifts else "results"
        text = f"Should we also review my {joined} {suffix}?"
        if len(text.split()) > 26:
            return f"Should we also review {joined}?"
        return text

    def visit_hba1c_question(self, hba1c: Hba1cDiscordance) -> str:
        pct = hba1c.hba1c_percent.strip()
        eag = hba1c.estimated_average_glucose.strip()
        home = hba1c.home_average_glucose.strip()
        unit = humanize_unit(hba1c.glucose_unit or "mg/dL")
        eag_part = f" (est. avg {eag} {unit})" if eag else ""
        return f"My HbA1c is {pct}%{eag_part} vs 90-day home glucose {home} {unit} — why might they differ?"

    def visit_trends_question(self, trends: Sequence[InRangeTrend]) -> str:
        def _t_span(t: InRangeTrend) -> str:
            pts = t.points
            unit = humanize_unit(t.unit)
            if len(pts) >= 2 and pts[0].value and pts[-1].value:
                return f"from {format_numeric_token(pts[0].value)} to {format_value_unit(pts[-1].value, unit)}"
            return ""

        if len(trends) == 1:
            t = trends[0]
            nm = in_sentence_metric_name(t.test)
            d = t.direction.strip()
            sp = _t_span(t)
            return f"My {nm} drifted {d} {sp} in range — worth watching?".replace("  ", " ")

        dirs = {t.direction.strip() for t in trends}
        if len(dirs) == 1:
            d = next(iter(dirs))
            parts = []
            for t in trends[:2]:
                nm = in_sentence_metric_name(t.test)
                pts = t.points
                unit = humanize_unit(t.unit)
                if len(pts) >= 2 and pts[0].value and pts[-1].value:
                    parts.append(f"{nm} ({format_numeric_token(pts[0].value)} to {format_value_unit(pts[-1].value, unit)})")
                else:
                    parts.append(nm)
            return f"My {self.list_items(parts)} drifted {d} in range — worth watching?"

        parts = []
        for t in trends[:2]:
            nm = in_sentence_metric_name(t.test)
            d = t.direction.strip()
            sp = _t_span(t)
            parts.append(f"{nm} {d} {sp}".strip())
        return f"Within range, my {self.list_items(parts)} — worth watching?"

    def _friendly_home_metric(self, raw_metric: str) -> str:
        ml = raw_metric.strip().lower()
        if "step" in ml:
            return "daily steps"
        if "exercise" in ml:
            return "daily exercise"
        if "sleep" in ml:
            return "sleep"
        return in_sentence_metric_name(raw_metric)

    def _home_verb(self, prev_avg: str, curr_avg: str) -> str:
        mp = _NUM_RE.search(prev_avg.replace(",", ""))
        mc = _NUM_RE.search(curr_avg.replace(",", ""))
        if mp and mc:
            pv = float(mp.group(0).replace(",", ""))
            cv = float(mc.group(0).replace(",", ""))
            if cv > pv:
                return "rose"
            if cv < pv:
                return "dropped"
        return "shifted"

    def _home_val_span(self, raw_metric: str, prev_avg: str, curr_avg: str, unit: str) -> str:
        u = "" if ("step" in raw_metric.lower() and unit.strip().lower() == "steps") else unit
        return f"{format_numeric_token(prev_avg)} to {format_value_unit(curr_avg, u)}"

    def visit_homes_question(self, homes: Sequence[HomeMetricChange], *, has_actionable: bool) -> str:
        if len(homes) == 1:
            h = homes[0]
            raw_m = h.metric
            m = self._friendly_home_metric(raw_m)
            verb = self._home_verb(h.previous_average, h.current_average)
            span = self._home_val_span(raw_m, h.previous_average, h.current_average, h.unit)
            tail = (
                "— does that look good?"
                if (h.polarity == HomeMetricPolarity.BENIGN_IMPROVEMENT and not has_actionable)
                else "— worth discussing?"
            )
            return f"My {m} {verb} from {span} {tail}"

        parts = []
        for h in homes[:2]:
            raw_m = h.metric
            m = self._friendly_home_metric(raw_m)
            verb = self._home_verb(h.previous_average, h.current_average)
            span = self._home_val_span(raw_m, h.previous_average, h.current_average, h.unit)
            parts.append(f"{m} {verb} ({span})")
        return f"My {self.list_items(parts)} — worth discussing?"

    def visit_between_visits_question(self, items: Sequence[BetweenVisitMetric]) -> str:
        parts = []
        for it in items[:2]:
            raw_m = it.metric.strip()
            ml = raw_m.lower()
            if "exercise" in ml:
                m = "daily exercise"
            elif "sleep" in ml:
                m = "sleep"
            elif "step" in ml:
                m = "daily steps"
            else:
                m = in_sentence_metric_name(raw_m)
            raw_u = it.unit
            u = "" if ("step" in ml and raw_u.strip().lower() == "steps") else raw_u
            avg = format_value_unit(it.average, u)
            parts.append(f"{m} averaged {avg}")
        return f"Between visits, {self.list_items(parts)} — does that look on track?"

    def visit_gap_question(self, gap: TrackingGap) -> str:
        raw_m = gap.metric
        m = in_sentence_metric_name(raw_m)
        pron = self.pronoun_obj(metric_number(raw_m))
        last = gap.last_reading.strip()
        if last:
            return f"I haven't logged {m} since {last} — should I track {pron} again?"
        return f"I haven't logged {m} recently — should I track {pron} again?"

    def visit_routine_question(self) -> str:
        return "Are there any routine checks to keep in mind before the next visit?"


ENGLISH_STRINGS = EnglishNarrativeStrings()
