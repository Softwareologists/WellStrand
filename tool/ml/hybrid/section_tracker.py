"""Stage 0: repeat header/footer stripping, page gating, and clinical section/specimen tracking."""

from __future__ import annotations

import re
from typing import Any

from features.box_features import build_doc_repeat_index

_CLINICAL_SECTION_PATTERNS: tuple[tuple[str, str], ...] = (
    (r"\b(?:complete\s+blood\s+count|cbc|complete\s+hemogram|haemogram|hemogram)\b", "CBC"),
    (r"\b(?:differential\s+(?:leucocyte|leukocyte|wbc)?\s*count|dlc)\b", "CBC Differential"),
    (r"\b(?:blood\s+counts?|absolute\s+(?:leucocyte|leukocyte|wbc)\s+count|rbc\s+(?:and|&)\s+platelet|erythrocyte\s+indices)\b", "Hematology"),
    (r"\b(?:haematology|hematology)\b", "Hematology"),
    (r"\b(?:urinalysis|urine\s+(?:routine|examination|analysis|microscopy|complete))\b", "Urinalysis"),
    (r"\b(?:lipid\s+(?:profile|panel|screen)|lipids?)\b", "Lipid Profile"),
    (r"\b(?:liver\s+function|hepatic\s+function|\blft\b)\b", "Liver Function"),
    (r"\b(?:kidney\s+function|renal\s+function|\bkft\b|\brft\b)\b", "Renal Function"),
    (r"\b(?:thyroid\s+(?:profile|function|panel)|\btft\b)\b", "Thyroid Profile"),
    (r"\b(?:diabetes|glyc[ae]mic|blood\s+sugar|glucose\s+(?:profile|panel)|hba1c)\b", "Diabetes"),
    (r"\b(?:iron\s+(?:profile|studies|panel|deficiency))\b", "Iron Studies"),
    (r"\b(?:vitamin\s+(?:profile|panel|studies)|vitamins?)\b", "Vitamins"),
    (r"\b(?:electrolytes?|electrolyte\s+panel)\b", "Electrolytes"),
    (r"\b(?:cardiac\s+(?:markers?|risk|profile|panel))\b", "Cardiac"),
    (r"\b(?:coagulation|clotting|pt\s*/\s*inr)\b", "Coagulation"),
    (r"\b(?:serology|immunology|autoimmune|infectious|viral\s+markers?)\b", "Serology"),
    (r"\b(?:microbiology|culture)\b", "Microbiology"),
    (r"\b(?:stool\s+(?:routine|examination|analysis)|faecal|fecal)\b", "Stool Analysis"),
    (r"\b(?:biochemistry|clinical\s+chemistry|basic\s+metabolic|comprehensive\s+metabolic|\bbmp\b|\bcmp\b|metabolic\s+panel)\b", "Biochemistry"),
    (r"\b(?:inflammatory\s+markers?)\b", "Inflammation"),
    (r"\b(?:hormone\s+(?:profile|panel)|endocrin(?:ology|e))\b", "Endocrinology"),
)

_COMPILED_SECTIONS: tuple[tuple[re.Pattern[str], str], ...] = tuple(
    (re.compile(pat, re.IGNORECASE), label) for pat, label in _CLINICAL_SECTION_PATTERNS
)

_RE_TABLE_HEADER_TOKENS = re.compile(
    r"\b(?:test\s*name|analyte|parameter|investigation|component|result|results|value|observed|unit|units|bio\.?\s*ref|reference|interval|range|technology|method|flag)\b",
    re.IGNORECASE,
)
_RE_QUAL_HINT = re.compile(
    r"\b(?:negative|positive|not\s+detected|non-?reactive|reactive|absent|present|clear|pale\s+yellow|amber|straw|normal|nil|trace|cloudy|turbid)\b",
    re.IGNORECASE,
)
_RE_SAMPLE_TYPE = re.compile(
    r"(?:sample\s*type|specimen|source|material)\s*[:|\-]\s*([A-Za-z0-9 ,/\-]{2,40})",
    re.IGNORECASE,
)
_RE_NOISE_SECTION = re.compile(
    r"\b(?:cin\s*u\d|ulr|pvt\.?\s*ltd|limited|hospital\s+road|bengaluru|mumbai|delhi|kolkata|chennai|icici|lombard|nabl|cap\s+accredited|page\s+\d|barcode|address|phone|tel|fax|email|website|www\.|http)\b",
    re.IGNORECASE,
)
_RE_NUMERIC_RESULT = re.compile(r"(?:^|\s)(?:[<>]=?|[≤≥])?\s*\d{1,3}(?:,\d{3})*(?:\.\d+)?(?:\s|$|%|[a-zA-Z/])")


def _norm_box_text(text: str) -> str:
    return re.sub(r"\s+", " ", (text or "").strip().lower())


def filter_repeated_boxes(
    pages: list[dict[str, Any]],
    repeat_index: dict[str, list[tuple[int, float]]] | None = None,
) -> list[dict[str, Any]]:
    """Strip repeated header/footer boxes and exact-digit repeated address/ID strings.

    Only applies on multi-page docs (>= 3 pages) so single/two-page reports never
    lose legitimate analyte labels that repeat on a summary page.
    """
    n_pages = len(pages)
    if n_pages < 3:
        return pages

    if repeat_index is None:
        repeat_index = build_doc_repeat_index(pages)

    filtered_pages: list[dict[str, Any]] = []
    for p in pages:
        boxes = p.get("boxes") or []
        h = max(float(p.get("height", 1.0)), 1.0)
        keep: list[dict[str, Any]] = []
        for b in boxes:
            txt = str(b.get("text", "")).strip()
            key = _norm_box_text(txt)
            if not key or len(key) < 2:
                keep.append(b)
                continue
            occs = repeat_index.get(key) or ()
            distinct_pages = {pn for pn, _ in occs}
            frac = len(distinct_pages) / n_pages
            y_norm = float(b["top"]) / h
            in_band = y_norm < 0.14 or y_norm > 0.88
            has_digits = any(ch.isdigit() for ch in key)
            # Drop repeated header/footer chrome or exact-digit IDs/PINs/CIN/ULR across >= 3 pages.
            if len(distinct_pages) >= 3 and (
                (in_band and frac >= 0.4)
                or (has_digits and frac >= 0.5 and len(key) >= 4)
            ):
                continue
            keep.append(b)
        filtered_pages.append({**p, "boxes": keep})
    return filtered_pages


_RE_NEGATIVE_PAGE_CUE = re.compile(
    r"\b(?:current\s+medications?|medications?|prescription|dosage|frequency|risk\s+category|risk\s+stratification|cardiovascular\s+risk|interpretation\s+guide|billing|invoice|terms\s+and\s+conditions|disclaimer|patient\s+instructions)\b",
    re.IGNORECASE,
)


def infer_specimen_from_text(text: str) -> str:
    low = (text or "").lower()
    if not low:
        return "unknown"
    if any(k in low for k in ("urinalysis", "urine", "/hpf", "/lpf", "dipstick", "midstream")):
        return "urine"
    if any(k in low for k in ("stool", "faecal", "fecal")):
        return "stool"
    if any(
        k in low
        for k in (
            "whole blood",
            "edta",
            "cbc",
            "hemogram",
            "haemogram",
            "hematology",
            "haematology",
            "hba1c",
            "esr",
            "serum",
            "plasma",
            "biochemistry",
            "lft",
            "kft",
            "rft",
            "lipid",
            "thyroid",
            "liver function",
            "renal function",
            "kidney function",
            "electrolyte",
            "vitamin",
            "iron",
        )
    ):
        return "blood"
    return "unknown"


def match_clinical_section(line_text: str) -> str | None:
    """Return a clean whitelisted clinical section label if line_text is a panel header."""
    s = (line_text or "").strip()
    if not s or len(s) > 95:
        return None
    if _RE_NOISE_SECTION.search(s):
        return None
    # Reject narrative sentences or lines with numeric measurement values.
    words = s.split()
    if len(words) > 12:
        return None
    if re.search(r"\b\d+(?:\.\d+)?\s*(?:mg/dl|g/dl|u/l|iu/l|mmol/l|%|fl|pg|ng/ml|pg/ml|umol/l|mm/hr)\b", s, re.IGNORECASE):
        return None
    if re.match(r"^(?:method|note|comment|interpretation|clinical\s+significance|please\s+correlate|bio\.?\s*ref|ref(?:erence)?)\b", s, re.IGNORECASE):
        return None
    for rx, label in _COMPILED_SECTIONS:
        if rx.search(s):
            return label
    return None


def is_table_header_line(line_text: str) -> bool:
    s = (line_text or "").strip()
    if not s:
        return False
    hits = {m.group(0).lower().replace(" ", "") for m in _RE_TABLE_HEADER_TOKENS.finditer(s)}
    return len(hits) >= 2


def is_likely_non_lab_page(lines: list[str]) -> bool:
    """Fast gate: skip only pages with no table header, no clinical section, and <2 result-like lines."""
    if not lines:
        return True
    has_header = False
    has_section = False
    has_neg_cue = False
    candidate_lines = 0
    for ln in lines:
        s = ln.strip()
        if not s:
            continue
        if is_table_header_line(s):
            has_header = True
            break
        if _RE_NEGATIVE_PAGE_CUE.search(s):
            has_neg_cue = True
        if match_clinical_section(s) is not None:
            has_section = True
        if len(s) <= 120 and (_RE_NUMERIC_RESULT.search(s) or _RE_QUAL_HINT.search(s)):
            if re.search(r"[A-Za-z]{2,}", s) and not _RE_NOISE_SECTION.search(s):
                candidate_lines += 1
    if has_header:
        return False
    if has_neg_cue:
        return True
    if has_section and candidate_lines >= 1:
        return False
    return candidate_lines < 2


def detect_page_sections_and_specimen(lines: list[str]) -> tuple[list[str | None], str]:
    """Per-page section and specimen tracker; resets on every page break (no cross-page bleed).

    Returns:
        (line_sections, page_specimen)
    """
    page_specimen = "unknown"
    line_sections: list[str | None] = []
    cur_section: str | None = None

    for ln in lines:
        s = ln.strip()
        m_sp = _RE_SAMPLE_TYPE.search(s)
        if m_sp and page_specimen == "unknown":
            sp = infer_specimen_from_text(m_sp.group(1))
            if sp != "unknown":
                page_specimen = sp
        sec = match_clinical_section(s)
        if sec is not None:
            cur_section = sec
            if page_specimen == "unknown":
                sp = infer_specimen_from_text(sec)
                if sp != "unknown":
                    page_specimen = sp
        line_sections.append(cur_section)

    if page_specimen == "unknown":
        joined_top = " ".join(lines[:20])
        page_specimen = infer_specimen_from_text(joined_top)

    return line_sections, page_specimen
