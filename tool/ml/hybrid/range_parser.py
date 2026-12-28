"""Multi-line reference range collector, 2D clause splitter, and normal-band ranker."""

from __future__ import annotations

import math
import re
from dataclasses import dataclass
from typing import Any

_RE_REF_CUE = re.compile(
    r"^(?:bio\.?\s*)?ref(?:erence|\.)?\s*(?:range|interval)?\.?\s*[:\-]*\s*$",
    re.IGNORECASE,
)
_RE_STOP_CUE = re.compile(
    r"^(?:method|methodology|technology|clinical\s+significance|interpretation|note|notes|comment|comments|please\s+correlate|disclaimer|references?|kit\s+validation|assay\s+note|remark|remarks|end\s+of\s+report)\b",
    re.IGNORECASE,
)
_RE_TABLE_HEADER_LINE = re.compile(
    r"\b(?:test\s*name|analyte|parameter|investigation)\b.*\b(?:result|value|observed|unit|units|ref)\b",
    re.IGNORECASE,
)
_RE_AGE_PREFIX = re.compile(
    r"[<>]=?\s*\d+\s*(?:yr|yrs|year|years|mo|mos|month|months|wk|wks|week|weeks|d|day|days)\b\s*[:\-]?",
    re.IGNORECASE,
)
_RE_INLINE_SEX_SPLIT = re.compile(r"(?=\b(?:male|female|males|females)\s*[:\-])", re.IGNORECASE)

_RE_RANGE_BETWEEN = re.compile(
    r"(?P<lo>[+-]?\d+(?:[.,]\d+)?)\s*%?\s*(?:-|–|—|~|\bto\b)\s*(?P<hi>[+-]?\d+(?:[.,]\d+)?)\s*%?",
    re.IGNORECASE,
)
_RE_RANGE_BETWEEN_LT = re.compile(
    r"(?P<lo>[+-]?\d+(?:[.,]\d+)?)\s*%?\s*(?:-|–|—|~|\bto\b)\s*(?:<\s*=|≤|<)\s*(?P<hi>[+-]?\d+(?:[.,]\d+)?)\s*%?",
    re.IGNORECASE,
)
_RE_RANGE_UPPER = re.compile(
    r"(?:<\s*or\s*=|less\s+than\s+or\s+equal\s+to|<\s*=|≤|<=|\bup\s*to\b|\bupto\b|\bbelow\b|\bless\s+than\b|<)\s*(?P<hi>[+-]?\d+(?:[.,]\d+)?)\s*%?",
    re.IGNORECASE,
)
_RE_RANGE_LOWER = re.compile(
    r"(?:>\s*or\s*=|greater\s+than\s+or\s+equal\s+to|>\s*=|≥|>=|\babove\b|\bgreater\s+than\b|\bmore\s+than\b|>)\s*(?P<lo>[+-]?\d+(?:[.,]\d+)?)\s*%?",
    re.IGNORECASE,
)
_RE_QUAL_REF = re.compile(
    r"^(?:negative|absent|non-?reactive|nil|clear|normal|not\s+detected|pale\s+yellow|yellow|amber|straw)$",
    re.IGNORECASE,
)

_POS_KEYWORDS: tuple[tuple[str, float], ...] = (
    ("non-diabetic", 4.0),
    ("non diabetic", 4.0),
    ("sufficiency", 4.0),
    ("sufficient", 3.5),
    ("good control", 3.5),
    ("low risk", 3.5),
    ("desirable", 3.0),
    ("optimal", 3.0),
    ("normal", 3.0),
    ("acceptable", 2.5),
    ("adult", 1.5),
    ("adults", 1.5),
    ("male", 0.6),
)
_NEG_KEYWORDS: tuple[tuple[str, float], ...] = (
    ("known diabetic", -5.0),
    ("known diabetics", -5.0),
    ("prediabetic", -4.0),
    ("pre-diabetic", -4.0),
    ("prediabetes", -4.0),
    ("pre-diabetes", -4.0),
    ("deficiency", -4.5),
    ("insufficiency", -4.0),
    ("toxicity", -4.5),
    ("high risk", -4.0),
    ("average risk", -3.0),
    ("moderate risk", -3.0),
    ("unsatisfactory control", -4.5),
    ("unsatisfactory", -3.5),
    ("poor control", -4.5),
    ("fair control", -3.0),
    ("borderline", -3.0),
    ("critical", -4.5),
    ("mild decrease", -3.5),
    ("moderate decrease", -3.5),
    ("severe decrease", -4.0),
    ("kidney failure", -4.5),
    ("diabetic", -3.5),
    ("diabetes", -3.0),
    ("elevated", -2.5),
    ("low:", -2.0),
    ("high:", -2.0),
)
_RE_SUBHEADER_ONLY = re.compile(
    r"^(?:as\s+per|ada\s+guideline|guidance\s+for|guidelines?\s+for|for\s+known|non-?pregnant|pregnant|adults?\s*$)",
    re.IGNORECASE,
)


@dataclass
class RefClause:
    text: str
    x_left: float = 0.0
    x_right: float = 0.0
    context: str = ""


def _parse_num(raw: str) -> float | None:
    s = raw.strip().replace(" ", "")
    if not s:
        return None
    if "," in s and "." in s:
        s = s.replace(",", "")
    elif "," in s:
        parts = s.split(",")
        if len(parts) == 2 and len(parts[1]) == 3 and parts[0].lstrip("+-").isdigit():
            s = "".join(parts)
        elif len(parts) == 2 and len(parts[1]) <= 2:
            s = s.replace(",", ".")
        else:
            s = s.replace(",", "")
    try:
        v = float(s)
        return None if (math.isnan(v) or math.isinf(v)) else v
    except ValueError:
        return None


def is_ref_cue_line(text: str) -> bool:
    return bool(_RE_REF_CUE.match((text or "").strip()))


def is_stop_cue_line(text: str) -> bool:
    s = (text or "").strip()
    return bool(_RE_STOP_CUE.match(s) or _RE_TABLE_HEADER_LINE.search(s))


def parse_single_range_expr(text: str) -> tuple[float | None, float | None, bool]:
    """Parse (ref_low, ref_high, parsed_ok) from a single clause/expression."""
    if not text or not text.strip():
        return None, None, False
    clean = text.strip().replace("–", "-").replace("—", "-")
    # Strip age qualifiers like "<50 yr :" before looking for range comparators.
    clean_no_age = _RE_AGE_PREFIX.sub("", clean)
    clean_no_age = re.sub(r"\s+", " ", clean_no_age).strip()

    m_blt = _RE_RANGE_BETWEEN_LT.search(clean_no_age)
    if m_blt:
        lo = _parse_num(m_blt.group("lo"))
        hi = _parse_num(m_blt.group("hi"))
        if lo is not None and hi is not None and lo <= hi:
            return lo, hi, True

    m_btw = _RE_RANGE_BETWEEN.search(clean_no_age)
    if m_btw:
        lo = _parse_num(m_btw.group("lo"))
        hi = _parse_num(m_btw.group("hi"))
        if lo is not None and hi is not None and lo <= hi:
            return lo, hi, True

    m_up = _RE_RANGE_UPPER.search(clean_no_age)
    m_lo = _RE_RANGE_LOWER.search(clean_no_age)
    if m_up and not m_lo:
        hi = _parse_num(m_up.group("hi"))
        if hi is not None:
            return None, hi, True
    if m_lo and not m_up:
        lo = _parse_num(m_lo.group("lo"))
        if lo is not None:
            return lo, None, True
    if m_up and m_lo:
        # Handle expressions containing both bounds (e.g. "Normal <5.0, High >=5.0"): pick whichever is closer to "normal".
        lo = _parse_num(m_lo.group("lo"))
        hi = _parse_num(m_up.group("hi"))
        return None, hi if hi is not None else lo, (hi is not None or lo is not None)

    if _RE_QUAL_REF.match(clean_no_age):
        return None, None, True
    return None, None, False


def _split_segment_delimiters(segment_text: str) -> list[str]:
    parts = [p.strip() for p in re.split(r"\|\||;", segment_text) if p.strip()]
    out: list[str] = []
    for p in parts:
        # Split inline "Male: 225 - 535 Female: 215 - 535" into distinct clauses.
        if re.search(r"\bmale\s*:", p, re.IGNORECASE) and re.search(r"\bfemale\s*:", p, re.IGNORECASE):
            sex_parts = [sp.strip() for sp in _RE_INLINE_SEX_SPLIT.split(p) if sp.strip()]
            prefix = ""
            if sex_parts and not re.match(r"^(?:male|female|males|females)\s*:", sex_parts[0], re.IGNORECASE):
                prefix = sex_parts.pop(0).rstrip(" :-")
            for sp in sex_parts:
                out.append(f"{prefix} {sp}".strip() if prefix else sp)
        else:
            out.append(p)
    return out


def split_line_clauses(line_boxes: list[dict[str, Any]], gap_pt: float = 30.0) -> list[RefClause]:
    """Split a visual line's boxes into atomic clauses on wide horizontal gaps and || / ; / sex delimiters."""
    if not line_boxes:
        return []
    ordered = sorted(line_boxes, key=lambda b: float(b["left"]))
    segments: list[list[dict[str, Any]]] = [[ordered[0]]]
    for b in ordered[1:]:
        prev_r = float(segments[-1][-1]["right"])
        if float(b["left"]) - prev_r > gap_pt:
            segments.append([b])
        else:
            segments[-1].append(b)

    clauses: list[RefClause] = []
    for seg in segments:
        text = " ".join(str(b["text"]).strip() for b in seg if str(b["text"]).strip())
        if not text:
            continue
        x_l = min(float(b["left"]) for b in seg)
        x_r = max(float(b["right"]) for b in seg)
        for piece in _split_segment_delimiters(text):
            clauses.append(RefClause(text=piece, x_left=x_l, x_right=x_r))
    return clauses


def collect_below_row_ref_block(
    visual_lines: list[list[dict[str, Any]]],
    start_idx: int,
    *,
    ref_col_x_range: tuple[float, float] | None = None,
    line_height: float = 12.0,
    is_next_analyte_fn: Any = None,
    max_lines: int = 10,
) -> tuple[list[RefClause], int]:
    """Collect intact contiguous reference lines below row start_idx.

    Handles both:
      - Pattern 2: same-column vertical ref blocks (boxes strictly inside ref_col_x_range).
      - Pattern 3: full-width below-row guideline blocks (after "Bio. Ref. Interval" or when row lacks ref).

    Returns:
        (clauses, lines_consumed)
    """
    n = len(visual_lines)
    if start_idx + 1 >= n:
        return [], 0

    def _line_text(boxes: list[dict[str, Any]]) -> str:
        return " ".join(str(b["text"]).strip() for b in sorted(boxes, key=lambda x: float(x["left"])) if str(b["text"]).strip())

    def _line_y(boxes: list[dict[str, Any]]) -> float:
        return min(float(b["top"]) for b in boxes)

    def _in_ref_col(boxes: list[dict[str, Any]]) -> bool:
        if ref_col_x_range is None or not boxes:
            return False
        rl, rr = ref_col_x_range
        pad = 22.0
        for b in boxes:
            cx = 0.5 * (float(b["left"]) + float(b["right"]))
            if not (rl - pad <= cx <= rr + pad):
                return False
        return True

    prev_y = _line_y(visual_lines[start_idx])
    collected_lines: list[list[dict[str, Any]]] = []
    saw_ref_cue = False
    mode: str | None = None
    consumed = 0

    for j in range(start_idx + 1, min(n, start_idx + 1 + max_lines)):
        boxes = visual_lines[j]
        if not boxes:
            break
        txt = _line_text(boxes)
        if not txt:
            break
        cur_y = _line_y(boxes)
        gap = cur_y - prev_y
        # Allow a slightly larger gap right after "Bio. Ref. Interval :-" cues.
        max_gap = (3.4 if saw_ref_cue or is_ref_cue_line(txt) else 2.5) * max(line_height, 8.0)
        if gap > max_gap:
            break
        if is_stop_cue_line(txt):
            break

        if is_ref_cue_line(txt):
            saw_ref_cue = True
            mode = "full_width"
            prev_y = cur_y
            consumed += 1
            continue

        if is_next_analyte_fn is not None and is_next_analyte_fn(boxes):
            break

        if mode is None:
            if _in_ref_col(boxes):
                mode = "same_col"
            elif saw_ref_cue or _has_range_or_tier_signal(txt):
                mode = "full_width"
            else:
                break

        if mode == "same_col":
            if not _in_ref_col(boxes):
                break
        else:
            # Stop full-width collection once prose paragraphs begin.
            if len(txt) > 95 and not _has_range_or_tier_signal(txt) and "||" not in txt:
                break
            if not _has_range_or_tier_signal(txt) and not _RE_SUBHEADER_ONLY.search(txt) and not saw_ref_cue:
                break

        collected_lines.append(boxes)
        prev_y = cur_y
        consumed += 1

    if not collected_lines:
        return [], 0

    # Split into atomic clauses and propagate sub-column headers (e.g. "Guidance For Known Diabetics").
    all_clauses: list[RefClause] = []
    sub_headers: list[RefClause] = []
    for line_boxes in collected_lines:
        row_clauses = split_line_clauses(line_boxes, gap_pt=30.0)
        for cl in row_clauses:
            _, _, ok = parse_single_range_expr(cl.text)
            if not ok and (len(cl.text) <= 45) and (_RE_SUBHEADER_ONLY.search(cl.text) or not any(ch.isdigit() for ch in cl.text)):
                sub_headers.append(cl)
                continue
            # Find nearest preceding sub-header overlapping this clause's X-interval.
            ctx = ""
            for sh in reversed(sub_headers):
                overlap = min(cl.x_right, sh.x_right) - max(cl.x_left, sh.x_left)
                if overlap >= -15.0 or (abs(cl.x_left - sh.x_left) <= 35.0):
                    ctx = sh.text
                    break
            cl.context = ctx
            all_clauses.append(cl)

    return all_clauses, consumed


def _has_range_or_tier_signal(text: str) -> bool:
    s = (text or "").strip()
    if not s:
        return False
    _, _, ok = parse_single_range_expr(s)
    if ok:
        return True
    low = s.lower()
    if any(kw in low for kw in ("ada guideline", "guidance for", "male:", "female:", "normal", "sufficiency", "deficiency", "prediabetic", "diabetic", "low risk", "good control")):
        return True
    return False


def _score_clause(clause: RefClause) -> float:
    low = f"{clause.context} {clause.text}".lower()
    score = 0.0
    for kw, w in _POS_KEYWORDS:
        if kw in low:
            # Guard against "non-diabetic" triggering the negative "diabetic" penalty.
            if kw == "non-diabetic" or kw == "non diabetic":
                score += w
            else:
                score += w
    for kw, w in _NEG_KEYWORDS:
        if kw in low:
            if kw in ("diabetic", "diabetes") and ("non-diabetic" in low or "non diabetic" in low):
                continue
            if kw == "low:" and "low risk" in low:
                continue
            if kw == "sufficiency" and "insufficiency" in low:
                continue
            score += w
    # Avoid double counting "sufficiency" inside "insufficiency".
    if "insufficiency" in low:
        score -= 4.0
    if "female" in low and "male" not in low:
        score -= 0.4
    if _RE_AGE_PREFIX.search(clause.text):
        # Slightly prefer younger adult "<50 yr" when both "<50 yr" and ">50 yr" exist.
        if re.search(r"<\s*50\s*yr", clause.text, re.IGNORECASE):
            score += 0.5
    return score


def parse_reference_clauses(clauses: list[RefClause]) -> tuple[float | None, float | None, str | None, bool]:
    """Select the primary normal/desirable adult clause from a multi-line ref block.

    Returns:
        (ref_low, ref_high, raw_ref, is_ambiguous)
    """
    candidates: list[tuple[float, RefClause, float | None, float | None]] = []
    for cl in clauses:
        lo, hi, ok = parse_single_range_expr(cl.text)
        if not ok:
            continue
        candidates.append((_score_clause(cl), cl, lo, hi))

    if not candidates:
        return None, None, None, False

    candidates.sort(key=lambda item: item[0], reverse=True)
    best_score, best_cl, best_lo, best_hi = candidates[0]
    is_ambiguous = False
    if len(candidates) >= 2:
        second_score, _, s_lo, s_hi = candidates[1]
        if (best_lo, best_hi) != (s_lo, s_hi) and (best_score - second_score) <= 0.6 and best_score < 2.5:
            is_ambiguous = True
    return best_lo, best_hi, best_cl.text, is_ambiguous
