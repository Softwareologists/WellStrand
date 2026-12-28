"""Content sources for synthetic lab reports and LOINC contrastive pairs.

Reads bundled repo assets (`assets/loinc/loinc_lab_subset.tsv.gz`,
`lib/core/normalization/metric_catalog.dart`, `assets/medlineplus/lab_tests.json.gz`),
supports optional external Synthea / LOINC LinguisticVariants dumps under
`data/external/`, and ships built-in multilingual variants and UCUM unit spellings.
"""

from __future__ import annotations

import csv
import gzip
import json
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[3]
LOINC_TSV_GZ = REPO_ROOT / "assets" / "loinc" / "loinc_lab_subset.tsv.gz"
METRIC_CATALOG_DART = REPO_ROOT / "lib" / "core" / "normalization" / "metric_catalog.dart"
MEDLINEPLUS_JSON_GZ = REPO_ROOT / "assets" / "medlineplus" / "lab_tests.json.gz"
EXTERNAL_SYNTHEA_DIR = REPO_ROOT / "data" / "external" / "synthea"
EXTERNAL_LOINC_VARIANTS_DIR = REPO_ROOT / "data" / "external" / "loinc_variants"


@dataclass(frozen=True)
class LoincEntry:
    code: str
    component: str
    system: str
    scale_type: str
    loinc_class: str
    short_name: str
    long_common_name: str
    related_names: tuple[str, ...]
    example_ucum_units: tuple[str, ...]
    common_test_rank: int

    @property
    def specimen(self) -> str:
        lower = self.system.strip().lower()
        if not lower:
            return "unknown"
        if any(lower.startswith(p) for p in ("ser", "plas", "bld", "rbc", "wbc", "plt")):
            return "blood"
        if lower.startswith("urine"):
            return "urine"
        if lower.startswith("stool"):
            return "stool"
        return "other"


@dataclass(frozen=True)
class CatalogMetric:
    loinc_code: str
    canonical_name: str
    canonical_unit: str
    panel_name: str
    aliases: tuple[str, ...]
    default_ref_low: float | None
    default_ref_high: float | None
    conventional_unit: str | None
    si_unit: str | None
    plausible_min: float | None
    plausible_max: float | None
    specimen: str = "blood"
    expected_status: str | None = None
    extra_variants: dict[str, tuple[str, ...]] = field(default_factory=dict)


# UCUM display variants commonly seen across countries and lab information systems.
UCUM_DISPLAY_VARIANTS: dict[str, tuple[str, ...]] = {
    "mg/dL": ("mg/dL", "mg/dl", "mg/100mL"),
    "mmol/L": ("mmol/L", "mmol/l"),
    "g/dL": ("g/dL", "g/dl", "gm/dL"),
    "g/L": ("g/L", "g/l"),
    "10*3/uL": ("x10E3/uL", "10³/µL", "10^3/uL", "K/uL", "thou/mm3"),
    "10*6/uL": ("x10E6/uL", "10⁶/µL", "10^6/uL", "M/uL", "mill/cumm"),
    "10*9/L": ("x10^9/L", "10⁹/L", "10*9/L", "G/L"),
    "10*12/L": ("x10^12/L", "10¹²/L", "10*12/L", "T/L"),
    "/uL": ("/µL", "/uL", "cells/µL", "cumm"),
    "U/L": ("U/L", "IU/L", "U/l"),
    "mL/min/1.73m2": ("mL/min/1.73m²", "mL/min/1.73", "mL/min/1.73m2"),
    "%": ("%", "percent"),
    "umol/L": ("µmol/L", "umol/L", "mcmol/L"),
    "ng/mL": ("ng/mL", "µg/L"),
    "pg/mL": ("pg/mL", "ng/L"),
    "mIU/L": ("mIU/L", "uIU/mL", "µIU/mL"),
    "fL": ("fL", "fl"),
    "pg": ("pg",),
    "mEq/L": ("mEq/L", "mmol/L"),
    "mmol/mol": ("mmol/mol",),
}

# Built-in multilingual aliases covering ~12 languages so the generator and LOINC
# pair builder are multilingual even without optional LOINC LinguisticVariants CSVs.
MULTILINGUAL_ALIASES: dict[str, dict[str, tuple[str, ...]]] = {
    "718-7": {
        "de": ("Hämoglobin", "Hb"),
        "fr": ("Hémoglobine", "Hb"),
        "es": ("Hemoglobina", "Hb"),
        "pt": ("Hemoglobina",),
        "it": ("Emoglobina",),
        "nl": ("Hemoglobine",),
        "pl": ("Hemoglobina",),
        "ms": ("Hemoglobin",),
        "ja": ("ヘモグロビン", "Hb"),
        "zh": ("血红蛋白", "Hb"),
    },
    "6690-2": {
        "de": ("Leukozyten", "WBC"),
        "fr": ("Leucocytes", "Globules blancs"),
        "es": ("Leucocitos", "Glóbulos blancos"),
        "pt": ("Leucócitos",),
        "it": ("Leucociti",),
        "nl": ("Leukocyten",),
        "pl": ("Leukocyty",),
        "ms": ("Sel Darah Putih", "WBC"),
        "ja": ("白血球数", "WBC"),
        "zh": ("白细胞计数", "WBC"),
    },
    "789-8": {
        "de": ("Erythrozyten", "RBC"),
        "fr": ("Hématies", "Globules rouges"),
        "es": ("Eritrocitos", "Glóbulos rojos"),
        "pt": ("Eritrócitos", "Hemácias"),
        "it": ("Eritrociti",),
        "nl": ("Erytrocyten",),
        "pl": ("Erytrocyty",),
        "ms": ("Sel Darah Merah", "RBC"),
        "ja": ("赤血球数",),
        "zh": ("红细胞计数",),
    },
    "777-3": {
        "de": ("Thrombozyten", "PLT"),
        "fr": ("Plaquettes", "Thrombocytes"),
        "es": ("Plaquetas",),
        "pt": ("Plaquetas",),
        "it": ("Piastrine",),
        "nl": ("Trombocyten",),
        "pl": ("Płytki krwi",),
        "ms": ("Platelet",),
        "ja": ("血小板数",),
        "zh": ("血小板计数",),
    },
    "4544-3": {
        "de": ("Hämatokrit", "Hk"),
        "fr": ("Hématocrite",),
        "es": ("Hematocrito",),
        "pt": ("Hematócrito",),
        "it": ("Ematocrito",),
        "nl": ("Hematocriet",),
        "ms": ("Hematokrit",),
        "zh": ("红细胞压积",),
    },
    "2345-7": {
        "de": ("Glukose (nüchtern)", "Blutzucker"),
        "fr": ("Glucose à jeun", "Glycémie"),
        "es": ("Glucosa en ayunas", "Glucemia"),
        "pt": ("Glicose em jejum", "Glicemia"),
        "it": ("Glucosio a digiuno", "Glicemia"),
        "nl": ("Glucose nuchter",),
        "pl": ("Glukoza na czczo",),
        "ms": ("Glukosa Puasa",),
        "ja": ("空腹時血糖",),
        "zh": ("空腹血糖",),
    },
    "4548-4": {
        "de": ("HbA1c", "Glykohämoglobin"),
        "fr": ("Hémoglobine glyquée", "HbA1c"),
        "es": ("Hemoglobina glicosilada", "HbA1c"),
        "pt": ("Hemoglobina glicada",),
        "it": ("Emoglobina glicata",),
        "nl": ("HbA1c",),
        "ms": ("HbA1c",),
        "ja": ("HbA1c (NGSP)",),
        "zh": ("糖化血红蛋白",),
    },
    "2093-3": {
        "de": ("Cholesterin gesamt", "Gesamtcholesterin"),
        "fr": ("Cholestérol total",),
        "es": ("Colesterol total",),
        "pt": ("Colesterol total",),
        "it": ("Colesterolo totale",),
        "nl": ("Totaal cholesterol",),
        "pl": ("Cholesterol całkowity",),
        "ms": ("Kolesterol Total",),
        "ja": ("総コレステロール",),
        "zh": ("总胆固醇",),
    },
    "2085-9": {
        "de": ("HDL-Cholesterin",),
        "fr": ("Cholestérol HDL",),
        "es": ("Colesterol HDL",),
        "pt": ("Colesterol HDL",),
        "it": ("Colesterolo HDL",),
        "ms": ("Kolesterol HDL",),
        "zh": ("高密度脂蛋白胆固醇",),
    },
    "13457-7": {
        "de": ("LDL-Cholesterin",),
        "fr": ("Cholestérol LDL",),
        "es": ("Colesterol LDL",),
        "pt": ("Colesterol LDL",),
        "it": ("Colesterolo LDL",),
        "ms": ("Kolesterol LDL",),
        "zh": ("低密度脂蛋白胆固醇",),
    },
    "2571-8": {
        "de": ("Triglyceride",),
        "fr": ("Triglycérides",),
        "es": ("Triglicéridos",),
        "pt": ("Triglicerídeos",),
        "it": ("Trigliceridi",),
        "nl": ("Triglyceriden",),
        "ms": ("Trigliserida",),
        "zh": ("甘油三酯",),
    },
    "2160-0": {
        "de": ("Kreatinin i.S.", "Kreatinin"),
        "fr": ("Créatinine sérique", "Créatininémie"),
        "es": ("Creatinina sérica",),
        "pt": ("Creatinina",),
        "it": ("Creatinina",),
        "nl": ("Kreatinine",),
        "pl": ("Kreatynina",),
        "ms": ("Kreatinin",),
        "ja": ("クレアチニン",),
        "zh": ("肌酐",),
    },
    "1742-6": {
        "de": ("ALT (GPT)", "GPT"),
        "fr": ("ALAT (TGP)", "Transaminase ALAT"),
        "es": ("ALT (TGP)", "GPT"),
        "pt": ("TGP (ALT)",),
        "it": ("ALT (GPT)",),
        "nl": ("ALAT",),
        "pl": ("ALT (ALAT)",),
        "ms": ("ALT (SGPT)",),
        "zh": ("谷丙转氨酶", "ALT"),
    },
    "1920-8": {
        "de": ("AST (GOT)", "GOT"),
        "fr": ("ASAT (TGO)", "Transaminase ASAT"),
        "es": ("AST (TGO)", "GOT"),
        "pt": ("TGO (AST)",),
        "it": ("AST (GOT)",),
        "nl": ("ASAT",),
        "pl": ("AST (ASPAT)",),
        "ms": ("AST (SGOT)",),
        "zh": ("谷草转氨酶", "AST"),
    },
    "1975-2": {
        "de": ("Bilirubin gesamt",),
        "fr": ("Bilirubine totale",),
        "es": ("Bilirrubina total",),
        "pt": ("Bilirrubina total",),
        "it": ("Bilirubina totale",),
        "ms": ("Bilirubin Total",),
        "zh": ("总胆红素",),
    },
    "6768-6": {
        "de": ("Alkalische Phosphatase", "AP"),
        "fr": ("Phosphatase alcaline", "PAL"),
        "es": ("Fosfatasa alcalina",),
        "pt": ("Fosfatase alcalina",),
        "it": ("Fosfatasi alcalina",),
        "zh": ("碱性磷酸酶",),
    },
    "3016-3": {
        "de": ("TSH basal", "TSH"),
        "fr": ("TSH ultrasensible",),
        "es": ("TSH", "Tirotropina"),
        "pt": ("TSH",),
        "it": ("TSH",),
        "nl": ("TSH",),
        "ms": ("TSH",),
        "ja": ("TSH", "甲状腺刺激ホルモン"),
        "zh": ("促甲状腺激素", "TSH"),
    },
    "2951-2": {
        "de": ("Natrium", "Na+"),
        "fr": ("Sodium", "Natrémie"),
        "es": ("Sodio",),
        "pt": ("Sódio",),
        "it": ("Sodio",),
        "nl": ("Natrium",),
        "ms": ("Natrium",),
        "zh": ("钠",),
    },
    "2823-3": {
        "de": ("Kalium", "K+"),
        "fr": ("Potassium", "Kaliémie"),
        "es": ("Potasio",),
        "pt": ("Potássio",),
        "it": ("Potassio",),
        "nl": ("Kalium",),
        "ms": ("Kalium",),
        "zh": ("钾",),
    },
    "1751-7": {
        "de": ("Albumin",),
        "fr": ("Albumine",),
        "es": ("Albúmina",),
        "pt": ("Albumina",),
        "it": ("Albumina",),
        "zh": ("白蛋白",),
    },
}

QUALITATIVE_TESTS: tuple[dict[str, Any], ...] = (
    {
        "loinc_code": "25428-4",
        "name": "Urine Glucose",
        "section": "URINE ROUTINE & MICROSCOPY",
        "specimen": "urine",
        "unit": None,
        "negative_values": ("Negative", "Absent", "Nil", "Not Detected"),
        "positive_values": ("Trace", "1+", "2+", "3+", "Present"),
        "normal_ref": "Negative",
    },
    {
        "loinc_code": "2888-6",
        "name": "Urine Protein",
        "section": "URINE ROUTINE & MICROSCOPY",
        "specimen": "urine",
        "unit": None,
        "negative_values": ("Negative", "Absent", "Nil"),
        "positive_values": ("Trace", "1+", "2+", "3+"),
        "normal_ref": "Negative",
    },
    {
        "loinc_code": "2514-8",
        "name": "Urine Ketones",
        "section": "URINE ROUTINE & MICROSCOPY",
        "specimen": "urine",
        "unit": None,
        "negative_values": ("Negative", "Absent"),
        "positive_values": ("Trace", "Small (1+)", "Moderate (2+)", "Large (3+)"),
        "normal_ref": "Negative",
    },
    {
        "loinc_code": "5802-4",
        "name": "Urine Nitrite",
        "section": "URINE ROUTINE & MICROSCOPY",
        "specimen": "urine",
        "unit": None,
        "negative_values": ("Negative", "Not Detected"),
        "positive_values": ("Positive", "Detected"),
        "normal_ref": "Negative",
    },
    {
        "loinc_code": "5799-2",
        "name": "Urine Leukocyte Esterase",
        "section": "URINE ROUTINE & MICROSCOPY",
        "specimen": "urine",
        "unit": None,
        "negative_values": ("Negative", "Absent"),
        "positive_values": ("Trace", "1+", "2+", "3+"),
        "normal_ref": "Negative",
    },
    {
        "loinc_code": "5821-4",
        "name": "Urine Pus Cells (WBC)",
        "section": "URINE ROUTINE & MICROSCOPY",
        "specimen": "urine",
        "unit": "/hpf",
        "negative_values": ("0-2 /hpf", "Nil", "1-2 /hpf"),
        "positive_values": ("6-8 /hpf", "10-15 /hpf", "20-25 /hpf"),
        "normal_ref": "0 - 5 /hpf",
    },
    {
        "loinc_code": "5195-3",
        "name": "Hepatitis B Surface Antigen (HBsAg)",
        "section": "SEROLOGY & INFECTIOUS DISEASE",
        "specimen": "blood",
        "unit": None,
        "negative_values": ("Non-Reactive", "Negative", "Not Detected"),
        "positive_values": ("Reactive", "Positive", "Detected"),
        "normal_ref": "Non-Reactive",
    },
    {
        "loinc_code": "7917-8",
        "name": "HIV 1/2 Antibody",
        "section": "SEROLOGY & INFECTIOUS DISEASE",
        "specimen": "blood",
        "unit": None,
        "negative_values": ("Non-Reactive", "Negative"),
        "positive_values": ("Reactive", "Positive"),
        "normal_ref": "Non-Reactive",
    },
    {
        "loinc_code": "2335-8",
        "name": "Fecal Occult Blood",
        "section": "STOOL EXAMINATION",
        "specimen": "stool",
        "unit": None,
        "negative_values": ("Negative", "Absent", "Not Detected"),
        "positive_values": ("Positive", "Present", "Detected"),
        "normal_ref": "Negative",
    },
)


def load_loinc_entries(tsv_gz_path: Path = LOINC_TSV_GZ) -> list[LoincEntry]:
    entries: list[LoincEntry] = []
    with gzip.open(tsv_gz_path, "rt", encoding="utf-8") as fh:
        header_line = fh.readline()
        if not header_line.startswith("#LOINC\t"):
            raise ValueError(f"Unexpected LOINC header in {tsv_gz_path}: {header_line!r}")
        reader = csv.DictReader(fh, delimiter="\t")
        for row in reader:
            rank_raw = (row.get("COMMON_TEST_RANK") or "").strip()
            rank = int(rank_raw) if rank_raw.isdigit() else 999999
            related = tuple(
                part.strip()
                for part in (row.get("RELATEDNAMES2") or "").split(";")
                if part.strip()
            )
            units = tuple(
                part.strip()
                for part in (row.get("EXAMPLE_UCUM_UNITS") or "").split(";")
                if part.strip()
            )
            entries.append(
                LoincEntry(
                    code=(row.get("LOINC_NUM") or "").strip(),
                    component=(row.get("COMPONENT") or "").strip(),
                    system=(row.get("SYSTEM") or "").strip(),
                    scale_type=(row.get("SCALE_TYP") or "").strip(),
                    loinc_class=(row.get("CLASS") or "").strip(),
                    short_name=(row.get("SHORTNAME") or "").strip(),
                    long_common_name=(row.get("LONG_COMMON_NAME") or "").strip(),
                    related_names=related,
                    example_ucum_units=units,
                    common_test_rank=rank,
                )
            )
    return entries


def _extract_dart_field(block: str, name: str) -> str | None:
    m = re.search(rf"{name}:\s*'([^']*)'", block)
    return m.group(1) if m else None


def _extract_dart_float(block: str, name: str) -> float | None:
    m = re.search(rf"{name}:\s*(-?\d+(?:\.\d+)?)", block)
    return float(m.group(1)) if m else None


def load_metric_catalog(dart_path: Path = METRIC_CATALOG_DART) -> list[CatalogMetric]:
    text = dart_path.read_text(encoding="utf-8")
    metrics: list[CatalogMetric] = []
    blocks = re.findall(r"MetricDefinition\((.*?)\n\s*\),", text, flags=re.S)
    for block in blocks:
        code = _extract_dart_field(block, "loincCode")
        name = _extract_dart_field(block, "canonicalName")
        unit = _extract_dart_field(block, "canonicalUnit")
        if not code or not name or not unit:
            continue
        aliases_m = re.search(r"aliases:\s*(?:const\s*)?\[(.*?)\]", block, flags=re.S)
        aliases = tuple(re.findall(r"'([^']+)'", aliases_m.group(1))) if aliases_m else ()
        specimen_m = re.search(r"specimen:\s*Specimen\.([a-z]+)", block)
        specimen = specimen_m.group(1) if specimen_m else "blood"
        metrics.append(
            CatalogMetric(
                loinc_code=code,
                canonical_name=name,
                canonical_unit=unit,
                panel_name=_extract_dart_field(block, "panelName") or "General Chemistry",
                aliases=aliases,
                default_ref_low=_extract_dart_float(block, "defaultRefLow"),
                default_ref_high=_extract_dart_float(block, "defaultRefHigh"),
                conventional_unit=_extract_dart_field(block, "conventionalUnit"),
                si_unit=_extract_dart_field(block, "siUnit"),
                plausible_min=_extract_dart_float(block, "plausibleCanonicalMin"),
                plausible_max=_extract_dart_float(block, "plausibleCanonicalMax"),
                specimen=specimen,
                expected_status=_extract_dart_field(block, "expectedStatus"),
                extra_variants=MULTILINGUAL_ALIASES.get(code, {}),
            )
        )
    return metrics


def load_medlineplus_map(path: Path = MEDLINEPLUS_JSON_GZ) -> dict[str, str]:
    if not path.exists():
        return {}
    with gzip.open(path, "rt", encoding="utf-8") as fh:
        payload = json.load(fh)
    return dict(payload.get("loinc") or {})


def load_optional_loinc_variants(variants_dir: Path = EXTERNAL_LOINC_VARIANTS_DIR) -> dict[str, list[tuple[str, str]]]:
    """Load optional LOINC LinguisticVariants CSVs -> {loinc_code: [(lang, name), ...]}."""
    out: dict[str, list[tuple[str, str]]] = {}
    if not variants_dir.exists():
        return out
    for csv_path in sorted(variants_dir.glob("*.csv")):
        lang = csv_path.stem.split("_")[0].lower()[:5]
        with csv_path.open("r", encoding="utf-8", errors="replace") as fh:
            reader = csv.DictReader(fh)
            for row in reader:
                code = (row.get("LOINC_NUM") or "").strip()
                name = (row.get("LONG_COMMON_NAME") or row.get("SHORTNAME") or row.get("COMPONENT") or "").strip()
                if code and name:
                    out.setdefault(code, []).append((lang, name))
    return out


def load_optional_synthea_observations(synthea_dir: Path = EXTERNAL_SYNTHEA_DIR) -> list[dict[str, str]]:
    """Load optional Synthea observations.csv rows if locally downloaded."""
    obs_csv = synthea_dir / "observations.csv"
    if not obs_csv.exists():
        return []
    rows: list[dict[str, str]] = []
    with obs_csv.open("r", encoding="utf-8") as fh:
        reader = csv.DictReader(fh)
        for row in reader:
            if row.get("CODE") and row.get("VALUE"):
                rows.append(dict(row))
            if len(rows) >= 10000:
                break
    return rows


_LOINC_UNIT_DEFAULT_RANGES: dict[str, tuple[float, float]] = {
    "mg/dL": (5.0, 120.0),
    "g/dL": (3.2, 16.5),
    "g/L": (32.0, 165.0),
    "mmol/L": (0.8, 12.0),
    "umol/L": (10.0, 120.0),
    "U/L": (10.0, 110.0),
    "IU/L": (10.0, 110.0),
    "mIU/L": (0.4, 4.5),
    "uIU/mL": (0.4, 4.5),
    "ng/mL": (5.0, 80.0),
    "pg/mL": (15.0, 200.0),
    "ug/dL": (5.0, 25.0),
    "ug/L": (10.0, 180.0),
    "mEq/L": (3.5, 145.0),
    "%": (1.0, 45.0),
    "fL": (78.0, 100.0),
    "pg": (26.0, 34.0),
    "10*3/uL": (4.0, 11.0),
    "10*6/uL": (3.8, 5.8),
    "10*9/L": (4.0, 11.0),
    "10*12/L": (3.8, 5.8),
    "mm/h": (0.0, 20.0),
    "s": (10.0, 35.0),
    "mmol/mol": (20.0, 42.0),
}

_REF_RANGE_NUM_RE = re.compile(r"(\d+(?:\.\d+)?)\s*[-–to]+\s*(\d+(?:\.\d+)?)", re.IGNORECASE)

_LOINC_CLASS_TO_PANEL: dict[str, str] = {
    "HEM/BC": "Hematology & CBC",
    "CHEM": "Clinical Chemistry",
    "COAG": "Coagulation Panel",
    "UA": "Urinalysis",
    "SERO": "Serology & Immunology",
    "MICRO": "Microbiology",
    "DRUG/TOX": "Toxicology & Drug Monitoring",
    "ALLERGY": "Allergy Panel",
    "END": "Endocrinology",
    "CARD": "Cardiac Markers",
}


def _clean_loinc_display_name(entry: LoincEntry) -> str:
    if entry.short_name and 3 <= len(entry.short_name) <= 46:
        return entry.short_name
    base = entry.component.split("^")[0].strip()
    if 3 <= len(base) <= 48:
        return base
    return entry.long_common_name[:48].strip()


def load_enriched_english_catalog(
    *,
    max_extra_loinc: int = 1500,
    hf_vocab_path: Path = REPO_ROOT / "data" / "external" / "hf_structured" / "multilingual_analyte_vocab.json",
) -> list[CatalogMetric]:
    """Return an enriched English numeric metric catalog combining repo, HF vocab, and LOINC."""
    base_metrics = [m for m in load_metric_catalog() if m.default_ref_low is not None or m.default_ref_high is not None]
    by_code: dict[str, CatalogMetric] = {m.loinc_code: m for m in base_metrics}
    by_name: dict[str, CatalogMetric] = {}
    for m in base_metrics:
        by_name[m.canonical_name.lower()] = m
        for al in m.aliases:
            by_name[al.lower()] = m

    # Merge English analyte vocabulary from ingested HF structured datasets.
    extra_metrics: list[CatalogMetric] = []
    if hf_vocab_path.exists():
        vocab_payload = json.loads(hf_vocab_path.read_text(encoding="utf-8"))
        for idx, item in enumerate(vocab_payload.get("en") or []):
            name = str(item.get("name") or "").strip()
            if not name or len(name) > 52:
                continue
            name_key = name.lower()
            units = [str(u).strip() for u in (item.get("units") or []) if str(u).strip()]
            loinc_codes = [str(c).strip() for c in (item.get("loinc_codes") or []) if str(c).strip()]
            matched = next((by_code[c] for c in loinc_codes if c in by_code), None) or by_name.get(name_key)
            if matched is not None:
                if name_key != matched.canonical_name.lower() and name not in matched.aliases:
                    updated = CatalogMetric(
                        loinc_code=matched.loinc_code,
                        canonical_name=matched.canonical_name,
                        canonical_unit=matched.canonical_unit,
                        panel_name=matched.panel_name,
                        aliases=matched.aliases + (name,),
                        default_ref_low=matched.default_ref_low,
                        default_ref_high=matched.default_ref_high,
                        conventional_unit=matched.conventional_unit,
                        si_unit=matched.si_unit,
                        plausible_min=matched.plausible_min,
                        plausible_max=matched.plausible_max,
                        specimen=matched.specimen,
                        expected_status=matched.expected_status,
                        extra_variants=matched.extra_variants,
                    )
                    by_code[matched.loinc_code] = updated
                    by_name[name_key] = updated
                continue

            # Create a new English CatalogMetric when we have a unit or numeric reference.
            ref_low: float | None = None
            ref_high: float | None = None
            for ref_s in item.get("sample_refs") or []:
                m_ref = _REF_RANGE_NUM_RE.search(str(ref_s))
                if m_ref:
                    lo, hi = float(m_ref.group(1)), float(m_ref.group(2))
                    if hi > lo:
                        ref_low, ref_high = lo, hi
                        break
            unit = units[0] if units else "U/L"
            if ref_low is None or ref_high is None:
                ref_low, ref_high = _LOINC_UNIT_DEFAULT_RANGES.get(unit, (10.0, 100.0))
            code = loinc_codes[0] if loinc_codes else f"HF-EN-{idx:04d}"
            if code in by_code:
                continue
            metric = CatalogMetric(
                loinc_code=code,
                canonical_name=name,
                canonical_unit=unit,
                panel_name="General Chemistry",
                aliases=(),
                default_ref_low=ref_low,
                default_ref_high=ref_high,
                conventional_unit=unit,
                si_unit=units[1] if len(units) > 1 else unit,
                plausible_min=max(0.0, ref_low * 0.1),
                plausible_max=ref_high * 5.0,
                specimen="blood",
            )
            by_code[code] = metric
            by_name[name_key] = metric
            extra_metrics.append(metric)

    # Append top-ranked quantitative English LOINC codes with real UCUM units.
    if max_extra_loinc > 0 and LOINC_TSV_GZ.exists():
        loinc_entries = load_loinc_entries()
        qn_entries = [
            e
            for e in loinc_entries
            if e.scale_type == "Qn" and e.example_ucum_units and e.code not in by_code
        ]
        qn_entries.sort(key=lambda e: (e.common_test_rank, e.code))
        added = 0
        for entry in qn_entries:
            if added >= max_extra_loinc:
                break
            unit = entry.example_ucum_units[0]
            if not unit or unit.startswith("{") or len(unit) > 18:
                continue
            display = _clean_loinc_display_name(entry)
            if not display or len(display) < 3 or display.lower() in by_name:
                continue
            lo, hi = _LOINC_UNIT_DEFAULT_RANGES.get(unit, (5.0, 100.0))
            panel = _LOINC_CLASS_TO_PANEL.get(entry.loinc_class, "Specialty Laboratory")
            aliases_list = []
            if entry.short_name and entry.short_name != display and len(entry.short_name) <= 44:
                aliases_list.append(entry.short_name)
            base_comp = entry.component.split("^")[0].strip()
            if base_comp and base_comp != display and 3 <= len(base_comp) <= 44:
                aliases_list.append(base_comp)
            metric = CatalogMetric(
                loinc_code=entry.code,
                canonical_name=display,
                canonical_unit=unit,
                panel_name=panel,
                aliases=tuple(aliases_list),
                default_ref_low=lo,
                default_ref_high=hi,
                conventional_unit=unit,
                si_unit=entry.example_ucum_units[1] if len(entry.example_ucum_units) > 1 else unit,
                plausible_min=max(0.0, lo * 0.1),
                plausible_max=hi * 5.0,
                specimen=entry.specimen,
            )
            by_code[entry.code] = metric
            by_name[display.lower()] = metric
            extra_metrics.append(metric)
            added += 1

    return list(by_code.values())
