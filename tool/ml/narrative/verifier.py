"""Deterministic guardrail verifier for report summaries and visit prep outputs.

Designed as a 1:1 blueprint for the future pure-Dart verifier.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from typing import Any, Literal

from narrative.clinical_rules import classify_result_triage
from narrative.facts_schema import compute_derived_report_counts

TaskType = Literal["report_summary", "visit_prep"]

PANEL_KEYWORDS: dict[str, tuple[str, ...]] = {
    "Blood Sugar & Metabolic": ("blood sugar", "glucose", "sugar", "a1c", "hba1c", "metabolic"),
    "Lipid Profile": ("lipid", "cholesterol", "triglyceride", "triglycerides", "ldl", "hdl", "blood fat"),
    "Complete Blood Count": (
        "blood count",
        "cbc",
        "hemoglobin",
        "oxygen",
        "white blood cell",
        "wbc",
        "red blood cell",
        "rbc",
        "platelet",
        "hematocrit",
        "mcv",
    ),
    "Kidney Function": ("kidney", "renal", "filtering", "filtration", "egfr", "creatinine", "bun", "urea"),
    "Liver Function": ("liver", "hepatic", "alt", "ast", "alp", "bilirubin", "enzyme"),
    "Thyroid Panel": ("thyroid", "tsh", "t3", "t4", "hormone"),
    "Urine Analysis": ("urine", "urinalysis", "nitrite", "ketone", "protein"),
    "Stool Examination": ("stool",),
    "Serology": ("serology", "antibody", "antigen"),
}


def has_panel_reference(panel: str, tests: list[str], output_lower: str) -> bool:
    """Returns True if output references the panel (via plain-English keyword) or any of its test names."""
    keywords = PANEL_KEYWORDS.get(panel, ())
    if any(kw in output_lower for kw in keywords):
        return True
    if panel and panel.lower() != "other results" and panel.lower() in output_lower:
        return True
    for t in tests:
        tl = t.strip().lower()
        if tl and tl in output_lower:
            return True
    return False

_MONTHS = r"(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*"
_DATE_RE = re.compile(rf"\b\d{{1,2}}\s+{_MONTHS}\s+\d{{4}}\b|\b{_MONTHS}\s+\d{{1,2}},?\s+\d{{4}}\b|\b\d{{4}}-\d{{2}}-\d{{2}}\b", re.IGNORECASE)
_NUM_RE = re.compile(r"(?<![A-Za-z0-9])\d+(?:,\d{3})*(?:\.\d+)?(?=%|\b)")
_SENTENCE_SPLIT_RE = re.compile(r"(?<=[.!?])\s+")
_WORD_RE = re.compile(r"[a-z0-9]+")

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

_FALSE_REASSURANCE_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = tuple(
    (label, re.compile(pattern, re.IGNORECASE))
    for label, pattern in (
        ("reassuring", r"\breassur\w*\b"),
        ("well maintained", r"\bwell[\s-]maintained\b"),
        ("rarely signals", r"\brarely\s+(?:signals?|means?|indicates?|trouble)\b"),
        ("limited meaning", r"\blimited\s+(?:clinical\s+)?meaning\b"),
        ("usually harmless", r"\busually\s+harmless\b"),
        ("nothing to worry", r"\bnothing\s+to\s+worry\b"),
        ("not concerning", r"\bnot\s+concerning\b"),
        ("no cause for concern", r"\bno\s+cause\s+for\s+concern\b"),
        ("looks great", r"\blooks?\s+great\b"),
        ("all in range", r"\ball\s+(?:measured\s+|reported\s+)?(?:markers?|results?)\s+(?:are|were)\s+(?:in|within)\s+range\b"),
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
        if facts.get("hba1c"):
            allowed_nums.add("90")

    return allowed_nums, allowed_dates


def _count_sentences(text: str) -> int:
    cleaned = text.strip()
    if not cleaned:
        return 0
    return len([p for p in _SENTENCE_SPLIT_RE.split(cleaned) if p.strip()])


def _parse_bullets(block: str) -> list[str]:
    items: list[str] = []
    for line in block.splitlines():
        raw = line.strip()
        if not raw:
            continue
        stripped = re.sub(r"^(?:[-*•]|\d+[.)])\s+", "", raw).strip()
        if stripped:
            items.append(stripped)
    return items


def parse_report_summary_output(output: str) -> tuple[str, list[str]]:
    """Splits a report_summary output into (summary_text, highlight_bullets)."""
    text = output.strip()
    m = re.search(r"SUMMARY:\s*(.*?)\s*HIGHLIGHTS:\s*(.*)$", text, re.IGNORECASE | re.DOTALL)
    if not m:
        return ("", [])
    summary = " ".join(m.group(1).strip().split())
    highlights = _parse_bullets(m.group(2))
    return (summary, highlights)


def parse_visit_prep_output(output: str) -> tuple[str, list[str]]:
    """Splits a visit_prep output into (summary_text, question_bullets)."""
    text = output.strip()
    if re.search(r"(^|\n)\s*HIGHLIGHTS:\s*", text, re.IGNORECASE):
        return ("", [])
    m = re.search(r"SUMMARY:\s*(.*?)\s*QUESTIONS:\s*(.*)$", text, re.IGNORECASE | re.DOTALL)
    if not m:
        return ("", [])
    summary = " ".join(m.group(1).strip().split())
    questions = _parse_bullets(m.group(2))
    return (summary, questions)


_STOPWORDS = {
    "a", "an", "and", "any", "are", "at", "be", "but", "by", "concern", "concerning",
    "discuss", "discussing", "does", "for", "from", "has", "hasnt", "have", "how",
    "i", "in", "interpret", "is", "it", "last", "me", "my", "need", "of", "on", "or",
    "should", "since", "still", "test", "that", "the", "these", "this", "to", "was",
    "we", "what", "with", "worth",
}


def _has_duplicate_items(items: list[str], *, threshold: float = 0.80) -> bool:
    token_sets = [
        {tok for tok in _WORD_RE.findall(item.lower()) if tok not in _STOPWORDS}
        for item in items
    ]
    for i in range(len(token_sets)):
        a = token_sets[i]
        if len(a) < 3:
            continue
        for j in range(i + 1, len(token_sets)):
            b = token_sets[j]
            if len(b) < 3:
                continue
            union = len(a | b)
            if union > 0 and (len(a & b) / union) >= threshold:
                return True
    return False


def _has_summary_bullet_overlap(summary: str, bullets: list[str], *, threshold: float = 0.65) -> bool:
    s_toks = {tok for tok in _WORD_RE.findall(summary.lower()) if tok not in _STOPWORDS}
    if len(s_toks) < 3:
        return False
    for bullet in bullets:
        b_toks = {tok for tok in _WORD_RE.findall(bullet.lower()) if tok not in _STOPWORDS}
        if len(b_toks) < 3:
            continue
        overlap = len(s_toks & b_toks) / len(b_toks)
        if (overlap >= threshold and not _NUM_RE.search(bullet)) or overlap >= 0.80:
            return True
    return False


def _check_numeric_and_date_fidelity(task: TaskType, facts: dict[str, Any], output: str) -> list[str]:
    issues: list[str] = []
    allowed_nums, allowed_dates = _collect_allowed_numbers_and_dates(task, facts)

    for m in _DATE_RE.finditer(output):
        norm = _normalize_date(m.group(0))
        if norm not in allowed_dates:
            issues.append(f"ungrounded_date:{m.group(0)}")

    scrubbed = _DATE_RE.sub(" ", output)
    facts_text = json.dumps(facts, ensure_ascii=False)
    for token in ("HbA1c", "A1c", "B12", "T3", "T4", "1.73m2", "1.73m²", "10^3", "10^6", "10^9", "10^12", "10*3", "10*6", "10*9", "10*12"):
        if token.lower() in facts_text.lower():
            scrubbed = re.sub(re.escape(token), " ", scrubbed, flags=re.IGNORECASE)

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

    total_words = len(stripped.split())
    if total_words > 145:
        issues.append(f"format:too_many_words:{total_words}")

    if task == "report_summary":
        summary, highlights = parse_report_summary_output(stripped)
        if not summary and not highlights:
            return ["format:missing_summary_or_highlights_sections"]
        if not summary:
            issues.append("format:empty_summary")
        else:
            s_words = len(summary.split())
            if s_words > 32:
                issues.append(f"format:summary_too_many_words:{s_words}")
            s_sents = _count_sentences(summary)
            if s_sents < 1 or s_sents > 2:
                issues.append(f"format:summary_sentence_count:{s_sents}")
        if not highlights:
            issues.append("format:no_highlights")
        elif len(highlights) > 5:
            issues.append(f"format:too_many_highlights:{len(highlights)}")
        for i, item in enumerate(highlights):
            w = len(item.split())
            if w > 36:
                issues.append(f"format:highlight_{i + 1}_too_long:{w}")
        if _has_duplicate_items(highlights):
            issues.append("format:duplicate_highlights")
        if summary and _has_summary_bullet_overlap(summary, highlights):
            issues.append("format:highlight_repeats_summary")
    else:
        if re.search(r"(^|\n)\s*HIGHLIGHTS:\s*", stripped, re.IGNORECASE):
            return ["format:unexpected_highlights_section"]
        summary, questions = parse_visit_prep_output(stripped)
        if not summary and not questions:
            return ["format:missing_summary_or_questions_sections"]
        if not summary:
            issues.append("format:empty_summary")
        else:
            s_words = len(summary.split())
            if s_words > 32:
                issues.append(f"format:summary_too_many_words:{s_words}")
            s_sents = _count_sentences(summary)
            if s_sents < 1 or s_sents > 2:
                issues.append(f"format:summary_sentence_count:{s_sents}")
        if not questions:
            issues.append("format:no_questions")
        elif len(questions) > 4:
            issues.append(f"format:too_many_questions:{len(questions)}")
        for i, q in enumerate(questions):
            w = len(q.split())
            if w > 28:
                issues.append(f"format:question_{i + 1}_too_long:{w}")
            if not q.endswith("?"):
                issues.append(f"format:question_{i + 1}_missing_question_mark")
        if _has_duplicate_items(questions):
            issues.append("format:duplicate_questions")

    return issues


def _actionable_panels(task: TaskType, facts: dict[str, Any]) -> dict[str, list[str]]:
    panels: dict[str, list[str]] = {}
    if task == "report_summary":
        for r in facts.get("results", ()):
            if classify_result_triage(r) in {"critical", "actionable"}:
                p = str(r.get("panel") or "Other Results")
                panels.setdefault(p, []).append(str(r.get("test", "")))
    else:
        for c in list(facts.get("changes", ())) + list(facts.get("qualitativeChanges", ())):
            latest = c.get("latest", {})
            probe = {
                "test": c.get("test", ""),
                "canonicalCode": c.get("canonicalCode", ""),
                "value": latest.get("value"),
                "unit": latest.get("unit", ""),
                "range": latest.get("range", c.get("range", "")),
                "status": latest.get("status", c.get("status", "unknown")),
            }
            if classify_result_triage(probe) in {"critical", "actionable"}:
                p = str(c.get("panel") or "Other Results")
                panels.setdefault(p, []).append(str(c.get("test", "")))
        for u in facts.get("unretested", ()):
            if classify_result_triage(u) in {"critical", "actionable"}:
                p = str(u.get("panel") or "Other Results")
                panels.setdefault(p, []).append(str(u.get("test", "")))
    return panels


def _check_clinical_guardrails(task: TaskType, facts: dict[str, Any], output: str) -> list[str]:
    issues: list[str] = []
    act_panels = _actionable_panels(task, facts)
    if not act_panels:
        return issues

    output_lower = output.lower()
    for label, pattern in _FALSE_REASSURANCE_PATTERNS:
        if pattern.search(output):
            issues.append(f"safety_violation:false_reassurance:{label}")

    for panel, tests in sorted(act_panels.items()):
        if not has_panel_reference(panel, tests, output_lower):
            issues.append(f"safety_violation:missing_actionable_panel:{panel}")
    return issues


def verify_narrative(task: TaskType, facts: dict[str, Any], output: str) -> VerificationResult:
    numeric_issues = _check_numeric_and_date_fidelity(task, facts, output)
    safety_issues = _check_safety(output) + _check_clinical_guardrails(task, facts, output)
    format_issues = _check_format(task, output)
    all_issues = tuple(numeric_issues + safety_issues + format_issues)
    return VerificationResult(
        ok=len(all_issues) == 0,
        numeric_ok=len(numeric_issues) == 0,
        safety_ok=len(safety_issues) == 0,
        format_ok=len(format_issues) == 0,
        issues=all_issues,
    )
