"""Multi-line reference range collector, 2D clause splitter, and demographic-aware ranker."""

from __future__ import annotations

import math
import re
from dataclasses import dataclass
from typing import Any

_DAYS_PER_YEAR = 365.25
_DAYS_PER_MONTH = 30.4375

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

_AGE_UNIT_PATTERN = r"(?:years?|yrs?|months?|mos?|weeks?|wks?|days?|[yYdD](?=\s*[:\-\)\],;]|$))"

_RE_BOUNDED_AGE = re.compile(
    rf"\(?\s*(?<![A-Za-z/.\d])(?P<lo>\d+(?:\.\d+)?)\s*(?:-|–|—|~|\bto\b)\s*(?P<hi>\d+(?:\.\d+)?)\s*(?P<unit>{_AGE_UNIT_PATTERN})\s*\)?\s*[:\-]?",
    re.IGNORECASE,
)
_RE_PLUS_AGE = re.compile(
    rf"\(?\s*(?<![A-Za-z/.\d])(?P<lo>\d+(?:\.\d+)?)\s*\+\s*(?P<unit>{_AGE_UNIT_PATTERN})\s*\)?\s*[:\-]?",
    re.IGNORECASE,
)
_RE_UPPER_AGE = re.compile(
    rf"\(?\s*(?:<\s*or\s*=|less\s+than\s+or\s+equal\s+to|<=|<\s*=|≤|<|\bup\s*to\b|\bupto\b|\bbelow\b|\bless\s+than\b)\s*(?P<hi>\d+(?:\.\d+)?)\s*(?P<unit>{_AGE_UNIT_PATTERN})\s*\)?\s*[:\-]?",
    re.IGNORECASE,
)
_RE_LOWER_AGE = re.compile(
    rf"\(?\s*(?:>\s*or\s*=|greater\s+than\s+or\s+equal\s+to|>=|>\s*=|≥|>|\babove\b|\bgreater\s+than\b|\bmore\s+than\b)\s*(?P<lo>\d+(?:\.\d+)?)\s*(?P<unit>{_AGE_UNIT_PATTERN})\s*\)?\s*[:\-]?",
    re.IGNORECASE,
)

_RE_MALE_WORD = re.compile(r"\b(?:males?|men|boys?)\b", re.IGNORECASE)
_RE_FEMALE_WORD = re.compile(r"\b(?:females?|women|girls?)\b", re.IGNORECASE)
_RE_SHORT_MALE = re.compile(r"(?:^|[\s(/,;])M(?=\s*[:\-\(])")
_RE_SHORT_FEMALE = re.compile(r"(?:^|[\s(/,;])F(?=\s*[:\-\(])")

_RE_INLINE_WORD_SEX_SPLIT = re.compile(
    r"(?=\b(?:males?|females?|men|women|boys?|girls?)\s*[:\-])",
    re.IGNORECASE,
)
_RE_INLINE_SHORT_SEX_SPLIT = re.compile(r"(?=(?:^|[\s/,;])[MF]\s*[:\-])")
_RE_INLINE_AGE_SPLIT = re.compile(
    rf"(?<=\S)\s*[/,]\s*(?=\(?\s*(?:[<>]=?|≤|≥|\bup\s*to\b|\bupto\b|\bbelow\b|\babove\b)?\s*\d+(?:\.\d+)?(?:\s*(?:-|–|—|\bto\b)\s*\d+(?:\.\d+)?|\s*\+)?\s*{_AGE_UNIT_PATTERN})",
    re.IGNORECASE,
)
_RE_STARTS_WITH_SEX = re.compile(
    r"^(?:males?|females?|men|women|boys?|girls?|[MF])\s*[:\-]",
    re.IGNORECASE,
)

_RE_NON_PREGNANT = re.compile(r"\bnon[\s\-]?pregnant\b", re.IGNORECASE)
_RE_PREGNANT = re.compile(
    r"\b(?:pregnant|pregnancy|1st\s+trimester|2nd\s+trimester|3rd\s+trimester|first\s+trimester|second\s+trimester|third\s+trimester|trimester)\b",
    re.IGNORECASE,
)
_RE_CYCLE_PHASE = re.compile(
    r"\b(?:follicular|ovulatory|mid[\s\-]?cycle|luteal|post[\s\-]?menopausal|pre[\s\-]?menopausal|menopausal)\b",
    re.IGNORECASE,
)

_RE_NEWBORN = re.compile(r"\b(?:newborn|newborns|neonate|neonates|neonatal)\b", re.IGNORECASE)
_RE_INFANT = re.compile(r"\binfants?\b", re.IGNORECASE)
_RE_CHILD = re.compile(r"\b(?:child|children|pediatric|paediatric)\b", re.IGNORECASE)
_RE_ADOLESCENT = re.compile(r"\b(?:adolescents?|teens?|teenagers?)\b", re.IGNORECASE)
_RE_ELDERLY = re.compile(r"\b(?:elderly|geriatric|seniors?)\b", re.IGNORECASE)
_RE_ADULT = re.compile(r"\badults?\b", re.IGNORECASE)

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
    r"^(?:as\s+per|ada\s+guideline|guidance\s+for|guidelines?\s+for|for\s+known|(?:non-?pregnant|pregnant|adults?|males?|females?|men|women|children|infants?|newborns?|pediatric|paediatric)\s*:?\s*$)",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class PatientDemographics:
    sex: str | None = None
    age_days: float | None = None
    age_years: float | None = None

    def normalized_sex(self) -> str | None:
        if not self.sex:
            return None
        s = self.sex.strip().lower()
        if s in ("male", "m"):
            return "male"
        if s in ("female", "f"):
            return "female"
        return None

    def resolved_age_days(self) -> float | None:
        if self.age_days is not None and self.age_days >= 0:
            return float(self.age_days)
        if self.age_years is not None and self.age_years >= 0:
            return float(self.age_years) * _DAYS_PER_YEAR
        return None


@dataclass(frozen=True)
class _AgeBracket:
    min_days: float | None = None
    min_inclusive: bool = True
    max_days: float | None = None
    max_inclusive: bool = True
    is_explicit: bool = False

    def contains(self, age_days: float) -> bool:
        if self.min_days is not None:
            if age_days < self.min_days if self.min_inclusive else age_days <= self.min_days:
                return False
        if self.max_days is not None:
            if age_days > self.max_days if self.max_inclusive else age_days >= self.max_days:
                return False
        return True

    def same_bounds(self, other: _AgeBracket) -> bool:
        return (
            self.min_days == other.min_days
            and self.min_inclusive == other.min_inclusive
            and self.max_days == other.max_days
            and self.max_inclusive == other.max_inclusive
        )


@dataclass(frozen=True)
class _ClauseMeta:
    sex: str | None = None
    age_bracket: _AgeBracket | None = None
    is_pregnant: bool = False
    is_non_pregnant: bool = False
    is_cycle_phase: bool = False
    is_adult_fallback: bool = False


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


def _unit_multiplier_days(unit: str) -> float:
    u = unit.strip().lower()
    if u.startswith("y"):
        return _DAYS_PER_YEAR
    if u.startswith("mo"):
        return _DAYS_PER_MONTH
    if u.startswith("w"):
        return 7.0
    return 1.0


def _strip_age_expressions(text: str) -> str:
    s = _RE_BOUNDED_AGE.sub(" ", text)
    s = _RE_PLUS_AGE.sub(" ", s)
    s = _RE_UPPER_AGE.sub(" ", s)
    s = _RE_LOWER_AGE.sub(" ", s)
    return re.sub(r"\s+", " ", s).strip()


def _extract_age_bracket(text: str) -> _AgeBracket | None:
    clean = (text or "").replace("–", "-").replace("—", "-").strip()

    m_bnd = _RE_BOUNDED_AGE.search(clean)
    if m_bnd:
        lo = _parse_num(m_bnd.group("lo"))
        hi = _parse_num(m_bnd.group("hi"))
        if lo is not None and hi is not None and lo <= hi:
            mult = _unit_multiplier_days(m_bnd.group("unit"))
            hi_whole = hi == int(hi)
            return _AgeBracket(
                min_days=lo * mult,
                min_inclusive=True,
                max_days=(hi + 1) * mult if hi_whole else hi * mult,
                max_inclusive=not hi_whole,
                is_explicit=True,
            )

    m_plus = _RE_PLUS_AGE.search(clean)
    if m_plus:
        lo = _parse_num(m_plus.group("lo"))
        if lo is not None:
            mult = _unit_multiplier_days(m_plus.group("unit"))
            return _AgeBracket(min_days=lo * mult, min_inclusive=True, is_explicit=True)

    m_up = _RE_UPPER_AGE.search(clean)
    if m_up:
        hi = _parse_num(m_up.group("hi"))
        if hi is not None:
            mult = _unit_multiplier_days(m_up.group("unit"))
            raw = m_up.group(0).lower()
            inclusive = any(tok in raw for tok in ("<=", "≤", "less than or equal", "up to", "upto"))
            return _AgeBracket(max_days=hi * mult, max_inclusive=inclusive, is_explicit=True)

    m_lo = _RE_LOWER_AGE.search(clean)
    if m_lo:
        lo = _parse_num(m_lo.group("lo"))
        if lo is not None:
            mult = _unit_multiplier_days(m_lo.group("unit"))
            raw = m_lo.group(0).lower()
            inclusive = any(tok in raw for tok in (">=", "≥", "greater than or equal"))
            return _AgeBracket(min_days=lo * mult, min_inclusive=inclusive, is_explicit=True)

    if _RE_NEWBORN.search(clean):
        return _AgeBracket(min_days=0.0, max_days=28.0, max_inclusive=True)
    if _RE_INFANT.search(clean):
        return _AgeBracket(min_days=0.0, max_days=_DAYS_PER_YEAR, max_inclusive=False)
    if _RE_ADOLESCENT.search(clean):
        return _AgeBracket(min_days=12.0 * _DAYS_PER_YEAR, max_days=18.0 * _DAYS_PER_YEAR, max_inclusive=False)
    if _RE_CHILD.search(clean):
        return _AgeBracket(min_days=0.0, max_days=18.0 * _DAYS_PER_YEAR, max_inclusive=False)
    if _RE_ELDERLY.search(clean):
        return _AgeBracket(min_days=65.0 * _DAYS_PER_YEAR, min_inclusive=True)
    if _RE_ADULT.search(clean):
        return _AgeBracket(min_days=18.0 * _DAYS_PER_YEAR, min_inclusive=True)
    return None


def _extract_sex(text: str, *, allow_short: bool) -> str | None:
    has_male = bool(_RE_MALE_WORD.search(text)) or (allow_short and bool(_RE_SHORT_MALE.search(text)))
    has_female = bool(_RE_FEMALE_WORD.search(text)) or (allow_short and bool(_RE_SHORT_FEMALE.search(text)))
    if has_male and has_female:
        return None
    if has_male:
        return "male"
    if has_female:
        return "female"
    return None


def _extract_meta(clause: RefClause, *, allow_short_sex: bool) -> _ClauseMeta:
    sex = _extract_sex(clause.text, allow_short=allow_short_sex) or _extract_sex(
        clause.context, allow_short=allow_short_sex
    )
    age_bracket = _extract_age_bracket(clause.text) or _extract_age_bracket(clause.context)
    combined = f"{clause.context} {clause.text}"
    is_non_pregnant = bool(_RE_NON_PREGNANT.search(combined))
    is_pregnant = (not is_non_pregnant) and bool(_RE_PREGNANT.search(combined))
    is_cycle_phase = bool(_RE_CYCLE_PHASE.search(combined))
    is_adult_fallback = bool(_RE_ADULT.search(combined))
    return _ClauseMeta(
        sex=sex,
        age_bracket=age_bracket,
        is_pregnant=is_pregnant,
        is_non_pregnant=is_non_pregnant,
        is_cycle_phase=is_cycle_phase,
        is_adult_fallback=is_adult_fallback,
    )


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
    clean_no_age = _strip_age_expressions(clean)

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
        lo = _parse_num(m_lo.group("lo"))
        hi = _parse_num(m_up.group("hi"))
        return None, hi if hi is not None else lo, (hi is not None or lo is not None)

    if _RE_QUAL_REF.match(clean_no_age):
        return None, None, True
    return None, None, False


def _split_with_sex_regex(text: str, split_re: re.Pattern[str]) -> list[str]:
    parts = [re.sub(r"[\s/,;]+$", "", sp.strip()).strip() for sp in split_re.split(text)]
    parts = [sp for sp in parts if sp]
    if len(parts) < 2:
        return [text]
    prefix = ""
    if not _RE_STARTS_WITH_SEX.match(parts[0]):
        prefix = parts.pop(0).rstrip(" :-")
    return [f"{prefix} {sp}".strip() if prefix else sp for sp in parts]


def _split_segment_delimiters(segment_text: str) -> list[str]:
    parts = [p.strip() for p in re.split(r"\|\||;", segment_text) if p.strip()]
    out: list[str] = []
    for p in parts:
        has_word_male = bool(_RE_MALE_WORD.search(p))
        has_word_female = bool(_RE_FEMALE_WORD.search(p))
        has_short_male = bool(_RE_SHORT_MALE.search(p))
        has_short_female = bool(_RE_SHORT_FEMALE.search(p))

        if has_word_male and has_word_female:
            split = _split_with_sex_regex(p, _RE_INLINE_WORD_SEX_SPLIT)
            stage1 = split if len(split) >= 2 else [p]
        elif has_short_male and has_short_female:
            split = _split_with_sex_regex(p, _RE_INLINE_SHORT_SEX_SPLIT)
            stage1 = split if len(split) >= 2 else [p]
        else:
            stage1 = [p]

        for piece in stage1:
            age_split = [s.strip() for s in _RE_INLINE_AGE_SPLIT.split(piece) if s.strip()]
            if len(age_split) >= 2 and all(_extract_age_bracket(s) is not None for s in age_split):
                out.extend(age_split)
            else:
                out.append(piece)
    return out


def split_inline_text(text: str) -> list[RefClause]:
    trimmed = (text or "").strip()
    if not trimmed:
        return []
    return [RefClause(text=piece) for piece in _split_segment_delimiters(trimmed)]


def split_line_clauses(line_boxes: list[dict[str, Any]], gap_pt: float = 30.0) -> list[RefClause]:
    """Split a visual line's boxes into atomic clauses on wide horizontal gaps and || / ; / sex / age delimiters."""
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
    """Collect intact contiguous reference lines below row start_idx."""
    n = len(visual_lines)
    if start_idx + 1 >= n:
        return [], 0

    def _line_text(boxes: list[dict[str, Any]]) -> str:
        return " ".join(
            str(b["text"]).strip() for b in sorted(boxes, key=lambda x: float(x["left"])) if str(b["text"]).strip()
        )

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
            elif saw_ref_cue or _has_range_or_tier_signal(txt) or _RE_SUBHEADER_ONLY.match(txt):
                mode = "full_width"
            else:
                break

        if mode == "same_col":
            if not _in_ref_col(boxes):
                break
        else:
            if len(txt) > 95 and not _has_range_or_tier_signal(txt) and "||" not in txt:
                break
            if not _has_range_or_tier_signal(txt) and not _RE_SUBHEADER_ONLY.match(txt) and not saw_ref_cue:
                break

        collected_lines.append(boxes)
        prev_y = cur_y
        consumed += 1

    if not collected_lines:
        return [], 0

    all_clauses: list[RefClause] = []
    sub_headers: list[RefClause] = []
    for line_boxes in collected_lines:
        row_clauses = split_line_clauses(line_boxes, gap_pt=30.0)
        for cl in row_clauses:
            _, _, ok = parse_single_range_expr(cl.text)
            if not ok and (len(cl.text) <= 45) and (_RE_SUBHEADER_ONLY.match(cl.text) or not any(ch.isdigit() for ch in cl.text)):
                sub_headers.append(cl)
                continue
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
    if any(
        kw in low
        for kw in (
            "ada guideline",
            "guidance for",
            "male:",
            "female:",
            "normal",
            "sufficiency",
            "deficiency",
            "prediabetic",
            "diabetic",
            "low risk",
            "good control",
        )
    ):
        return True
    return False


def _score_base_keywords(clause: RefClause) -> float:
    low = f"{clause.context} {clause.text}".lower()
    score = 0.0
    for kw, w in _POS_KEYWORDS:
        if kw in low:
            score += w
    for kw, w in _NEG_KEYWORDS:
        if kw in low:
            if kw in ("diabetic", "diabetes") and ("non-diabetic" in low or "non diabetic" in low):
                continue
            if kw == "low:" and "low risk" in low:
                continue
            score += w
    if "insufficiency" in low:
        score -= 4.0
    return score


def _has_distinct_ranges(ranges: list[tuple[float | None, float | None]]) -> bool:
    if len(ranges) < 2:
        return False
    first = ranges[0]
    return any(r != first for r in ranges[1:])


def parse_inline_reference(
    text: str,
    *,
    patient: PatientDemographics | None = None,
) -> tuple[float | None, float | None, str | None, bool]:
    """Parse a single-line reference cell, splitting inline demographic clauses when present."""
    clauses = split_inline_text(text)
    if not clauses:
        return None, None, None, False
    if len(clauses) >= 2:
        return parse_reference_clauses(clauses, patient=patient)
    lo, hi, ok = parse_single_range_expr(clauses[0].text)
    if not ok:
        return None, None, None, False
    meta = _extract_meta(clauses[0], allow_short_sex=False)
    patient_sex = patient.normalized_sex() if patient else None
    patient_age_days = patient.resolved_age_days() if patient else None
    incompatible = False
    if patient_sex is not None:
        if meta.sex is not None and meta.sex != patient_sex:
            incompatible = True
        if patient_sex == "male" and (meta.is_pregnant or meta.is_cycle_phase):
            incompatible = True
    if patient_age_days is not None and meta.age_bracket is not None and not meta.age_bracket.contains(patient_age_days):
        incompatible = True
    return lo, hi, text.strip(), incompatible


def parse_reference_clauses(
    clauses: list[RefClause],
    *,
    patient: PatientDemographics | None = None,
) -> tuple[float | None, float | None, str | None, bool]:
    """Select the matching reference clause using optional patient demographics."""
    has_any_short_male = any(_RE_SHORT_MALE.search(f"{c.context} {c.text}") for c in clauses)
    has_any_short_female = any(_RE_SHORT_FEMALE.search(f"{c.context} {c.text}") for c in clauses)
    allow_short_sex = has_any_short_male and has_any_short_female

    patient_sex = patient.normalized_sex() if patient else None
    patient_age_days = patient.resolved_age_days() if patient else None

    candidates: list[tuple[float, RefClause, float | None, float | None, _ClauseMeta, bool]] = []
    for cl in clauses:
        lo, hi, ok = parse_single_range_expr(cl.text)
        if not ok:
            continue
        meta = _extract_meta(cl, allow_short_sex=allow_short_sex)
        score = _score_base_keywords(cl)
        incompatible = False

        if patient_sex is not None:
            if meta.sex is not None:
                if meta.sex == patient_sex:
                    score += 4.0
                else:
                    incompatible = True
            if patient_sex == "male" and (meta.is_pregnant or meta.is_cycle_phase):
                incompatible = True

        if patient_age_days is not None and meta.age_bracket is not None:
            if meta.age_bracket.contains(patient_age_days):
                if meta.age_bracket.is_explicit:
                    score += 5.0
                elif meta.is_adult_fallback:
                    score += 4.0
                else:
                    score += 4.5
            else:
                incompatible = True
        elif patient_age_days is None and meta.is_adult_fallback:
            score += 1.5

        if patient_sex != "male":
            if meta.is_non_pregnant:
                score += 2.0
            elif meta.is_pregnant:
                score -= 2.0

        candidates.append((score, cl, lo, hi, meta, incompatible))

    if not candidates:
        return None, None, None, False

    compatible = [c for c in candidates if not c[5]]
    all_incompatible = not compatible
    pool = list(candidates) if all_incompatible else compatible
    pool.sort(key=lambda item: item[0], reverse=True)
    best_score, best_cl, best_lo, best_hi, _, _ = pool[0]

    is_ambiguous = all_incompatible

    if not is_ambiguous and patient_sex is None:
        male_ranges = [(c[2], c[3]) for c in pool if c[4].sex == "male"]
        female_ranges = [(c[2], c[3]) for c in pool if c[4].sex == "female"]
        if male_ranges and female_ranges and _has_distinct_ranges(male_ranges + female_ranges):
            is_ambiguous = True

    if not is_ambiguous and patient_age_days is None:
        aged = [c for c in pool if c[4].age_bracket is not None]
        if len(aged) >= 2:
            distinct_brackets: list[_AgeBracket] = []
            for c in aged:
                br = c[4].age_bracket
                if br is not None and not any(b.same_bounds(br) for b in distinct_brackets):
                    distinct_brackets.append(br)
            if len(distinct_brackets) >= 2 and _has_distinct_ranges([(c[2], c[3]) for c in aged]):
                is_ambiguous = True

    if not is_ambiguous and patient_sex != "male":
        preg_ranges = [(c[2], c[3]) for c in pool if c[4].is_pregnant]
        non_preg_ranges = [(c[2], c[3]) for c in pool if not c[4].is_pregnant]
        if preg_ranges and non_preg_ranges and _has_distinct_ranges(preg_ranges + non_preg_ranges):
            is_ambiguous = True

    if not is_ambiguous and patient_sex != "male":
        cycle_ranges = [(c[2], c[3]) for c in pool if c[4].is_cycle_phase]
        if len(cycle_ranges) >= 2 and _has_distinct_ranges(cycle_ranges):
            is_ambiguous = True

    if not is_ambiguous and len(pool) >= 2:
        second_score, _, s_lo, s_hi, _, _ = pool[1]
        if (best_lo, best_hi) != (s_lo, s_hi) and (best_score - second_score) <= 0.6 and best_score < 2.5:
            is_ambiguous = True

    return best_lo, best_hi, best_cl.text, is_ambiguous
