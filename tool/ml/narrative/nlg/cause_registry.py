"""Typed semantic cause registry, curated MedlinePlus map, and pre-nominal REG phrases.

Pure Python with zero ML dependencies so it ports 1:1 to a static Dart
`const Map<String, CauseId>` inside `lib/features/explanations/domain/`.
"""

from __future__ import annotations

import gzip
import json
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path
from typing import Any, Sequence

from narrative.nlg.schema import (
    CauseId,
    CbcLineage,
    Direction,
    NormalizedObservation,
    SummaryArea,
)


@dataclass(frozen=True)
class CauseSpec:
    cause_id: CauseId
    priority: int


CAUSE_REGISTRY: dict[CauseId, CauseSpec] = {
    CauseId.CARDIAC_MARKERS: CauseSpec(cause_id=CauseId.CARDIAC_MARKERS, priority=0),
    CauseId.RENAL_FILTRATION: CauseSpec(cause_id=CauseId.RENAL_FILTRATION, priority=1),
    CauseId.ELECTROLYTE_FLUID: CauseSpec(cause_id=CauseId.ELECTROLYTE_FLUID, priority=2),
    CauseId.HEMATOLOGIC_CELLS: CauseSpec(cause_id=CauseId.HEMATOLOGIC_CELLS, priority=3),
    CauseId.GLYCEMIC_CONTROL: CauseSpec(cause_id=CauseId.GLYCEMIC_CONTROL, priority=4),
    CauseId.HEPATIC_FUNCTION: CauseSpec(cause_id=CauseId.HEPATIC_FUNCTION, priority=5),
    CauseId.LIPID_METABOLISM: CauseSpec(cause_id=CauseId.LIPID_METABOLISM, priority=6),
    CauseId.THYROID_REGULATION: CauseSpec(cause_id=CauseId.THYROID_REGULATION, priority=7),
    CauseId.URINARY_FINDINGS: CauseSpec(cause_id=CauseId.URINARY_FINDINGS, priority=8),
    CauseId.COAGULATION: CauseSpec(cause_id=CauseId.COAGULATION, priority=9),
    CauseId.INFLAMMATION_MARKERS: CauseSpec(cause_id=CauseId.INFLAMMATION_MARKERS, priority=10),
    CauseId.IRON_STUDIES: CauseSpec(cause_id=CauseId.IRON_STUDIES, priority=11),
    CauseId.VITAMINS_NUTRIENTS: CauseSpec(cause_id=CauseId.VITAMINS_NUTRIENTS, priority=12),
    CauseId.PANCREATIC_ENZYMES: CauseSpec(cause_id=CauseId.PANCREATIC_ENZYMES, priority=13),
    CauseId.URIC_ACID: CauseSpec(cause_id=CauseId.URIC_ACID, priority=14),
    CauseId.METABOLIC_MARKERS: CauseSpec(cause_id=CauseId.METABOLIC_MARKERS, priority=15),
    CauseId.OTHER_CLINICAL: CauseSpec(cause_id=CauseId.OTHER_CLINICAL, priority=99),
}

# Curated static mapping from MedlinePlus lab-test page IDs to CauseId.
MEDLINEPLUS_PAGE_CAUSE_MAP: dict[str, CauseId] = {
    "creatinine-test": CauseId.RENAL_FILTRATION,
    "estimated-glomerular-filtration-rate-egfr-and-gfr-tests": CauseId.RENAL_FILTRATION,
    "bun-blood-urea-nitrogen": CauseId.RENAL_FILTRATION,
    "microalbumin-creatinine-ratio": CauseId.RENAL_FILTRATION,
    "electrolyte-panel": CauseId.ELECTROLYTE_FLUID,
    "chloride-blood-test": CauseId.ELECTROLYTE_FLUID,
    "carbon-dioxide-co2-in-blood": CauseId.ELECTROLYTE_FLUID,
    "anion-gap-blood-test": CauseId.ELECTROLYTE_FLUID,
    "calcium-blood-test": CauseId.ELECTROLYTE_FLUID,
    "magnesium-blood-test": CauseId.ELECTROLYTE_FLUID,
    "phosphate-in-blood-test": CauseId.ELECTROLYTE_FLUID,
    "osmolality-tests": CauseId.ELECTROLYTE_FLUID,
    "alt-blood-test": CauseId.HEPATIC_FUNCTION,
    "ast-test": CauseId.HEPATIC_FUNCTION,
    "alkaline-phosphatase": CauseId.HEPATIC_FUNCTION,
    "bilirubin-blood-test": CauseId.HEPATIC_FUNCTION,
    "gamma-glutamyl-transferase-ggt-test": CauseId.HEPATIC_FUNCTION,
    "liver-function-tests": CauseId.HEPATIC_FUNCTION,
    "albumin-blood-test": CauseId.HEPATIC_FUNCTION,
    "total-protein-and-albumin-globulin-a-g-ratio": CauseId.HEPATIC_FUNCTION,
    "ammonia-levels": CauseId.HEPATIC_FUNCTION,
    "blood-glucose-test": CauseId.GLYCEMIC_CONTROL,
    "hemoglobin-a1c-hba1c-test": CauseId.GLYCEMIC_CONTROL,
    "cholesterol-levels": CauseId.LIPID_METABOLISM,
    "triglycerides-test": CauseId.LIPID_METABOLISM,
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
    "tsh-thyroid-stimulating-hormone-test": CauseId.THYROID_REGULATION,
    "thyroxine-t4-test": CauseId.THYROID_REGULATION,
    "triiodothyronine-t3-tests": CauseId.THYROID_REGULATION,
    "thyroid-antibody-tests": CauseId.THYROID_REGULATION,
    "glucose-in-urine-test": CauseId.URINARY_FINDINGS,
    "ketones-in-urine": CauseId.URINARY_FINDINGS,
    "protein-in-urine": CauseId.URINARY_FINDINGS,
    "blood-in-urine": CauseId.URINARY_FINDINGS,
    "nitrites-in-urine": CauseId.URINARY_FINDINGS,
    "bilirubin-in-urine": CauseId.URINARY_FINDINGS,
    "epithelial-cells-in-urine": CauseId.URINARY_FINDINGS,
    "mucus-in-urine": CauseId.URINARY_FINDINGS,
    "urobilinogen-in-urine": CauseId.URINARY_FINDINGS,
    "c-reactive-protein-crp-test": CauseId.INFLAMMATION_MARKERS,
    "erythrocyte-sedimentation-rate-esr": CauseId.INFLAMMATION_MARKERS,
    "prothrombin-time-test-and-inr-ptinr": CauseId.COAGULATION,
    "coagulation-factor-tests": CauseId.COAGULATION,
    "d-dimer-test": CauseId.COAGULATION,
    "procalcitonin-test": CauseId.INFLAMMATION_MARKERS,
    "globulin-test": CauseId.HEPATIC_FUNCTION,
    "ferritin-blood-test": CauseId.IRON_STUDIES,
    "iron-tests": CauseId.IRON_STUDIES,
    "vitamin-d-test": CauseId.VITAMINS_NUTRIENTS,
    "vitamin-b-test": CauseId.VITAMINS_NUTRIENTS,
    "troponin-test": CauseId.CARDIAC_MARKERS,
    "natriuretic-peptide-tests-bnp-nt-probnp": CauseId.CARDIAC_MARKERS,
    "uric-acid-test": CauseId.URIC_ACID,
    "lactate-test": CauseId.METABOLIC_MARKERS,
    "lipase-tests": CauseId.PANCREATIC_ENZYMES,
    "amylase-test": CauseId.PANCREATIC_ENZYMES,
    "creatine-kinase-test": CauseId.OTHER_CLINICAL,
    "hepatitis-testing": CauseId.HEPATIC_FUNCTION,
}

# Explicit aliases for eval LOINCs absent from the bundled MedlinePlus asset.
LOINC_PAGE_ALIASES: dict[str, str] = {
    "5794-3": "blood-in-urine",
    "5804-0": "protein-in-urine",
    "98979-8": "estimated-glomerular-filtration-rate-egfr-and-gfr-tests",
}

# Curated multi-cause mapping keyed by canonical LOINC code.
# Total Bilirubin stays strictly hepatic so it never merges into CBC.
LOINC_CAUSE_MAP: dict[str, tuple[CauseId, ...]] = {
    "2160-0": (CauseId.RENAL_FILTRATION,),
    "38483-4": (CauseId.RENAL_FILTRATION,),
    "33914-3": (CauseId.RENAL_FILTRATION,),
    "98979-8": (CauseId.RENAL_FILTRATION,),
    "62238-1": (CauseId.RENAL_FILTRATION,),
    "48643-1": (CauseId.RENAL_FILTRATION,),
    "48642-3": (CauseId.RENAL_FILTRATION,),
    "3094-0": (CauseId.RENAL_FILTRATION,),
    "2823-3": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "6298-4": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "2951-2": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "2947-0": (CauseId.ELECTROLYTE_FLUID, CauseId.RENAL_FILTRATION),
    "2075-0": (CauseId.ELECTROLYTE_FLUID,),
    "2028-9": (CauseId.ELECTROLYTE_FLUID,),
    "17861-6": (CauseId.ELECTROLYTE_FLUID,),
    "19123-9": (CauseId.ELECTROLYTE_FLUID,),
    "1742-6": (CauseId.HEPATIC_FUNCTION,),
    "1743-4": (CauseId.HEPATIC_FUNCTION,),
    "1744-2": (CauseId.HEPATIC_FUNCTION,),
    "1920-8": (CauseId.HEPATIC_FUNCTION,),
    "30239-8": (CauseId.HEPATIC_FUNCTION,),
    "6768-6": (CauseId.HEPATIC_FUNCTION,),
    "1975-2": (CauseId.HEPATIC_FUNCTION,),
    "1968-7": (CauseId.HEPATIC_FUNCTION,),
    "2345-7": (CauseId.GLYCEMIC_CONTROL,),
    "2339-0": (CauseId.GLYCEMIC_CONTROL,),
    "1558-6": (CauseId.GLYCEMIC_CONTROL,),
    "41653-7": (CauseId.GLYCEMIC_CONTROL,),
    "4548-4": (CauseId.GLYCEMIC_CONTROL,),
    "17856-6": (CauseId.GLYCEMIC_CONTROL,),
    "2093-3": (CauseId.LIPID_METABOLISM,),
    "13457-7": (CauseId.LIPID_METABOLISM,),
    "2089-1": (CauseId.LIPID_METABOLISM,),
    "2085-9": (CauseId.LIPID_METABOLISM,),
    "2571-8": (CauseId.LIPID_METABOLISM,),
    "43396-1": (CauseId.LIPID_METABOLISM,),
    "9830-1": (CauseId.LIPID_METABOLISM,),
    "718-7": (CauseId.HEMATOLOGIC_CELLS,),
    "20509-6": (CauseId.HEMATOLOGIC_CELLS,),
    "6690-2": (CauseId.HEMATOLOGIC_CELLS,),
    "26464-8": (CauseId.HEMATOLOGIC_CELLS,),
    "777-3": (CauseId.HEMATOLOGIC_CELLS,),
    "26515-7": (CauseId.HEMATOLOGIC_CELLS,),
    "4544-3": (CauseId.HEMATOLOGIC_CELLS,),
    "789-8": (CauseId.HEMATOLOGIC_CELLS,),
    "3016-3": (CauseId.THYROID_REGULATION,),
    "3024-7": (CauseId.THYROID_REGULATION,),
    "3051-0": (CauseId.THYROID_REGULATION,),
    "5792-7": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),
    "5797-6": (CauseId.URINARY_FINDINGS, CauseId.GLYCEMIC_CONTROL),
    "5804-0": (CauseId.URINARY_FINDINGS, CauseId.RENAL_FILTRATION),
    "5794-3": (CauseId.URINARY_FINDINGS,),
    "5802-4": (CauseId.URINARY_FINDINGS,),
    "6301-6": (CauseId.COAGULATION,),
    "34714-6": (CauseId.COAGULATION,),
    "1988-5": (CauseId.INFLAMMATION_MARKERS,),
    "30522-7": (CauseId.INFLAMMATION_MARKERS,),
    "4537-7": (CauseId.INFLAMMATION_MARKERS,),
    "2276-4": (CauseId.IRON_STUDIES,),
    "2498-4": (CauseId.IRON_STUDIES,),
    "1989-3": (CauseId.VITAMINS_NUTRIENTS,),
    "2132-9": (CauseId.VITAMINS_NUTRIENTS,),
    "10839-9": (CauseId.CARDIAC_MARKERS,),
    "30934-4": (CauseId.CARDIAC_MARKERS,),
    "3040-3": (CauseId.PANCREATIC_ENZYMES,),
    "1798-8": (CauseId.PANCREATIC_ENZYMES,),
    "3084-1": (CauseId.URIC_ACID,),
    "2524-7": (CauseId.METABOLIC_MARKERS,),
    "32693-4": (CauseId.METABOLIC_MARKERS,),
}

_SECONDARY_CAUSE_ALLOWED_DIRECTIONS: dict[tuple[str, CauseId], frozenset[Direction]] = {
    ("5792-7", CauseId.GLYCEMIC_CONTROL): frozenset({Direction.HIGH, Direction.ABNORMAL}),
    ("5797-6", CauseId.GLYCEMIC_CONTROL): frozenset({Direction.HIGH, Direction.ABNORMAL}),
    ("5804-0", CauseId.RENAL_FILTRATION): frozenset({Direction.HIGH, Direction.ABNORMAL}),
    ("2823-3", CauseId.RENAL_FILTRATION): frozenset({Direction.HIGH}),
    ("6298-4", CauseId.RENAL_FILTRATION): frozenset({Direction.HIGH}),
    ("2951-2", CauseId.RENAL_FILTRATION): frozenset({Direction.HIGH, Direction.LOW}),
    ("2947-0", CauseId.RENAL_FILTRATION): frozenset({Direction.HIGH, Direction.LOW}),
}

_CBC_LINEAGE_BY_CODE: dict[str, CbcLineage] = {
    "718-7": CbcLineage.RBC,
    "20509-6": CbcLineage.RBC,
    "4544-3": CbcLineage.RBC,
    "789-8": CbcLineage.RBC,
    "787-2": CbcLineage.RBC,     # MCV
    "785-6": CbcLineage.RBC,     # MCH
    "786-4": CbcLineage.RBC,     # MCHC
    "788-0": CbcLineage.RBC,     # RDW
    "6690-2": CbcLineage.WBC,
    "26464-8": CbcLineage.WBC,
    "751-8": CbcLineage.WBC,     # Neutrophils (#)
    "770-8": CbcLineage.WBC,     # Neutrophils (%)
    "731-0": CbcLineage.WBC,     # Lymphocytes (#)
    "736-9": CbcLineage.WBC,     # Lymphocytes (%)
    "742-7": CbcLineage.WBC,     # Monocytes (#)
    "5905-5": CbcLineage.WBC,    # Monocytes (%)
    "711-2": CbcLineage.WBC,     # Eosinophils (#)
    "713-8": CbcLineage.WBC,     # Eosinophils (%)
    "704-7": CbcLineage.WBC,     # Basophils (#)
    "706-2": CbcLineage.WBC,     # Basophils (%)
    "777-3": CbcLineage.PLATELET,
    "26515-7": CbcLineage.PLATELET,
    "32623-1": CbcLineage.PLATELET,  # MPV
}

_VITAMIN_SUBGROUP_BY_CODE: dict[str, str] = {
    "1989-3": "vitamin_d",
    "2132-9": "vitamin_b12",
}


def resolve_cbc_lineage(canonical_code: str, test_name: str) -> CbcLineage:
    if canonical_code in _CBC_LINEAGE_BY_CODE:
        return _CBC_LINEAGE_BY_CODE[canonical_code]
    n = test_name.strip().lower()
    if any(k in n for k in ("hemoglobin", "hematocrit", "red blood", "rbc", "mcv", "mch", "rdw")):
        return CbcLineage.RBC
    if any(k in n for k in ("white blood", "wbc", "neutrophil", "lymphocyte", "monocyte", "eosinophil", "basophil")):
        return CbcLineage.WBC
    if any(k in n for k in ("platelet", "mpv")):
        return CbcLineage.PLATELET
    return CbcLineage.NONE

_URINE_GLYCEMIC_CODES: frozenset[str] = frozenset({"5792-7", "5797-6"})
_URINE_GLYCEMIC_NAMES: frozenset[str] = frozenset({"urine glucose", "urine ketones"})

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

def _default_medlineplus_path() -> Path:
    return Path(__file__).resolve().parents[4] / "assets" / "medlineplus" / "lab_tests.json.gz"


class MedlinePlusIndex:
    """Indexes bundled MedlinePlus lab test pages for curated causes & same-system correlation."""

    def __init__(self, data: dict[str, Any] | None = None) -> None:
        raw = data or {}
        self.loinc_to_page: dict[str, str] = {
            str(k): str(v) for k, v in (raw.get("loinc") or {}).items()
        }
        self.pages: dict[str, dict[str, Any]] = dict(raw.get("pages") or {})

    def page_id_for(self, loinc_code: str) -> str | None:
        return self.loinc_to_page.get(loinc_code) or LOINC_PAGE_ALIASES.get(loinc_code)

    def cause_for_page(self, page_id: str | None) -> CauseId | None:
        if not page_id:
            return None
        return MEDLINEPLUS_PAGE_CAUSE_MAP.get(page_id)

    def _curated_primary_cause(self, loinc_code: str) -> CauseId | None:
        if loinc_code in LOINC_CAUSE_MAP:
            return LOINC_CAUSE_MAP[loinc_code][0]
        return self.cause_for_page(self.page_id_for(loinc_code))

    def are_correlated(self, code_a: str, code_b: str) -> bool:
        """Curated symmetric same-system correlation check (no prose regex)."""
        if not code_a or not code_b or code_a == code_b:
            return False
        cause_a = self._curated_primary_cause(code_a)
        cause_b = self._curated_primary_cause(code_b)
        if cause_a is not None and cause_b is not None:
            if cause_a != cause_b or cause_a == CauseId.OTHER_CLINICAL:
                return False
            # Do not equate distinct or unknown CBC lineages (RBC vs WBC vs Platelets).
            if cause_a == CauseId.HEMATOLOGIC_CELLS:
                lin_a = _CBC_LINEAGE_BY_CODE.get(code_a, CbcLineage.NONE)
                lin_b = _CBC_LINEAGE_BY_CODE.get(code_b, CbcLineage.NONE)
                if lin_a == CbcLineage.NONE or lin_b == CbcLineage.NONE or lin_a != lin_b:
                    return False
            # Do not equate unrelated vitamins (Vitamin D vs Vitamin B12).
            if cause_a == CauseId.VITAMINS_NUTRIENTS:
                vit_a = _VITAMIN_SUBGROUP_BY_CODE.get(code_a)
                vit_b = _VITAMIN_SUBGROUP_BY_CODE.get(code_b)
                if vit_a and vit_b and vit_a != vit_b:
                    return False
            return True
        pid_a = self.page_id_for(code_a)
        pid_b = self.page_id_for(code_b)
        if pid_a and pid_b and pid_a == pid_b:
            if pid_a == "complete-blood-count-cbc":
                lin_a = _CBC_LINEAGE_BY_CODE.get(code_a, CbcLineage.NONE)
                lin_b = _CBC_LINEAGE_BY_CODE.get(code_b, CbcLineage.NONE)
                return lin_a != CbcLineage.NONE and lin_a == lin_b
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


def is_secondary_cause_compatible(
    canonical_code: str,
    secondary_cause: CauseId,
    direction: Direction | None,
    *,
    test_name: str = "",
) -> bool:
    """Return True if a secondary cause is compatible with the observation's polarity."""
    if direction is None:
        return True
    allowed = _SECONDARY_CAUSE_ALLOWED_DIRECTIONS.get((canonical_code, secondary_cause))
    if allowed is not None:
        return direction in allowed
    name_l = test_name.strip().lower()
    if secondary_cause == CauseId.GLYCEMIC_CONTROL and name_l in _URINE_GLYCEMIC_NAMES:
        return direction in {Direction.HIGH, Direction.ABNORMAL}
    if secondary_cause == CauseId.RENAL_FILTRATION and name_l == "urine protein":
        return direction in {Direction.HIGH, Direction.ABNORMAL}
    if secondary_cause == CauseId.RENAL_FILTRATION and name_l == "potassium":
        return direction == Direction.HIGH
    return True


def is_urine_glycemic_observation(obs: NormalizedObservation) -> bool:
    return obs.canonical_code in _URINE_GLYCEMIC_CODES or obs.name.strip().lower() in _URINE_GLYCEMIC_NAMES


def is_urine_ketones_observation(obs: NormalizedObservation) -> bool:
    return obs.canonical_code == "5797-6" or obs.name.strip().lower() == "urine ketones"


def is_trace_or_mild_ketones(obs: NormalizedObservation) -> bool:
    return is_urine_ketones_observation(obs) and obs.value.strip().lower() in {
        "trace",
        "small",
        "1+",
        "mild",
    }


def resolve_candidate_causes(
    canonical_code: str,
    test_name: str,
    panel: str,
    *,
    direction: Direction | None = None,
    mp_index: MedlinePlusIndex | None = None,
) -> tuple[CauseId, ...]:
    """Resolve ordered candidate CauseIds using curated maps only (never prose regex)."""
    idx = mp_index if mp_index is not None else load_medlineplus_index()

    def _gate(causes: tuple[CauseId, ...]) -> tuple[CauseId, ...]:
        if direction is None or len(causes) <= 1:
            return causes
        primary = causes[0]
        filtered = tuple(
            cid
            for cid in causes[1:]
            if is_secondary_cause_compatible(canonical_code, cid, direction, test_name=test_name)
        )
        return (primary, *filtered)

    if canonical_code and canonical_code in LOINC_CAUSE_MAP:
        return _gate(LOINC_CAUSE_MAP[canonical_code])

    if canonical_code:
        page_cause = idx.cause_for_page(idx.page_id_for(canonical_code))
        if page_cause is not None:
            return (page_cause,)

    name_l = test_name.strip().lower()
    if name_l in NAME_CAUSE_FALLBACKS:
        return _gate(NAME_CAUSE_FALLBACKS[name_l])

    if panel in PANEL_CAUSE_FALLBACK:
        return (PANEL_CAUSE_FALLBACK[panel],)

    return (CauseId.OTHER_CLINICAL,)
