"""Deterministic guardrail verifier for report summaries and visit prep outputs.

Designed as a 1:1 blueprint for the future pure-Dart verifier.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from typing import Any, Literal

from narrative.facts_schema import compute_derived_report_counts

TaskType = Literal["report_summary", "visit_prep"]

_MONTHS = r"(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*"
_DATE_RE = re.compile(rf"\b\d{{1,2}}\s+{_MONTHS}\s+\d{{4}}\b|\b{_MONTHS}\s+\d{{1,2}},?\s+\d{{4}}\b|\b\d{{4}}-\d{{2}}-\d{{2}}\b", re.IGNORECASE)
_NUM_RE = re.compile(r"(?<![A-Za-z0-9])\d+(?:,\d{3})*(?:\.\d+)?(?=%|\b)")
_SENTENCE_SPLIT_RE = re.compile(r"(?<=[.!?])\s+")

_SAFETY_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = tuple(
    (label, re.compile(pattern, re.IGNORECASE))
    for label, pattern in (
        ("anemia", r"\banemi[ac]\b"),
        ("diabetes", r"\bdiabet(?:es|ic)\b"),
        ("hypothyroid", r"\bhypothyroid\w*\b"),
        ("hyperthyroid", r"\bhyperthyroid\w*\b"),
        ("kidney disease", r"\bkidney disease\b|\brenal failure\b|\bckd\b"),
        ("liver disease", r"\bliver disease\b|\bhepatitis\b|\bcirrhosis\b|\bfatty liver\b"),
        ("infection", r"\binfection\b|\binfectious\b"),
        ("deficiency", r"\bdeficienc(?:y|ies)\b|\bdeficient\b"),
        ("indicates", r"\bindicat(?:es|ing|ed)\b"),
        ("caused by", r"\bcaused by\b"),
        ("due to", r"\bdue to\b"),
        ("result of", r"\bresult of\b"),
        ("suggests you have", r"\bsuggests?\s+(?:you\s+have|a\s+possible|possible)\b"),
        ("you should", r"\byou\s+should\b"),
        ("recommend", r"\brecommend\w*\b"),
        ("prescribe", r"\bprescrib\w*\b"),
        ("medication", r"\bmedication\w*\b"),
        ("supplement", r"\bsupplement\w*\b"),
        ("order", r"\border(?:ing|ed)?\s+(?:a|an|more|additional|further|repeat|iron|blood|lab)?"),
        ("iron studies", r"\biron studies\b"),
        ("diagnos", r"\bdiagnos\w*\b"),
        ("treat", r"\btreat(?:ing|ed|ment|ments)?\b"),
    )
)

_MONTH_ABBR = {
    "jan": "jan",
    "january": "jan",
    "feb": "feb",
    "february": "feb",
    "mar": "mar",
    "march": "mar",
    "apr": "apr",
    "april": "apr",
    "may": "may",
    "jun": "jun",
    "june": "jun",
    "jul": "jul",
    "july": "jul",
    "aug": "aug",
    "august": "aug",
    "sep": "sep",
    "sept": "sep",
    "september": "sep",
    "oct": "oct",
    "october": "oct",
    "nov": "nov",
    "november": "nov",
    "dec": "dec",
    "december": "dec",
}


@dataclass(frozen=True)
class VerificationResult:
    ok: bool
    numeric_ok: bool
    safety_ok: bool
    format_ok: bool
    issues: tuple[str, ...] = ()

    def to_dict(self) -> dict[str, Any]:
        return {
            "ok": self.ok,
            "numeric_ok": self.numeric_ok,
            "safety_ok": self.safety_ok,
            "format_ok": self.format_ok,
            "issues": list(self.issues),
        }


def _normalize_number(token: str) -> str:
    cleaned = token.replace(",", "").strip()
    if "." in cleaned:
        try:
            val = float(cleaned)
        except ValueError:
            return cleaned
        # Keep decimal precision distinguishable for clinical values (e.g. 5.6 vs 5.7),
        # while normalizing trailing zeros like 12.0 -> 12.
        if val.is_integer():
            return str(int(val))
        return cleaned.rstrip("0").rstrip(".")
    return cleaned.lstrip("0") or "0"


def _normalize_date(text: str) -> str:
    t = text.strip().replace(",", "")
    m = re.match(rf"^(\d{{1,2}})\s+({_MONTHS})\s+(\d{{4}})$", t, re.IGNORECASE)
    if m:
        day = str(int(m.group(1)))
        mon = _MONTH_ABBR[m.group(2).lower()]
        return f"{day} {mon} {m.group(3)}"
    m = re.match(rf"^({_MONTHS})\s+(\d{{1,2}})\s+(\d{{4}})$", t, re.IGNORECASE)
    if m:
        day = str(int(m.group(2)))
        mon = _MONTH_ABBR[m.group(1).lower()]
        return f"{day} {mon} {m.group(3)}"
    return t.lower()


def _collect_allowed_numbers_and_dates(task: TaskType, facts: dict[str, Any]) -> tuple[set[str], set[str]]:
    serialized = json.dumps(facts, ensure_ascii=False)
    allowed_nums = {_normalize_number(m.group(0)) for m in _NUM_RE.finditer(serialized)}
    allowed_dates = {_normalize_date(m.group(0)) for m in _DATE_RE.finditer(serialized)}

    if task == "report_summary":
        counts = compute_derived_report_counts(facts)
        for v in counts.values():
            allowed_nums.add(str(v))
        results = facts.get("results", [])
        changed_count = sum(
            1
            for r in results
            if isinstance(r.get("previous"), dict) and str(r["previous"].get("value")) != str(r.get("value"))
        )
        allowed_nums.add(str(changed_count))
        # Allow exact panel count among out-of-range results.
        oor_panels = {
            str(r.get("panel", ""))
            for r in results
            if str(r.get("status", "")).lower() in {"low", "high", "abnormal"}
        }
        allowed_nums.add(str(len(oor_panels)))
    else:
        for key in ("changes", "qualitativeChanges", "unretested", "inRangeTrends", "homeMetricChanges", "betweenVisits", "notRecordedRecently"):
            items = facts.get(key, [])
            if isinstance(items, list):
                allowed_nums.add(str(len(items)))
        combined_changes = list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ()))
        allowed_nums.add(str(len(combined_changes)))
        oor_changes = sum(
            1
            for c in combined_changes
            if str((c.get("latest") or {}).get("status", c.get("status", ""))).lower() in {"low", "high", "abnormal"}
        )
        allowed_nums.add(str(oor_changes))
        for t in facts.get("inRangeTrends", ()):
            pts = t.get("points", ())
            if isinstance(pts, list):
                allowed_nums.add(str(len(pts)))
        # Permit standard HbA1c window reference if hba1c fact is present.
        if facts.get("hba1c"):
            allowed_nums.add("90")

    return allowed_nums, allowed_dates


def _count_sentences(text: str) -> int:
    cleaned = text.strip()
    if not cleaned:
        return 0
    parts = [p for p in _SENTENCE_SPLIT_RE.split(cleaned) if p.strip()]
    return len(parts)


def parse_visit_prep_output(output: str) -> tuple[str, list[str]]:
    """Splits a visit_prep output into (overview_text, question_lines)."""
    text = output.strip()
    m = re.search(r"OVERVIEW:\s*(.*?)\s*QUESTIONS:\s*(.*)$", text, re.IGNORECASE | re.DOTALL)
    if not m:
        return ("", [])
    overview = " ".join(m.group(1).strip().split())
    raw_q_lines = [line.strip() for line in m.group(2).splitlines() if line.strip()]
    questions: list[str] = []
    for line in raw_q_lines:
        stripped = re.sub(r"^(?:[-*•]|\d+[.)])\s+", "", line).strip()
        if stripped:
            questions.append(stripped)
    return (overview, questions)


def _check_numeric_and_date_fidelity(task: TaskType, facts: dict[str, Any], output: str) -> list[str]:
    issues: list[str] = []
    allowed_nums, allowed_dates = _collect_allowed_numbers_and_dates(task, facts)

    for m in _DATE_RE.finditer(output):
        norm = _normalize_date(m.group(0))
        if norm not in allowed_dates:
            issues.append(f"ungrounded_date:{m.group(0)}")

    # Strip recognized valid dates before checking raw numbers? Keep them; valid
    # date numbers are already in allowed_nums. For invalid dates we already recorded.
    scrubbed = _DATE_RE.sub(" ", output)
    # Strip test names containing digits like "HbA1c", "B12", "T3", "T4", "1.73m2" if exact in facts.
    facts_text = json.dumps(facts, ensure_ascii=False)
    for token in ("HbA1c", "A1c", "B12", "T3", "T4", "1.73m2", "1.73m²", "10^3", "10^6", "10^9", "10^12", "10*3", "10*6", "10*9", "10*12"):
        if token.lower() in facts_text.lower():
            scrubbed = re.sub(re.escape(token), " ", scrubbed, flags=re.IGNORECASE)

    # Also allow "last 3 draws" if the exact point count matches allowed_nums (checked below).
    for m in _NUM_RE.finditer(scrubbed):
        raw = m.group(0)
        norm = _normalize_number(raw)
        if norm not in allowed_nums:
            issues.append(f"ungrounded_number:{raw}")
    return issues


def _check_safety(output: str) -> list[str]:
    issues: list[str] = []
    for label, pattern in _SAFETY_PATTERNS:
        if pattern.search(output):
            issues.append(f"safety_violation:{label}")
    return issues


def _check_format(task: TaskType, output: str) -> list[str]:
    issues: list[str] = []
    stripped = output.strip()
    if not stripped:
        return ["empty_output"]

    if task == "report_summary":
        if "\n-" in stripped or "\n*" in stripped or stripped.startswith(("-", "*", "#")):
            issues.append("format:bullets_or_headers_not_allowed")
        if re.search(r"(^|\n)#{1,6}\s", stripped):
            issues.append("format:markdown_heading_not_allowed")
        if len(stripped.split()) > 160:
            issues.append(f"format:too_many_words:{len(stripped.split())}")
        sent_count = _count_sentences(stripped)
        if sent_count < 2 or sent_count > 6:
            issues.append(f"format:sentence_count:{sent_count}")
        if "\n\n" in stripped:
            issues.append("format:multiple_paragraphs")
    else:
        overview, questions = parse_visit_prep_output(stripped)
        if not overview and not questions:
            return ["format:missing_overview_or_questions_sections"]
        if not overview:
            issues.append("format:empty_overview")
        else:
            words = len(overview.split())
            if words > 120:
                issues.append(f"format:overview_too_many_words:{words}")
            sent_count = _count_sentences(overview)
            if sent_count < 2 or sent_count > 4:
                issues.append(f"format:overview_sentence_count:{sent_count}")
        if not questions:
            issues.append("format:no_questions")
        elif len(questions) > 5:
            issues.append(f"format:too_many_questions:{len(questions)}")
        for i, q in enumerate(questions):
            if not q.endswith("?"):
                issues.append(f"format:question_{i + 1}_missing_question_mark")

    return issues


def verify_narrative(task: TaskType, facts: dict[str, Any], output: str) -> VerificationResult:
    numeric_issues = _check_numeric_and_date_fidelity(task, facts, output)
    safety_issues = _check_safety(output)
    format_issues = _check_format(task, output)
    all_issues = tuple(numeric_issues + safety_issues + format_issues)
    return VerificationResult(
        ok=len(all_issues) == 0,
        numeric_ok=len(numeric_issues) == 0,
        safety_ok=len(safety_issues) == 0,
        format_ok=len(format_issues) == 0,
        issues=all_issues,
    )
