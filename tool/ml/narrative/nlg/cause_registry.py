"""Typed semantic cause registry, curated MedlinePlus map, and layperson glosses.

Pure Python with zero external dependencies so it ports 1:1 to a static Dart
`Map<String, CauseId>` inside `lib/features/explanations/domain/`.
"""

from __future__ import annotations

import gzip
import json
import re
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Any, Sequence

from narrative.nlg.schema import CauseId, GrammaticalNumber, NormalizedObservation, SummaryArea


@dataclass(frozen=True)
class CauseSpec:
    cause_id: CauseId
    priority: int
    summary_label: str
    summary_number: GrammaticalNumber
    domain_label: str
    has_conjunction: bool = False


CAUSE_REGISTRY: dict[CauseId, CauseSpec] = {
    CauseId.RENAL_FILTRATION: CauseSpec(
        cause_id=CauseId.RENAL_FILTRATION,
        priority=1,
        summary_label="kidney function",
        summary_number=GrammaticalNumber.SINGULAR,
        domain_label="kidney function",
    ),
    CauseId.ELECTROLYTE_FLUID: CauseSpec(
        cause_id=CauseId.ELECTROLYTE_FLUID,
        priority=2,
        summary_label="electrolyte levels",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="electrolyte levels",
    ),
    CauseId.HEMATOLOGIC_CELLS: CauseSpec(
        cause_id=CauseId.HEMATOLOGIC_CELLS,
        priority=3,
        summary_label="blood cell levels",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="blood cell levels",
    ),
    CauseId.GLYCEMIC_CONTROL: CauseSpec(
        cause_id=CauseId.GLYCEMIC_CONTROL,
        priority=4,
        summary_label="blood sugar",
        summary_number=GrammaticalNumber.SINGULAR,
        domain_label="blood sugar",
    ),
    CauseId.HEPATIC_FUNCTION: CauseSpec(
        cause_id=CauseId.HEPATIC_FUNCTION,
        priority=5,
        summary_label="liver markers",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="liver function",
    ),
    CauseId.LIPID_METABOLISM: CauseSpec(
        cause_id=CauseId.LIPID_METABOLISM,
        priority=6,
        summary_label="cholesterol levels",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="cholesterol levels",
    ),
    CauseId.THYROID_REGULATION: CauseSpec(
        cause_id=CauseId.THYROID_REGULATION,
        priority=7,
        summary_label="thyroid hormones",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="thyroid function",
    ),
    CauseId.URINARY_FINDINGS: CauseSpec(
        cause_id=CauseId.URINARY_FINDINGS,
        priority=8,
        summary_label="urine test results",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="urine testing",
    ),
    CauseId.OTHER_CLINICAL: CauseSpec(
        cause_id=CauseId.OTHER_CLINICAL,
        priority=99,
        summary_label="other lab results",
        summary_number=GrammaticalNumber.PLURAL,
        domain_label="other lab results",
    ),
}

# Curated static mapping from MedlinePlus lab-test page IDs to CauseId.
# Eliminates noisy prose-regex hijacking (e.g., Troponin/Vitamin D -> kidney).
MEDLINEPLUS_PAGE_CAUSE_MAP: dict[str, CauseId] = {
    # Renal
    "creatinine-test": CauseId.RENAL_FILTRATION,
    "estimated-glomerular-filtration-rate-egfr-and-gfr-tests": CauseId.RENAL_FILTRATION,
    "bun-blood-urea-nitrogen": CauseId.RENAL_FILTRATION,
    "microalbumin-creatinine-ratio": CauseId.RENAL_FILTRATION,
    # Electrolytes & fluid
    "electrolyte-panel": CauseId.ELECTROLYTE_FLUID,
    "chloride-blood-test": CauseId.ELECTROLYTE_FLUID,
    "carbon-dioxide-co2-in-blood": CauseId.ELECTROLYTE_FLUID,
    "anion-gap-blood-test": CauseId.ELECTROLYTE_FLUID,
    "calcium-blood-test": CauseId.ELECTROLYTE_FLUID,
    "magnesium-blood-test": CauseId.ELECTROLYTE_FLUID,
    "phosphate-in-blood-test": CauseId.ELECTROLYTE_FLUID,
    "osmolality-tests": CauseId.ELECTROLYTE_FLUID,
    # Hepatic
    "alt-blood-test": CauseId.HEPATIC_FUNCTION,
    "ast-test": CauseId.HEPATIC_FUNCTION,
    "alkaline-phosphatase": CauseId.HEPATIC_FUNCTION,
    "bilirubin-blood-test": CauseId.HEPATIC_FUNCTION,
    "gamma-glutamyl-transferase-ggt-test": CauseId.HEPATIC_FUNCTION,
    "liver-function-tests": CauseId.HEPATIC_FUNCTION,
    "albumin-blood-test": CauseId.HEPATIC_FUNCTION,
    "total-protein-and-albumin-globulin-a-g-ratio": CauseId.HEPATIC_FUNCTION,
    "ammonia-levels": CauseId.HEPATIC_FUNCTION,
    # Glycemic
    "blood-glucose-test": CauseId.GLYCEMIC_CONTROL,
    "hemoglobin-a1c-hba1c-test": CauseId.GLYCEMIC_CONTROL,
    # Lipids
    "cholesterol-levels": CauseId.LIPID_METABOLISM,
    "triglycerides-test": CauseId.LIPID_METABOLISM,
    # Hematologic
    "complete-blood-count-cbc": CauseId.HEMATOLOGIC_CELLS,
    "hemoglobin-test": CauseId.HEMATOLOGIC_CELLS,
    "hematocrit-test": CauseId.HEMATOLOGIC_CELLS,
    "white-blood-count-wbc": CauseId.HEMATOLOGIC_CELLS,
    "blood-differential": CauseId.HEMATOLOGIC_CELLS,
    "platelet-tests": CauseId.HEMATOLOGIC_CELLS,
    "mpv-blood-test": CauseId.HEMATOLOGIC_CELLS,
    "red-blood-cell-rbc-count": CauseId.HEMATOLOGIC_CELLS,
    "red-blood-cell-rbc-indices": CauseId.HEMATOLOGIC_CELLS,
    "mcv-mean-corpuscular-volume": CauseId.HEMATOLOGIC_CELLS,
    "rdw-red-cell-distribution-width": CauseId.HEMATOLOGIC_CELLS,
    "blood-smear": CauseId.HEMATOLOGIC_CELLS,
    # Thyroid
    "tsh-thyroid-stimulating-hormone-test": CauseId.THYROID_REGULATION,
    "thyroxine-t4-test": CauseId.THYROID_REGULATION,
    "triiodothyronine-t3-tests": CauseId.THYROID_REGULATION,
    "thyroid-antibody-tests": CauseId.THYROID_REGULATION,
    # Urinary
    "glucose-in-urine-test": CauseId.URINARY_FINDINGS,
    "ketones-in-urine": CauseId.URINARY_FINDINGS,
    "protein-in-urine": CauseId.URINARY_FINDINGS,
    "blood-in-urine": CauseId.URINARY_FINDINGS,
    "nitrites-in-urine": CauseId.URINARY_FINDINGS,
    "bilirubin-in-urine": CauseId.URINARY_FINDINGS,
    "epithelial-cells-in-urine": CauseId.URINARY_FINDINGS,
    "mucus-in-urine": CauseId.URINARY_FINDINGS,
    "urobilinogen-in-urine": CauseId.URINARY_FINDINGS,
}

# Curated multi-cause mapping keyed by canonical LOINC code.
# Ordering encodes primary cause first. Total Bilirubin stays strictly hepatic
# so it is never pulled into CBC alongside high WBC/platelets/hemoglobin.
LOINC_CAUSE_MAP: dict[str, tuple[CauseId, ...]] = {
    # Kidney Function
    "2160-0": (CauseId.RENAL_FILTRATION,),
    "33914-3": (CauseId.RENAL_FILTRATION,),
    "98979-8": (CauseId.RENAL_FILTRATION,),
    "62238-1": (CauseId.RENAL_FILTRATION,),
    "48643-1": (CauseId.RENAL_FILTRATION,),
    "48642-3": (CauseId.RENAL_FILTRATION,),
    "3094-0": (CauseId.RENAL_FILTRATION,),
    # Electrolytes (shared with renal filtration for set-cover)
    "2823-3": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "2951-2": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "2075-0": (CauseId.ELECTROLYTE_FLUID,),
    "2028-9": (CauseId.ELECTROLYTE_FLUID,),
    # Liver Function
    "1742-6": (CauseId.HEPATIC_FUNCTION,),
    "1920-8": (CauseId.HEPATIC_FUNCTION,),
    "6768-6": (CauseId.HEPATIC_FUNCTION,),
    "1975-2": (CauseId.HEPATIC_FUNCTION,),
    "1968-7": (CauseId.HEPATIC_FUNCTION,),
    # Blood Sugar & Metabolic
    "2345-7": (CauseId.GLYCEMIC_CONTROL,),
    "2339-0": (CauseId.GLYCEMIC_CONTROL,),
    "4548-4": (CauseId.GLYCEMIC_CONTROL,),
    "17856-6": (CauseId.GLYCEMIC_CONTROL,),
    # Lipid Profile
    "2093-3": (CauseId.LIPID_METABOLISM,),
    "13457-7": (CauseId.LIPID_METABOLISM,),
    "2089-1": (CauseId.LIPID_METABOLISM,),
    "2085-9": (CauseId.LIPID_METABOLISM,),
    "2571-8": (CauseId.LIPID_METABOLISM,),
    "43396-1": (CauseId.LIPID_METABOLISM,),
    "9830-1": (CauseId.LIPID_METABOLISM,),
    # Complete Blood Count
    "718-7": (CauseId.HEMATOLOGIC_CELLS,),
    "6690-2": (CauseId.HEMATOLOGIC_CELLS,),
    "777-3": (CauseId.HEMATOLOGIC_CELLS,),
    "4544-3": (CauseId.HEMATOLOGIC_CELLS,),
    "789-8": (CauseId.HEMATOLOGIC_CELLS,),
    # Thyroid Panel
    "3016-3": (CauseId.THYROID_REGULATION,),
    "3024-7": (CauseId.THYROID_REGULATION,),
    "3051-0": (CauseId.THYROID_REGULATION,),
    # Urine Analysis (multi-cause for set-cover)
    "5792-7": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),
    "5797-6": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),
    "5804-0": (CauseId.URINARY_FINDINGS, CauseId.RENAL_FILTRATION),
    "5794-3": (CauseId.URINARY_FINDINGS,),
    "5802-4": (CauseId.URINARY_FINDINGS,),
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
    "total bilirubin": (CauseId.HEPATIC_FUNCTION,),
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

# Atomic, digit-free, safety-clean layperson appositive glosses.
# Self-explanatory tests (Fasting Glucose, Total Cholesterol, Urine tests) return None.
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
    "1975-2": "a waste product processed by the liver",
    "1968-7": "a waste product processed by the liver",
    "718-7": "an oxygen-carrying blood protein",
    "6690-2": "a measure of your immune cells",
    "777-3": "cells that help blood clot",
    "4548-4": "a long-term blood sugar average",
    "17856-6": "a long-term blood sugar average",
    "13457-7": "the cholesterol that can build up in arteries",
    "2089-1": "the cholesterol that can build up in arteries",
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
    "total bilirubin": "a waste product processed by the liver",
    "direct bilirubin": "a waste product processed by the liver",
    "hemoglobin": "an oxygen-carrying blood protein",
    "white blood cell count": "a measure of your immune cells",
    "wbc": "a measure of your immune cells",
    "platelet count": "cells that help blood clot",
    "platelets": "cells that help blood clot",
    "hemoglobin a1c": "a long-term blood sugar average",
    "hba1c": "a long-term blood sugar average",
    "ldl cholesterol": "the cholesterol that can build up in arteries",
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


def resolve_summary_area(
    cause_id: CauseId,
    observations: Sequence[NormalizedObservation],
) -> SummaryArea:
    """Resolve a specific, non-conjunctive SummaryArea for a CauseId."""
    if cause_id == CauseId.HEMATOLOGIC_CELLS and len(observations) == 1:
        code = observations[0].canonical_code
        name_l = observations[0].name.strip().lower()
        if code == "718-7" or name_l == "hemoglobin":
            return SummaryArea(cause_id, "hemoglobin", GrammaticalNumber.SINGULAR)
        if code == "6690-2" or name_l in {"white blood cell count", "wbc"}:
            return SummaryArea(cause_id, "white blood cell levels", GrammaticalNumber.PLURAL)
        if code == "777-3" or name_l in {"platelet count", "platelets"}:
            return SummaryArea(cause_id, "platelet levels", GrammaticalNumber.PLURAL)
    if cause_id == CauseId.LIPID_METABOLISM and observations:
        has_tg = any(
            o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides"
            for o in observations
        )
        has_chol = any(
            o.canonical_code != "2571-8" and o.name.strip().lower() != "triglycerides"
            for o in observations
        )
        if has_tg and not has_chol:
            return SummaryArea(cause_id, "triglycerides", GrammaticalNumber.PLURAL)
        if has_tg and has_chol:
            return SummaryArea(cause_id, "cholesterol and blood fats", GrammaticalNumber.PLURAL, has_conjunction=True)
        return SummaryArea(cause_id, "cholesterol levels", GrammaticalNumber.PLURAL)

    spec = CAUSE_REGISTRY[cause_id]
    return SummaryArea(cause_id, spec.summary_label, spec.summary_number, spec.has_conjunction)


def resolve_domain_label(
    cause_id: CauseId,
    observations: Sequence[NormalizedObservation],
) -> str:
    """Resolve the topic-frame domain label for multi-metric report highlights."""
    if cause_id == CauseId.LIPID_METABOLISM:
        has_tg = any(
            o.canonical_code == "2571-8" or o.name.strip().lower() == "triglycerides"
            for o in observations
        )
        if has_tg:
            return "cholesterol and blood fats"
        return "cholesterol levels"
    return CAUSE_REGISTRY[cause_id].domain_label


# Strict word-boundary regexes strictly for co-test mentions (never cause classification).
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
    """Indexes bundled MedlinePlus lab test pages for curated causes & co-test correlation."""

    def __init__(self, data: dict[str, Any] | None = None) -> None:
        raw = data or {}
        self.loinc_to_page: dict[str, str] = {
            str(k): str(v) for k, v in (raw.get("loinc") or {}).items()
        }
        self.pages: dict[str, dict[str, Any]] = dict(raw.get("pages") or {})
        self._page_mentioned_codes: dict[str, frozenset[str]] = {}
        for pid, page in self.pages.items():
            blob = self._page_blob(page)
            mentioned = frozenset(
                code for code, pat in _TEST_MENTION_PATTERNS.items() if pat.search(blob)
            )
            self._page_mentioned_codes[pid] = mentioned

    @staticmethod
    def _page_blob(page: dict[str, Any]) -> str:
        return "\n".join(
            (
                str(page.get("title") or ""),
                str(page.get("whatIsIt") or ""),
                str(page.get("usedFor") or ""),
                str(page.get("resultsMean") or ""),
            )
        )

    def page_id_for(self, loinc_code: str) -> str | None:
        return self.loinc_to_page.get(loinc_code)

    def cause_for_page(self, page_id: str | None) -> CauseId | None:
        if not page_id:
            return None
        return MEDLINEPLUS_PAGE_CAUSE_MAP.get(page_id)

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
) -> tuple[CauseId, ...]:
    """Resolve ordered candidate CauseIds using curated maps only (never prose regex)."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    if canonical_code and canonical_code in LOINC_CAUSE_MAP:
        return LOINC_CAUSE_MAP[canonical_code]

    if canonical_code:
        page_cause = idx.cause_for_page(idx.page_id_for(canonical_code))
        if page_cause is not None:
            return (page_cause,)

    name_l = test_name.strip().lower()
    if name_l in NAME_CAUSE_FALLBACKS:
        return NAME_CAUSE_FALLBACKS[name_l]

    if panel in PANEL_CAUSE_FALLBACK:
        return (PANEL_CAUSE_FALLBACK[panel],)

    return (CauseId.OTHER_CLINICAL,)
