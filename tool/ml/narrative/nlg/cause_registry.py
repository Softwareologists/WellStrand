"""Typed semantic cause registry and MedlinePlus correlation index.

Stores semantic IDs and structured lexical specs (never prose sentences and
never cached mutable pyrealb objects).
"""

from __future__ import annotations

import gzip
import json
import re
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Any

from narrative.nlg.schema import CauseId


@dataclass(frozen=True)
class CauseSpec:
    cause_id: CauseId
    priority: int
    panel_names: tuple[str, ...]
    # Structured lexical tokens: tuple of (pos, lemma_or_literal) pairs.
    # Built into fresh pyrealb NP objects by factory functions in realizer.py.
    summary_np_spec: tuple[tuple[str, str], ...]
    domain_np_spec: tuple[tuple[str, str], ...]
    plain_label: str


CAUSE_REGISTRY: dict[CauseId, CauseSpec] = {
    CauseId.RENAL_FILTRATION: CauseSpec(
        cause_id=CauseId.RENAL_FILTRATION,
        priority=1,
        panel_names=("Kidney Function",),
        summary_np_spec=(("Q", "kidney"), ("N", "function")),
        domain_np_spec=(("Q", "kidney"), ("N", "function")),
        plain_label="kidney function",
    ),
    CauseId.ELECTROLYTE_FLUID: CauseSpec(
        cause_id=CauseId.ELECTROLYTE_FLUID,
        priority=2,
        panel_names=("Kidney Function", "Electrolytes"),
        summary_np_spec=(("Q", "electrolyte"), ("N", "level.p")),
        domain_np_spec=(("Q", "electrolyte"), ("N", "level.p")),
        plain_label="electrolyte levels",
    ),
    CauseId.HEMATOLOGIC_CELLS: CauseSpec(
        cause_id=CauseId.HEMATOLOGIC_CELLS,
        priority=3,
        panel_names=("Complete Blood Count",),
        summary_np_spec=(("Q", "blood"), ("Q", "cell"), ("N", "level.p")),
        domain_np_spec=(("Q", "blood"), ("Q", "cell"), ("N", "level.p")),
        plain_label="blood cell levels",
    ),
    CauseId.GLYCEMIC_CONTROL: CauseSpec(
        cause_id=CauseId.GLYCEMIC_CONTROL,
        priority=4,
        panel_names=("Blood Sugar & Metabolic",),
        summary_np_spec=(("Q", "blood"), ("N", "sugar")),
        domain_np_spec=(("Q", "blood"), ("N", "sugar")),
        plain_label="blood sugar",
    ),
    CauseId.HEPATIC_FUNCTION: CauseSpec(
        cause_id=CauseId.HEPATIC_FUNCTION,
        priority=5,
        panel_names=("Liver Function",),
        summary_np_spec=(("Q", "liver"), ("N", "marker.p")),
        domain_np_spec=(("Q", "liver"), ("N", "function")),
        plain_label="liver markers",
    ),
    CauseId.LIPID_METABOLISM: CauseSpec(
        cause_id=CauseId.LIPID_METABOLISM,
        priority=6,
        panel_names=("Lipid Profile",),
        summary_np_spec=(("Q", "cholesterol"), ("N", "level.p")),
        domain_np_spec=(("Q", "cholesterol and blood"), ("Q", "fats")),
        plain_label="cholesterol levels",
    ),
    CauseId.THYROID_REGULATION: CauseSpec(
        cause_id=CauseId.THYROID_REGULATION,
        priority=7,
        panel_names=("Thyroid Panel",),
        summary_np_spec=(("Q", "thyroid"), ("N", "hormone.p")),
        domain_np_spec=(("Q", "thyroid"), ("N", "function")),
        plain_label="thyroid hormones",
    ),
    CauseId.URINARY_FINDINGS: CauseSpec(
        cause_id=CauseId.URINARY_FINDINGS,
        priority=8,
        panel_names=("Urine Analysis",),
        summary_np_spec=(("Q", "urine test"), ("N", "result.p")),
        domain_np_spec=(("Q", "urine testing"),),
        plain_label="urine test results",
    ),
    CauseId.OTHER_CLINICAL: CauseSpec(
        cause_id=CauseId.OTHER_CLINICAL,
        priority=99,
        panel_names=("Other Results",),
        summary_np_spec=(("Q", "other lab"), ("N", "result.p")),
        domain_np_spec=(("Q", "other lab"), ("N", "result.p")),
        plain_label="other lab results",
    ),
}

# Atomic layperson appositive glosses keyed by canonical LOINC code.
# Self-explanatory markers intentionally omit an entry (return None).
METRIC_GLOSS_BY_CODE: dict[str, str] = {
    "2160-0": "a kidney filtering marker",
    "33914-3": "a kidney filtering rate",
    "98979-8": "a kidney filtering rate",
    "62238-1": "a kidney filtering rate",
    "48643-1": "a kidney filtering rate",
    "48642-3": "a kidney filtering rate",
    "3094-0": "a kidney waste marker",
    "1742-6": "a liver enzyme",
    "1920-8": "a liver enzyme",
    "6768-6": "a liver and bone enzyme",
    "1975-2": "a liver pigment marker",
    "1968-7": "a liver pigment marker",
    "718-7": "an oxygen-carrying blood protein",
    "6690-2": "your immune cells",
    "777-3": "a blood-clotting cell count",
    "4548-4": "an average blood sugar marker",
    "17856-6": "an average blood sugar marker",
    "2085-9": "the protective cholesterol",
    "2571-8": "a type of blood fat",
    "3016-3": "a thyroid-regulating hormone",
    "3024-7": "a thyroid hormone",
    "3051-0": "a thyroid hormone",
    "2823-3": "an electrolyte",
    "2951-2": "an electrolyte",
}

METRIC_GLOSS_BY_NAME: dict[str, str] = {
    "creatinine": "a kidney filtering marker",
    "egfr": "a kidney filtering rate",
    "bun": "a kidney waste marker",
    "alt": "a liver enzyme",
    "ast": "a liver enzyme",
    "alp": "a liver and bone enzyme",
    "alkaline phosphatase": "a liver and bone enzyme",
    "total bilirubin": "a liver pigment marker",
    "direct bilirubin": "a liver pigment marker",
    "hemoglobin": "an oxygen-carrying blood protein",
    "white blood cell count": "your immune cells",
    "wbc": "your immune cells",
    "platelet count": "a blood-clotting cell count",
    "platelets": "a blood-clotting cell count",
    "hemoglobin a1c": "an average blood sugar marker",
    "hba1c": "an average blood sugar marker",
    "hdl cholesterol": "the protective cholesterol",
    "triglycerides": "a type of blood fat",
    "tsh": "a thyroid-regulating hormone",
    "free t4": "a thyroid hormone",
    "potassium": "an electrolyte",
    "sodium": "an electrolyte",
}


def resolve_metric_gloss(canonical_code: str, test_name: str) -> str | None:
    """Return a short atomic layperson noun-phrase gloss, or None if self-explanatory."""
    if canonical_code and canonical_code in METRIC_GLOSS_BY_CODE:
        return METRIC_GLOSS_BY_CODE[canonical_code]
    return METRIC_GLOSS_BY_NAME.get(test_name.strip().lower())

# Curated multi-cause mapping keyed by canonical LOINC code.
# Ordering encodes primary cause first.
LOINC_CAUSE_MAP: dict[str, tuple[CauseId, ...]] = {
    # Kidney Function
    "2160-0": (CauseId.RENAL_FILTRATION,),  # Creatinine
    "33914-3": (CauseId.RENAL_FILTRATION,),  # eGFR
    "98979-8": (CauseId.RENAL_FILTRATION,),  # eGFR
    "62238-1": (CauseId.RENAL_FILTRATION,),  # eGFR
    "48643-1": (CauseId.RENAL_FILTRATION,),  # eGFR
    "48642-3": (CauseId.RENAL_FILTRATION,),  # eGFR
    "3094-0": (CauseId.RENAL_FILTRATION,),  # BUN
    # Electrolytes (shared with renal filtration for Edge Case #1 set-cover)
    "2823-3": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),  # Potassium
    "2951-2": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),  # Sodium
    "2075-0": (CauseId.ELECTROLYTE_FLUID,),  # Chloride
    "2028-9": (CauseId.ELECTROLYTE_FLUID,),  # CO2 / Bicarbonate
    # Liver Function
    "1742-6": (CauseId.HEPATIC_FUNCTION,),  # ALT
    "1920-8": (CauseId.HEPATIC_FUNCTION,),  # AST
    "6768-6": (CauseId.HEPATIC_FUNCTION,),  # ALP
    "1975-2": (CauseId.HEPATIC_FUNCTION, CauseId.HEMATOLOGIC_CELLS),  # Total Bilirubin
    "1968-7": (CauseId.HEPATIC_FUNCTION,),  # Direct Bilirubin
    # Blood Sugar & Metabolic
    "2345-7": (CauseId.GLYCEMIC_CONTROL,),  # Fasting Glucose
    "2339-0": (CauseId.GLYCEMIC_CONTROL,),  # Glucose
    "4548-4": (CauseId.GLYCEMIC_CONTROL,),  # Hemoglobin A1c
    "17856-6": (CauseId.GLYCEMIC_CONTROL,),  # Hemoglobin A1c
    # Lipid Profile
    "2093-3": (CauseId.LIPID_METABOLISM,),  # Total Cholesterol
    "13457-7": (CauseId.LIPID_METABOLISM,),  # LDL (calc)
    "2089-1": (CauseId.LIPID_METABOLISM,),  # LDL (direct)
    "2085-9": (CauseId.LIPID_METABOLISM,),  # HDL
    "2571-8": (CauseId.LIPID_METABOLISM,),  # Triglycerides
    "43396-1": (CauseId.LIPID_METABOLISM,),  # Non-HDL
    "9830-1": (CauseId.LIPID_METABOLISM,),  # Total/HDL ratio
    # Complete Blood Count
    "718-7": (CauseId.HEMATOLOGIC_CELLS,),  # Hemoglobin
    "6690-2": (CauseId.HEMATOLOGIC_CELLS,),  # WBC
    "777-3": (CauseId.HEMATOLOGIC_CELLS,),  # Platelet Count
    "4544-3": (CauseId.HEMATOLOGIC_CELLS,),  # Hematocrit
    "789-8": (CauseId.HEMATOLOGIC_CELLS,),  # RBC
    # Thyroid Panel
    "3016-3": (CauseId.THYROID_REGULATION,),  # TSH
    "3024-7": (CauseId.THYROID_REGULATION,),  # Free T4
    "3051-0": (CauseId.THYROID_REGULATION,),  # Free T3
    # Urine Analysis (multi-cause for Edge Case #1 set-cover)
    "5792-7": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),  # Urine Glucose
    "5797-6": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),  # Urine Ketones
    "5804-0": (CauseId.URINARY_FINDINGS, CauseId.RENAL_FILTRATION),  # Urine Protein
    "5794-3": (CauseId.URINARY_FINDINGS,),  # Urine Blood
    "5802-4": (CauseId.URINARY_FINDINGS,),  # Urine Nitrite
}

NAME_CAUSE_FALLBACKS: dict[str, tuple[CauseId, ...]] = {
    "creatinine": (CauseId.RENAL_FILTRATION,),
    "egfr": (CauseId.RENAL_FILTRATION,),
    "bun": (CauseId.RENAL_FILTRATION,),
    "potassium": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "sodium": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "alt": (CauseId.HEPATIC_FUNCTION,),
    "ast": (CauseId.HEPATIC_FUNCTION,),
    "alp": (CauseId.HEPATIC_FUNCTION,),
    "alkaline phosphatase": (CauseId.HEPATIC_FUNCTION,),
    "total bilirubin": (CauseId.HEPATIC_FUNCTION, CauseId.HEMATOLOGIC_CELLS),
    "direct bilirubin": (CauseId.HEPATIC_FUNCTION,),
    "fasting glucose": (CauseId.GLYCEMIC_CONTROL,),
    "glucose": (CauseId.GLYCEMIC_CONTROL,),
    "hemoglobin a1c": (CauseId.GLYCEMIC_CONTROL,),
    "hba1c": (CauseId.GLYCEMIC_CONTROL,),
    "total cholesterol": (CauseId.LIPID_METABOLISM,),
    "ldl cholesterol": (CauseId.LIPID_METABOLISM,),
    "hdl cholesterol": (CauseId.LIPID_METABOLISM,),
    "triglycerides": (CauseId.LIPID_METABOLISM,),
    "hemoglobin": (CauseId.HEMATOLOGIC_CELLS,),
    "white blood cell count": (CauseId.HEMATOLOGIC_CELLS,),
    "wbc": (CauseId.HEMATOLOGIC_CELLS,),
    "platelet count": (CauseId.HEMATOLOGIC_CELLS,),
    "platelets": (CauseId.HEMATOLOGIC_CELLS,),
    "tsh": (CauseId.THYROID_REGULATION,),
    "free t4": (CauseId.THYROID_REGULATION,),
    "urine glucose": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),
    "urine ketones": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),
    "urine protein": (CauseId.URINARY_FINDINGS, CauseId.RENAL_FILTRATION),
    "urine blood": (CauseId.URINARY_FINDINGS,),
    "urine nitrite": (CauseId.URINARY_FINDINGS,),
}

PANEL_CAUSE_FALLBACK: dict[str, CauseId] = {
    "Kidney Function": CauseId.RENAL_FILTRATION,
    "Liver Function": CauseId.HEPATIC_FUNCTION,
    "Blood Sugar & Metabolic": CauseId.GLYCEMIC_CONTROL,
    "Lipid Profile": CauseId.LIPID_METABOLISM,
    "Complete Blood Count": CauseId.HEMATOLOGIC_CELLS,
    "Thyroid Panel": CauseId.THYROID_REGULATION,
    "Urine Analysis": CauseId.URINARY_FINDINGS,
}

# Strict word-boundary regexes to avoid substring false positives
# (e.g. "alt" in "health", "ast" in "fasting").
_CAUSE_TEXT_PATTERNS: dict[CauseId, re.Pattern[str]] = {
    CauseId.RENAL_FILTRATION: re.compile(
        r"\b(?:kidney|kidneys|renal|creatinine|egfr|gfr|bun|urea)\b", re.IGNORECASE
    ),
    CauseId.HEPATIC_FUNCTION: re.compile(
        r"\b(?:liver|hepatic|bilirubin|alt|ast|alp|alkaline phosphatase)\b", re.IGNORECASE
    ),
    CauseId.GLYCEMIC_CONTROL: re.compile(
        r"\b(?:blood glucose|blood sugar|a1c|hba1c|prediabetes|diabetes)\b", re.IGNORECASE
    ),
    CauseId.LIPID_METABOLISM: re.compile(
        r"\b(?:cholesterol|lipid|lipids|triglyceride|triglycerides|ldl|hdl)\b", re.IGNORECASE
    ),
    CauseId.HEMATOLOGIC_CELLS: re.compile(
        r"\b(?:complete blood count|cbc|hemoglobin|white blood|red blood|platelet|platelets|hematocrit)\b",
        re.IGNORECASE,
    ),
    CauseId.THYROID_REGULATION: re.compile(
        r"\b(?:thyroid|tsh|thyroxine|t4|t3)\b", re.IGNORECASE
    ),
    CauseId.ELECTROLYTE_FLUID: re.compile(
        r"\b(?:electrolyte|electrolytes|potassium|sodium|fluid imbalance|dehydration)\b", re.IGNORECASE
    ),
    CauseId.URINARY_FINDINGS: re.compile(
        r"\b(?:urine|urinalysis|ketones|protein in urine|blood in urine)\b", re.IGNORECASE
    ),
}

_TEST_MENTION_PATTERNS: dict[str, re.Pattern[str]] = {
    "2160-0": re.compile(r"\bcreatinine\b", re.IGNORECASE),
    "33914-3": re.compile(r"\begfr\b|\bgfr\b", re.IGNORECASE),
    "98979-8": re.compile(r"\begfr\b|\bgfr\b", re.IGNORECASE),
    "62238-1": re.compile(r"\begfr\b|\bgfr\b", re.IGNORECASE),
    "3094-0": re.compile(r"\bbun\b|\bblood urea nitrogen\b", re.IGNORECASE),
    "2823-3": re.compile(r"\bpotassium\b", re.IGNORECASE),
    "2951-2": re.compile(r"\bsodium\b", re.IGNORECASE),
    "1742-6": re.compile(r"\balt\b|\balanine aminotransferase\b", re.IGNORECASE),
    "1920-8": re.compile(r"\bast\b|\baspartate aminotransferase\b", re.IGNORECASE),
    "6768-6": re.compile(r"\balkaline phosphatase\b|\balp\b", re.IGNORECASE),
    "1975-2": re.compile(r"\bbilirubin\b", re.IGNORECASE),
    "2345-7": re.compile(r"\bblood glucose\b|\bfasting glucose\b|\bblood sugar\b", re.IGNORECASE),
    "4548-4": re.compile(r"\ba1c\b|\bhba1c\b|\bhemoglobin a1c\b", re.IGNORECASE),
    "17856-6": re.compile(r"\ba1c\b|\bhba1c\b|\bhemoglobin a1c\b", re.IGNORECASE),
    "2093-3": re.compile(r"\btotal cholesterol\b|\bcholesterol\b", re.IGNORECASE),
    "13457-7": re.compile(r"\bldl\b", re.IGNORECASE),
    "2089-1": re.compile(r"\bldl\b", re.IGNORECASE),
    "2085-9": re.compile(r"\bhdl\b", re.IGNORECASE),
    "2571-8": re.compile(r"\btriglycerides?\b", re.IGNORECASE),
    "718-7": re.compile(r"\bhemoglobin\b", re.IGNORECASE),
    "6690-2": re.compile(r"\bwhite blood\b|\bwbc\b", re.IGNORECASE),
    "777-3": re.compile(r"\bplatelets?\b", re.IGNORECASE),
    "3016-3": re.compile(r"\btsh\b", re.IGNORECASE),
    "3024-7": re.compile(r"\bfree t4\b|\bthyroxine\b|\bt4\b", re.IGNORECASE),
    "5792-7": re.compile(r"\bglucose in urine\b|\burine glucose\b", re.IGNORECASE),
    "5797-6": re.compile(r"\bketones?\b", re.IGNORECASE),
    "5804-0": re.compile(r"\bprotein in urine\b|\burine protein\b", re.IGNORECASE),
    "5794-3": re.compile(r"\bblood in urine\b|\burine blood\b", re.IGNORECASE),
}


def _default_medlineplus_path() -> Path:
    return Path(__file__).resolve().parents[4] / "assets" / "medlineplus" / "lab_tests.json.gz"


class MedlinePlusIndex:
    """Indexes bundled MedlinePlus lab test pages for grouping and correlation."""

    def __init__(self, data: dict[str, Any] | None = None) -> None:
        raw = data or {}
        self.loinc_to_page: dict[str, str] = {
            str(k): str(v) for k, v in (raw.get("loinc") or {}).items()
        }
        self.pages: dict[str, dict[str, Any]] = dict(raw.get("pages") or {})
        self._page_to_loincs: dict[str, frozenset[str]] = {}
        grouped: dict[str, set[str]] = {}
        for code, pid in self.loinc_to_page.items():
            grouped.setdefault(pid, set()).add(code)
        for pid, codes in grouped.items():
            self._page_to_loincs[pid] = frozenset(codes)

        self._page_causes: dict[str, tuple[CauseId, ...]] = {}
        self._page_mentioned_codes: dict[str, frozenset[str]] = {}
        for pid, page in self.pages.items():
            blob = self._page_blob(page)
            matched_causes = tuple(
                cid
                for cid, pat in _CAUSE_TEXT_PATTERNS.items()
                if pat.search(blob)
            )
            self._page_causes[pid] = matched_causes
            mentioned = frozenset(
                code
                for code, pat in _TEST_MENTION_PATTERNS.items()
                if pat.search(blob)
            )
            self._page_mentioned_codes[pid] = mentioned

    @staticmethod
    def _page_blob(page: dict[str, Any]) -> str:
        # Restrict correlation mining to title + whatIsIt + usedFor + resultsMean.
        parts = (
            str(page.get("title") or ""),
            str(page.get("whatIsIt") or ""),
            str(page.get("usedFor") or ""),
            str(page.get("resultsMean") or ""),
        )
        return "\n".join(parts)

    def page_id_for(self, loinc_code: str) -> str | None:
        return self.loinc_to_page.get(loinc_code)

    def shared_page_peers(self, loinc_code: str) -> frozenset[str]:
        pid = self.loinc_to_page.get(loinc_code)
        if not pid:
            return frozenset()
        return self._page_to_loincs.get(pid, frozenset())

    def infer_causes_from_medlineplus(self, loinc_code: str) -> tuple[CauseId, ...]:
        pid = self.loinc_to_page.get(loinc_code)
        if not pid:
            return ()
        return self._page_causes.get(pid, ())

    def page_mentions_code(self, source_code: str, target_code: str) -> bool:
        pid = self.loinc_to_page.get(source_code)
        if not pid:
            return False
        return target_code in self._page_mentioned_codes.get(pid, frozenset())

    def are_correlated(self, code_a: str, code_b: str) -> bool:
        if not code_a or not code_b or code_a == code_b:
            return False
        pid_a = self.loinc_to_page.get(code_a)
        pid_b = self.loinc_to_page.get(code_b)
        if pid_a and pid_b and pid_a == pid_b:
            return True
        if self.page_mentions_code(code_a, code_b) or self.page_mentions_code(code_b, code_a):
            return True
        return False


@lru_cache(maxsize=2)
def load_medlineplus_index(path_str: str | None = None) -> MedlinePlusIndex:
    path = Path(path_str) if path_str else _default_medlineplus_path()
    if not path.exists():
        return MedlinePlusIndex({})
    try:
        with gzip.open(path, "rt", encoding="utf-8") as fh:
            data = json.load(fh)
        return MedlinePlusIndex(data)
    except (OSError, json.JSONDecodeError):
        return MedlinePlusIndex({})


def resolve_candidate_causes(
    canonical_code: str,
    test_name: str,
    panel: str,
    *,
    mp_index: MedlinePlusIndex | None = None,
) -> tuple[tuple[CauseId, ...], str | None]:
    """Resolve ordered candidate CauseIds and optional MedlinePlus page ID."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()
    page_id = idx.page_id_for(canonical_code) if canonical_code else None

    causes: list[CauseId] = []
    if canonical_code and canonical_code in LOINC_CAUSE_MAP:
        causes.extend(LOINC_CAUSE_MAP[canonical_code])
    else:
        name_l = test_name.strip().lower()
        if name_l in NAME_CAUSE_FALLBACKS:
            causes.extend(NAME_CAUSE_FALLBACKS[name_l])
        elif panel in PANEL_CAUSE_FALLBACK:
            causes.append(PANEL_CAUSE_FALLBACK[panel])
        elif page_id:
            # Only consult MedlinePlus domain heuristics when no curated/panel mapping exists
            # to avoid noisy incidental mentions (e.g. "heart" or "kidney" in unrelated tests).
            inferred = idx.infer_causes_from_medlineplus(canonical_code)
            if inferred:
                causes.append(inferred[0])

    if not causes:
        causes.append(CauseId.OTHER_CLINICAL)

    # Deduplicate while preserving primary-first order.
    deduped = tuple(dict.fromkeys(causes))
    return deduped, page_id
