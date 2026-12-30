"""Dart-portable NarrativeStrings protocol and English implementation.

1:1 blueprint for extending `lib/core/l10n/explanation_strings.dart` (backed by
`app_en.arb`) with zero `pyrealb` or Flutter dependencies.
"""

from __future__ import annotations

import re
from typing import Any, Protocol, Sequence

from narrative.nlg.schema import (
    ChangeDirection,
    Direction,
    GrammaticalNumber,
    NormalizedObservation,
    Severity,
    SummaryArea,
)

_PLAIN_CAPITALIZED_WORD_RE = re.compile(r"^[A-Z][a-z]+$")
_INT_STR_RE = re.compile(r"^\d{4,}$")
_NUM_RE = re.compile(r"[-+]?\d+(?:,\d{3})*(?:\.\d+)?")
_RANGE_PAIR_RE = re.compile(r"^\s*([-+]?\d+(?:\.\d+)?)\s*[-–]\s*([-+]?\d+(?:\.\d+)?)\s*$")
_RANGE_UPPER_RE = re.compile(r"^\s*(?:<|<=|≤)\s*([-+]?\d+(?:\.\d+)?)\s*$")
_RANGE_LOWER_RE = re.compile(r"^\s*(?:>|>=|≥)\s*([-+]?\d+(?:\.\d+)?)\s*$")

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

_AROUND_WINDOWS: dict[str, tuple[str, str]] = {
    "7 days before": ("Over the 7 days before the draw", "over the 7 days before"),
    "30 days before": ("Over the 30 days before the draw", "over the 30 days before"),
    "nearest within 7 days": ("Within 7 days of the draw", "within 7 days of the draw"),
    "at draw date": ("On the draw date", "on the draw date"),
}

_AROUND_WINDOWS_COMPACT: dict[str, tuple[str, str]] = {
    "7 days before": ("Prior 7d", "prior 7d"),
    "30 days before": ("Prior 30d", "prior 30d"),
    "nearest within 7 days": ("Within 7d", "within 7d"),
    "at draw date": ("Draw day", "draw day"),
}


def _short_around_clause(item: dict[str, Any]) -> str:
    label = str(item.get("label", "")).strip()
    value = str(item.get("value", "")).strip()
    ll = label.lower()
    if ll == "average sleep":
        return f"sleep {value}"
    if ll == "average blood pressure":
        return f"BP {value}"
    if ll == "average daily steps":
        return f"steps {value}"
    if ll == "resting heart rate":
        return f"RHR {value}"
    if ll == "exercise minutes":
        return f"exercise {value}"
    if ll == "weight":
        return f"weight {value}"
    if ll == "cycle day":
        day_val = re.sub(r"^day\s+", "", value, flags=re.IGNORECASE).strip()
        return f"cycle day {day_val}"
    return f"{ll} {value}"


_TOPIC_FRAMES_STANDARD = ("For {domain}", "In {domain}", "Across {domain}")
_TOPIC_FRAMES_URINE = ("In urine testing", "On urine testing")


def humanize_unit(unit: str) -> str:
    """Shorten raw UCUM spellings for laypeople and doctor-facing questions."""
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
    """Add thousands commas to 4+ digit integers (e.g. step counts)."""
    v = value.strip()
    if _INT_STR_RE.match(v):
        return f"{int(v):,}"
    return v


def format_value_unit(value: str, unit: str) -> str:
    """Format value and humanized unit with no space before `%`."""
    v = format_numeric_token(value)
    u = humanize_unit(unit)
    if not u:
        return v
    if u == "%":
        return f"{v}%"
    return f"{v} {u}"


def format_range_lay(range_text: str) -> str:
    """Render reference ranges in plain English (e.g. `<99` -> `normal under 99`)."""
    r = range_text.strip()
    if not r:
        return ""
    m = _RANGE_UPPER_RE.match(r)
    if m:
        return f"normal under {m.group(1)}"
    m = _RANGE_LOWER_RE.match(r)
    if m:
        return f"normal over {m.group(1)}"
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
    def list_areas(self, areas: Sequence[SummaryArea]) -> str: ...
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
    ) -> str: ...
    def report_outside_summary(
        self,
        areas: Sequence[SummaryArea],
        *,
        qualitative_only: bool,
        has_extra_areas: bool,
    ) -> str: ...
    def report_improved_summary(self, improved_count: int, total_count: int) -> str: ...
    def report_all_normal_summary(self, total_count: int, *, has_prior: bool) -> str: ...
    def report_no_flags_bullet(self) -> str: ...
    def report_non_actionable_bullet(self, obs: NormalizedObservation) -> str: ...
    def report_single_observation(
        self,
        obs: NormalizedObservation,
        gloss: str | None,
        *,
        compact: bool,
    ) -> str: ...
    def report_improved_bullet(
        self,
        improved: Sequence[NormalizedObservation],
        gloss_for_solo: str | None,
    ) -> str: ...
    def report_around_bullet(self, window: str, items: Sequence[dict[str, Any]]) -> str: ...

    # Visit prep methods
    def visit_critical_summary(self, crit_areas: Sequence[SummaryArea], has_others: bool) -> str: ...
    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
    ) -> str: ...
    def visit_shifts_only_summary(self, shift_areas: Sequence[SummaryArea], has_extra: bool) -> str: ...
    def visit_unretested_only_summary(self, unret_areas: Sequence[SummaryArea], has_extra: bool) -> str: ...
    def visit_hba1c_only_summary(self) -> str: ...
    def visit_trend_only_summary(self, trend: dict[str, Any]) -> str: ...
    def visit_home_only_summary(self, home: dict[str, Any]) -> str: ...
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
    ) -> str: ...
    def visit_hba1c_question(self, hba1c: dict[str, Any], frame_index: int) -> str: ...
    def visit_trend_question(self, trend: dict[str, Any], frame_index: int) -> str: ...
    def visit_home_question(self, home: dict[str, Any], frame_index: int) -> str: ...
    def visit_between_visits_question(self, items: Sequence[dict[str, Any]]) -> str: ...
    def visit_gap_question(self, gap: dict[str, Any]) -> str: ...
    def visit_routine_question(self) -> str: ...


class EnglishNarrativeStrings:
    """Default pure-Python English realization strings."""

    def list_items(self, items: Sequence[str], *, conjunction: str = "and") -> str:
        if not items:
            return ""
        if len(items) == 1:
            return items[0]
        return ", ".join(items[:-1]) + f" {conjunction} {items[-1]}"

    def list_areas(self, areas: Sequence[SummaryArea]) -> str:
        if not areas:
            return ""
        if len(areas) == 1:
            return areas[0].label
        # Avoid "cholesterol and blood fats and thyroid hormones" double-"and".
        normalized = [
            "lipid levels" if a.has_conjunction else a.label
            for a in areas
        ]
        return self.list_items(normalized)

    def be_present(self, number: GrammaticalNumber) -> str:
        return "are" if number == GrammaticalNumber.PLURAL else "is"

    def be_past(self, number: GrammaticalNumber) -> str:
        return "were" if number == GrammaticalNumber.PLURAL else "was"

    def pronoun_obj(self, number: GrammaticalNumber) -> str:
        return "them" if number == GrammaticalNumber.PLURAL else "it"

    def topic_frame(self, domain_label: str, index: int, *, is_urine: bool = False) -> str:
        if is_urine:
            return _TOPIC_FRAMES_URINE[index % len(_TOPIC_FRAMES_URINE)]
        return _TOPIC_FRAMES_STANDARD[index % len(_TOPIC_FRAMES_STANDARD)].format(domain=domain_label)

    # --- Report Summary ---

    def report_empty_summary(self) -> str:
        return "No lab results were recorded in this report."

    def report_unknown_only_summary(self) -> str:
        return "Reference ranges were not listed for these results, so range status could not be checked."

    def report_normal_with_unknown_summary(self, normal_count: int, unknown_count: int) -> str:
        n_word = "result is" if normal_count == 1 else "results are"
        u_word = "lacked a reference range" if unknown_count == 1 else "lacked reference ranges"
        return f"{normal_count} {n_word} within range, while {unknown_count} {u_word}."

    def report_non_actionable_only_summary(self, count: int) -> str:
        flag = "a non-urgent flag" if count == 1 else "non-urgent flags"
        return f"No results of concern were flagged, with {flag} noted below."

    def report_critical_summary(
        self,
        areas: Sequence[SummaryArea],
        direction: Direction | None,
        extra_outside_count: int,
    ) -> str:
        area_text = self.list_areas(areas)
        verb = self.be_present(
            GrammaticalNumber.PLURAL if len(areas) > 1 else areas[0].number
        )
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
            tail = ", with additional flagged areas below"
        return f"Urgent doctor consultation needed — {area_text} {verb} {crit_phrase}{tail}."

    def report_outside_summary(
        self,
        areas: Sequence[SummaryArea],
        *,
        qualitative_only: bool,
        has_extra_areas: bool,
    ) -> str:
        labels = ["lipid levels" if a.has_conjunction else a.label for a in areas]
        if has_extra_areas:
            area_text = ", ".join(labels) + " and other areas"
            verb_num = GrammaticalNumber.PLURAL
        else:
            area_text = self.list_items(labels)
            verb_num = GrammaticalNumber.PLURAL if len(areas) > 1 else areas[0].number
        if qualitative_only:
            return f"{capitalize_first(area_text)} {self.be_past(verb_num)} flagged — worth reviewing with your doctor."
        return f"{capitalize_first(area_text)} {self.be_present(verb_num)} outside range — worth reviewing with your doctor."

    def report_improved_summary(self, improved_count: int, total_count: int) -> str:
        if improved_count == 1:
            return f"A previously flagged marker returned to normal with all {total_count} results in range."
        return f"Previously flagged markers returned to normal with all {total_count} results in range."

    def report_all_normal_summary(self, total_count: int, *, has_prior: bool) -> str:
        noun = "result" if total_count == 1 else "results"
        if total_count == 1:
            verb = "remained" if has_prior else "is"
            return f"All {total_count} {noun} {verb} within range."
        verb = "remained" if has_prior else "are"
        return f"All {total_count} {noun} {verb} within range."

    def report_no_flags_bullet(self) -> str:
        return "No abnormal markers were flagged."

    def report_non_actionable_bullet(self, obs: NormalizedObservation) -> str:
        name = sentence_start_metric_name(obs.name)
        val = format_value_unit(obs.value, obs.unit)
        rng = f" ({format_range_lay(obs.range_text)})" if obs.range_text else ""
        verb = self.be_present(metric_number(obs.name))
        is_hdl = obs.canonical_code == "2085-9" or "hdl" in obs.name.lower()
        if is_hdl and obs.direction == Direction.HIGH:
            return f"{name} {verb} above the reference range at {val}{rng}, which is generally favorable."
        side = "below" if obs.direction == Direction.LOW else "above"
        return f"{name} {verb} slightly {side} the reference limit at {val}{rng} — typically a non-urgent flag."

    def _prev_pair_text(self, obs: NormalizedObservation) -> str:
        assert obs.previous_value is not None
        curr_u = humanize_unit(obs.unit)
        prev_u = humanize_unit(obs.previous_unit) if obs.previous_unit else curr_u
        if prev_u and curr_u and prev_u != curr_u:
            return f"from {format_value_unit(obs.previous_value, obs.previous_unit)} to {format_value_unit(obs.value, obs.unit)}"
        return f"from {format_numeric_token(obs.previous_value)} to {format_value_unit(obs.value, obs.unit)}"

    def report_single_observation(
        self,
        obs: NormalizedObservation,
        gloss: str | None,
        *,
        compact: bool,
    ) -> str:
        name = sentence_start_metric_name(obs.name)
        num = metric_number(obs.name)
        subject = f"{name}, {gloss}," if (gloss and not compact) else name
        val = format_value_unit(obs.value, obs.unit)
        rng = f" ({format_range_lay(obs.range_text)})" if (not compact and obs.range_text) else ""

        if obs.is_qualitative:
            if obs.severity == Severity.CRITICAL:
                if obs.previous_value is not None:
                    return f"{name} {self.be_present(num)} critically flagged {obs.value.lower()} (previously {obs.previous_value.lower()})."
                return f"{name} {self.be_present(num)} critically flagged {obs.value.lower()}."
            if obs.previous_value is not None:
                return f"{name} changed from {obs.previous_value.lower()} to {obs.value.lower()} (flagged abnormal)."
            return f"{name} {self.be_past(num)} flagged {obs.value.lower()}."

        has_same_unit_prev = (
            obs.previous_value is not None
            and (not obs.previous_unit or not obs.unit or humanize_unit(obs.previous_unit) == humanize_unit(obs.unit))
        )
        same_val = has_same_unit_prev and obs.previous_value.strip() == obs.value.strip()

        if obs.severity == Severity.CRITICAL:
            dir_word = "high" if obs.direction == Direction.HIGH else "low"
            if obs.previous_value is not None and not same_val and obs.change_direction in {ChangeDirection.UP, ChangeDirection.DOWN}:
                verb = "rose" if obs.change_direction == ChangeDirection.UP else "dropped"
                return f"{subject} {verb} critically {dir_word} {self._prev_pair_text(obs)}{rng}."
            return f"{subject} {self.be_present(num)} critically {dir_word} at {val}{rng}."

        if same_val and obs.previous_was_out_of_range and obs.direction in {Direction.HIGH, Direction.LOW}:
            side = "above" if obs.direction == Direction.HIGH else "below"
            return f"{subject} remained {side} range at {val}{rng}."

        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP and obs.previous_value is not None
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN and obs.previous_value is not None
        if aligned_up or aligned_down:
            verb = "rose" if aligned_up else "fell"
            side = "above" if aligned_up else "below"
            if obs.previous_was_out_of_range:
                return f"{subject} {verb} further {side} range {self._prev_pair_text(obs)}{rng}."
            return f"{subject} {verb} {self._prev_pair_text(obs)}{rng}, {side} range."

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
            return f"{subject} improved {self._prev_pair_text(obs)}, though still {side} range{rng}."

        if obs.direction == Direction.HIGH:
            return f"{subject} {self.be_present(num)} above range at {val}{rng}."
        if obs.direction == Direction.LOW:
            return f"{subject} {self.be_present(num)} below range at {val}{rng}."
        return f"{subject} {self.be_present(num)} outside range at {val}{rng}."

    def report_improved_bullet(
        self,
        improved: Sequence[NormalizedObservation],
        gloss_for_solo: str | None,
    ) -> str:
        if len(improved) == 1:
            o = improved[0]
            name = sentence_start_metric_name(o.name)
            subj = f"{name}, {gloss_for_solo}," if gloss_for_solo else name
            if o.previous_value is not None and o.previous_value != o.value:
                return f"{subj} improved {self._prev_pair_text(o)}, back within range."
            return f"{subj} ({format_value_unit(o.value, o.unit)}) returned to normal range."
        parts = [f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" for o in improved[:3]]
        if len(improved) > 3:
            parts.append(f"{len(improved) - 3} more")
        return f"{capitalize_first(self.list_items(parts))} returned to normal range."

    def _format_around_clause(self, item: dict[str, Any]) -> str:
        label = str(item.get("label", "")).strip()
        value = str(item.get("value", "")).strip()
        if not label or not value:
            return ""
        ll = label.lower()
        if ll == "average sleep":
            return f"sleep averaged {value}"
        if ll == "average blood pressure":
            return f"blood pressure averaged {value}"
        if ll == "average daily steps":
            return f"daily steps averaged {value}"
        if ll == "resting heart rate":
            return f"resting heart rate averaged {value}"
        if ll == "exercise minutes":
            return f"exercise totaled {value}"
        if ll == "weight":
            return f"weight was {value}"
        if ll == "cycle day":
            day_val = re.sub(r"^day\s+", "", value, flags=re.IGNORECASE).strip()
            return f"it was cycle day {day_val}"
        return f"{ll} was {value}"

    def report_around_bullet(self, window: str, items: Sequence[dict[str, Any]]) -> str:
        if window:
            clauses = [c for c in (self._format_around_clause(it) for it in items[:3]) if c]
            if not clauses:
                return ""
            lead = _AROUND_WINDOWS.get(window, (f"In the {window}", f"in the {window}"))[0]
            return f"{lead}, {self.list_items(clauses)}."

        grouped: dict[str, list[str]] = {}
        for it in items[:4]:
            c = self._format_around_clause(it)
            if not c:
                continue
            win = str(it.get("window", "")).strip()
            grouped.setdefault(win, []).append(c)

        parts: list[str] = []
        for idx, (win, clauses) in enumerate(grouped.items()):
            joined = self.list_items(clauses)
            if win in _AROUND_WINDOWS:
                lead = _AROUND_WINDOWS[win][0] if idx == 0 else _AROUND_WINDOWS[win][1]
                parts.append(f"{lead}, {joined}")
            elif win:
                parts.append(f"{joined} ({win})")
            else:
                parts.append(joined)
        if not parts:
            return ""
        line = "; ".join(parts) + "."
        if len(line.split()) <= 34:
            return line
        # Compact fallback keeps all exact numbers & windows under the 36-word verifier cap.
        short_grouped: dict[str, list[str]] = {}
        for it in items[:4]:
            sc = _short_around_clause(it)
            if not sc:
                continue
            win = str(it.get("window", "")).strip()
            short_grouped.setdefault(win, []).append(sc)
        short_parts: list[str] = []
        for idx, (win, sc_list) in enumerate(short_grouped.items()):
            if win in _AROUND_WINDOWS_COMPACT:
                lead = _AROUND_WINDOWS_COMPACT[win][0] if idx == 0 else _AROUND_WINDOWS_COMPACT[win][1]
                short_parts.append(f"{lead}: {', '.join(sc_list)}")
            elif win:
                short_parts.append(f"{win}: {', '.join(sc_list)}")
            else:
                short_parts.append(", ".join(sc_list))
        return "; ".join(short_parts) + "."

    # --- Visit Prep ---

    def visit_critical_summary(self, crit_areas: Sequence[SummaryArea], has_others: bool) -> str:
        area_text = self.list_areas(crit_areas)
        tail = ", along with other flagged areas." if has_others else "."
        return f"Urgent review needed at this visit for {area_text}{tail}"

    def _areas_comma_prefix(self, areas: Sequence[SummaryArea]) -> str:
        return ", ".join("lipid levels" if a.has_conjunction else a.label for a in areas)

    def visit_shifts_and_unretested_summary(
        self,
        shift_areas: Sequence[SummaryArea],
        unret_areas: Sequence[SummaryArea],
        has_extra: bool,
    ) -> str:
        if has_extra:
            combined = [*shift_areas, *unret_areas][:3]
            return f"{capitalize_first(self._areas_comma_prefix(combined))} and other areas need review at this visit."
        s_text = capitalize_first(self.list_areas(shift_areas))
        u_text = self.list_areas(unret_areas)
        return f"{s_text} shifted outside range, and earlier {u_text} still need follow-up."

    def visit_shifts_only_summary(self, shift_areas: Sequence[SummaryArea], has_extra: bool) -> str:
        if has_extra:
            return f"{capitalize_first(self._areas_comma_prefix(shift_areas[:3]))} and other areas shifted outside range — worth reviewing at this visit."
        return f"{capitalize_first(self.list_areas(shift_areas))} shifted outside range — worth reviewing at this visit."

    def visit_unretested_only_summary(self, unret_areas: Sequence[SummaryArea], has_extra: bool) -> str:
        if has_extra:
            return f"Earlier {self._areas_comma_prefix(unret_areas[:3])} and other areas were flagged outside range and have not been rechecked yet."
        u_text = self.list_areas(unret_areas)
        verb = self.be_past(GrammaticalNumber.PLURAL if len(unret_areas) > 1 else unret_areas[0].number)
        return f"Earlier {u_text} {verb} flagged outside range and have not been rechecked yet."

    def visit_hba1c_only_summary(self) -> str:
        return "Your HbA1c and home glucose averages differ — worth reviewing at this visit."

    def visit_trend_only_summary(self, trend: dict[str, Any]) -> str:
        t_name = in_sentence_metric_name(str(trend.get("test", "a marker")))
        direction = str(trend.get("direction", "")).strip()
        return f"Your results stayed within range, though {t_name} drifted {direction} — worth watching."

    def visit_home_only_summary(self, home: dict[str, Any]) -> str:
        m = self._friendly_home_metric(str(home.get("metric", "")))
        return f"Your lab results stayed within range, while your {m} shifted — worth discussing at this visit."

    def visit_quiet_summary(self) -> str:
        return "Your lab results stayed steady since your last visit."

    def _visit_subject(self, obs: NormalizedObservation) -> str:
        if obs.is_qualitative and obs.name.strip().lower() in _URINE_PATIENT_PHRASES:
            return urine_patient_phrase(obs.name, with_my=True)
        return f"my {in_sentence_metric_name(obs.name)}"

    def visit_single_shift_question(
        self,
        obs: NormalizedObservation,
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        subj = self._visit_subject(obs)
        val = format_value_unit(obs.value, obs.unit)
        num = metric_number(obs.name)
        is_urine_phrase = obs.is_qualitative and obs.name.strip().lower() in _URINE_PATIENT_PHRASES
        if is_urine_phrase:
            num = GrammaticalNumber.PLURAL if obs.name.strip().lower() in {"urine ketones", "urine nitrite", "urine nitrites"} else GrammaticalNumber.SINGULAR

        if obs.is_qualitative:
            if obs.previous_value is not None and not compact:
                event = f"{subj} changed from {obs.previous_value.lower()} to {obs.value.lower()}"
            else:
                event = f"{subj} {self.be_past(num)} flagged {obs.value.lower()}"
            if frame_index % 2 == 0:
                return f"{capitalize_first(event)} — is this finding a concern?"
            return f"How should we interpret {event}?"

        if obs.severity == Severity.CRITICAL:
            dir_word = "high" if obs.direction == Direction.HIGH else "low"
            if obs.previous_value is not None and not compact and obs.change_direction in {ChangeDirection.UP, ChangeDirection.DOWN}:
                verb = "rose" if obs.change_direction == ChangeDirection.UP else "dropped"
                verb_ing = "rising" if obs.change_direction == ChangeDirection.UP else "dropping"
                span = self._prev_pair_text(obs)
                if frame_index % 2 == 0:
                    return f"{capitalize_first(subj)} {verb} critically {dir_word} {span} — how urgently should we address this?"
                return f"How soon should we act on {subj} {verb_ing} critically {dir_word} {span}?"
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} {self.be_present(num)} critically {dir_word} at {val} — how urgently should we address this?"
            return f"How soon should we act on {subj} being critically {dir_word} at {val}?"

        aligned_up = obs.direction == Direction.HIGH and obs.change_direction == ChangeDirection.UP
        aligned_down = obs.direction == Direction.LOW and obs.change_direction == ChangeDirection.DOWN
        if aligned_up or aligned_down:
            verb = "rose" if aligned_up else "fell"
            verb_ing = "rising" if aligned_up else "falling"
            span = (
                self._prev_pair_text(obs)
                if (not compact and obs.previous_value is not None)
                else f"to {val}"
            )
            f_idx = frame_index % 4
            if f_idx == 0:
                return f"{capitalize_first(subj)} {verb} {span} — is this change a concern?"
            if f_idx == 1:
                return f"How should we interpret {subj} {verb_ing} {span}?"
            if f_idx == 2:
                return f"{capitalize_first(subj)} {verb} {span} — is this worth following up on?"
            return f"Should we address {subj} {verb_ing} {span}?"

        side = "above" if obs.direction == Direction.HIGH else ("below" if obs.direction == Direction.LOW else "outside")
        if obs.previous_was_out_of_range and obs.previous_value == obs.value:
            state = f"{subj} remained {side} range at {val}"
        else:
            state = f"{subj} {self.be_present(num)} {side} range at {val}"
        if frame_index % 2 == 0:
            return f"{capitalize_first(state)} — is this change a concern?"
        return f"What should we make of {subj} being {side} range at {val}?"

    def visit_single_unretested_question(
        self,
        obs: NormalizedObservation,
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        subj = self._visit_subject(obs)
        val = format_value_unit(obs.value, obs.unit)
        num = metric_number(obs.name)
        pron = self.pronoun_obj(num)
        date_part = f" on {obs.date}" if (not compact and obs.date) else ""

        if obs.is_qualitative:
            flag_txt = f"flagged {obs.value.lower()}"
        elif obs.direction == Direction.HIGH:
            flag_txt = f"high at {val}"
        elif obs.direction == Direction.LOW:
            flag_txt = f"low at {val}"
        else:
            flag_txt = f"flagged outside range at {val}"

        pron_subj = "they" if num == GrammaticalNumber.PLURAL else "it"
        if obs.severity == Severity.CRITICAL:
            crit_txt = f"critically {flag_txt}" if obs.direction in {Direction.HIGH, Direction.LOW} else flag_txt
            if frame_index % 2 == 0:
                return f"{capitalize_first(subj)} {self.be_past(num)} {crit_txt}{date_part} — how urgently should we recheck {pron}?"
            return f"Do we need to repeat {subj} right away since {pron_subj} {self.be_past(num)} {crit_txt}{date_part}?"

        if frame_index % 2 == 0:
            return f"{capitalize_first(subj)} {self.be_past(num)} {flag_txt}{date_part} — should we recheck {pron}?"
        return f"Do we need to repeat {subj} after {pron_subj} {self.be_past(num)} {flag_txt}{date_part}?"

    def visit_multi_unretested_question(
        self,
        obs_list: Sequence[NormalizedObservation],
        frame_index: int,
        *,
        compact: bool,
    ) -> str:
        items = [
            f"{in_sentence_metric_name(o.name)} ({format_value_unit(o.value, o.unit)})" if not compact else in_sentence_metric_name(o.name)
            for o in obs_list
        ]
        dirs = {o.direction for o in obs_list}
        if len(dirs) == 1 and Direction.HIGH in dirs:
            flag_word = "high"
        elif len(dirs) == 1 and Direction.LOW in dirs:
            flag_word = "low"
        else:
            flag_word = "flagged outside range"
        dates = {o.date for o in obs_list if o.date}
        date_part = f" on {next(iter(dates))}" if (not compact and len(dates) == 1) else ""
        if frame_index % 2 == 0:
            return f"My {self.list_items(items)} were {flag_word}{date_part} — should we recheck them?"
        return f"Should we retest my {self.list_items(items)} after they were {flag_word}{date_part}?"

    def visit_merged_overflow_question(
        self,
        names: Sequence[str],
        *,
        all_shifts: bool,
    ) -> str:
        joined = self.list_items(names)
        suffix = "changes" if all_shifts else "results"
        text = f"Should we also review my {joined} {suffix}?"
        if len(text.split()) > 26:
            return f"Should we also review {joined}?"
        return text

    def visit_hba1c_question(self, hba1c: dict[str, Any], frame_index: int) -> str:
        pct = str(hba1c.get("hba1cPercent", "")).strip()
        eag = str(hba1c.get("estimatedAverageGlucose", "")).strip()
        home = str(hba1c.get("homeAverageGlucose", "")).strip()
        unit = humanize_unit(str(hba1c.get("glucoseUnit", "mg/dL")))
        eag_part = f", {eag} {unit} eAG" if eag else ""
        if frame_index % 2 == 0:
            return f"What might explain why my HbA1c ({pct}%{eag_part}) differs from my 90-day home glucose average of {home} {unit}?"
        return f"My HbA1c is {pct}% ({eag} {unit} eAG) while my 90-day home glucose averaged {home} {unit} — why might those differ?" if eag else f"My HbA1c is {pct}% while my 90-day home glucose averaged {home} {unit} — why might those differ?"

    def visit_trend_question(self, trend: dict[str, Any], frame_index: int) -> str:
        test_name = in_sentence_metric_name(str(trend.get("test", "")))
        direction = str(trend.get("direction", "")).strip()
        unit = humanize_unit(str(trend.get("unit", "")))
        pts = list(trend.get("points") or ())
        if len(pts) >= 2 and pts[0].get("value") is not None and pts[-1].get("value") is not None:
            first_v = format_numeric_token(str(pts[0]["value"]))
            last_v = format_value_unit(str(pts[-1]["value"]), unit)
            span = f" from {first_v} to {last_v}"
        else:
            span = ""
        adj_dir = "upward" if direction == "up" else ("downward" if direction == "down" else direction)
        if frame_index % 2 == 0:
            return f"My {test_name} drifted {direction}{span} within range — is that worth watching?"
        return f"Is the {adj_dir} drift in my {test_name}{span} within range worth monitoring?"

    def _friendly_home_metric(self, raw_metric: str) -> str:
        ml = raw_metric.strip().lower()
        if ml == "daily steps":
            return "daily step average"
        if ml == "exercise minutes":
            return "average daily exercise"
        if ml == "sleep duration":
            return "average sleep duration"
        return f"average {in_sentence_metric_name(raw_metric)}"

    def _home_change_verb(self, prev_avg: str, curr_avg: str) -> str:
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

    def visit_home_question(self, home: dict[str, Any], frame_index: int) -> str:
        metric = self._friendly_home_metric(str(home.get("metric", "")))
        prev_avg = str(home.get("previousAverage", "")).strip()
        curr_avg = str(home.get("currentAverage", "")).strip()
        unit = humanize_unit(str(home.get("unit", "")))
        verb = self._home_change_verb(prev_avg, curr_avg)
        span = f"from {format_numeric_token(prev_avg)} to {format_value_unit(curr_avg, unit)}"
        curr_period = str(home.get("currentPeriod", "")).strip()
        if curr_period and len(f"My {metric} {verb} {span} ({curr_period}) — is that worth discussing?".split()) <= 26:
            return f"My {metric} {verb} {span} ({curr_period}) — is that worth discussing?"
        if frame_index % 2 == 0:
            return f"My {metric} {verb} {span} — is that worth discussing?"
        return f"Should we discuss why my {metric} {verb} {span}?"

    def visit_between_visits_question(self, items: Sequence[dict[str, Any]]) -> str:
        parts = []
        for it in items[:2]:
            raw_m = str(it.get("metric", "")).strip()
            ml = raw_m.lower()
            if ml == "exercise minutes":
                m = "daily exercise"
            elif ml == "sleep duration":
                m = "sleep"
            else:
                m = in_sentence_metric_name(raw_m)
            avg = format_value_unit(str(it.get("average", "")), str(it.get("unit", "")))
            days = it.get("days")
            d_txt = f" over {days} days" if days else ""
            parts.append(f"{m} averaged {avg}{d_txt}")
        return f"Between visits, my {self.list_items(parts)} — does that look on track?"

    def visit_gap_question(self, gap: dict[str, Any]) -> str:
        m = in_sentence_metric_name(str(gap.get("metric", "")))
        last = str(gap.get("lastReading", "")).strip()
        if last:
            return f"I have not logged {m} since {last} — should I start tracking it again?"
        return f"I have not logged {m} recently — should I start tracking it again?"

    def visit_routine_question(self) -> str:
        return "Are there any routine checks to keep in mind before the next visit?"


ENGLISH_STRINGS = EnglishNarrativeStrings()
