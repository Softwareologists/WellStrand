"""Build balanced contrastive and binary LOINC matching training pairs.

Positives come from LOINC names/variants, MetricCatalog aliases, multilingual
aliases, and optional train-split real aliases. Hard negatives cover:
  - same_component_diff_specimen (primary)
  - same_component_diff_scale (Qn vs Ord/Nom)
  - same_component_diff_method
  - high_lexical_overlap_diff_component
Plus explicit unmatched non-lab negative queries so models don't hallucinate
matches on headers, metadata, or guideline labels.
"""

from __future__ import annotations

import hashlib
import json
import random
import re
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

from synth.content_sources import (
    LoincEntry,
    load_loinc_entries,
    load_metric_catalog,
    load_optional_loinc_variants,
)

# General UK/US/Indian clinical report spelling & acronym aliases mapped to LOINC codes.
CLINICAL_ENGLISH_ALIASES: dict[str, tuple[str, ...]] = {
    "718-7": ("Haemoglobin", "Haemoglobin (Hb)", "Hemoglobin (Hb)", "Hb %"),
    "4544-3": ("PCV", "Packed Cell Volume", "Packed Cell Volume (PCV)", "PCV / Hematocrit", "Haematocrit"),
    "789-8": ("RBC Count", "Total RBC", "Total RBC Count", "Red Blood Cell Count", "Erythrocyte Count"),
    "787-2": ("MCV", "Mean Corpuscular Volume (MCV)"),
    "785-6": ("MCH", "Mean Corpuscular Hemoglobin (MCH)", "Mean Corpuscular Haemoglobin"),
    "786-4": ("MCHC", "Mean Corp. Hemo. Conc (MCHC)", "Mean Corpuscular Hemoglobin Conc"),
    "788-0": ("R.D.W", "RDW", "RDW-CV", "Red Cell Distribution Width (RDW-CV)"),
    "6690-2": ("Total Leucocyte Count (TLC)", "TLC", "Total Leucocyte Count (WBC)", "Total WBC Count", "WBC Count"),
    "777-3": ("Platelet Count", "PLT", "Thrombocyte Count"),
    "770-8": ("Neutrophils %", "Polymorphs %", "DLC Neutrophils"),
    "736-9": ("Lymphocytes %", "DLC Lymphocytes"),
    "713-8": ("Eosinophils %", "DLC Eosinophils"),
    "5905-5": ("Monocytes %", "DLC Monocytes"),
    "706-2": ("Basophils %", "DLC Basophils"),
    "751-8": ("Absolute Neutrophil Count", "ANC", "Neutrophils Absolute Count"),
    "731-0": ("Absolute Lymphocyte Count", "ALC", "Lymphocytes Absolute Count"),
    "711-2": ("Absolute Eosinophil Count", "AEC", "Eosinophils Absolute Count"),
    "742-7": ("Absolute Monocyte Count", "AMC", "Monocytes Absolute Count"),
    "704-7": ("Absolute Basophil Count", "ABC", "Basophils Absolute Count"),
    "4537-7": ("E.S.R", "ESR", "Erythrocyte Sedimentation Rate (ESR)"),
    "4548-4": ("HbA1c", "Glycosylated Hemoglobin", "Glycated Haemoglobin (HbA1c)"),
    "2345-7": ("FBS", "Fasting Blood Sugar", "FBS - Fasting Blood Sugar (Glucose)", "Glucose, Fasting"),
    "2339-0": ("Random Blood Sugar", "RBS", "Blood Sugar Random"),
    "2093-3": ("Cholesterol, Total", "Total Cholesterol", "Serum Cholesterol"),
    "2571-8": ("Triglycerides", "Serum Triglycerides", "TG"),
    "2085-9": ("HDL Cholesterol", "HDL-C", "HDL Cholesterol - Direct"),
    "13457-7": ("LDL Cholesterol", "LDL-C", "Calculated LDL"),
    "18262-6": ("LDL Cholesterol - Direct", "Direct LDL"),
    "13458-5": ("VLDL Cholesterol", "VLDL-C"),
    "43396-1": ("Non-HDL Cholesterol", "Non HDL Cholesterol"),
    "1975-2": ("Bilirubin, Total", "Total Bilirubin", "Serum Bilirubin Total"),
    "1968-7": ("Bilirubin, Direct", "Direct Bilirubin", "Conjugated Bilirubin"),
    "1971-1": ("Bilirubin, Indirect", "Indirect Bilirubin", "Unconjugated Bilirubin"),
    "1920-8": ("SGOT", "AST", "AST / SGOT", "Aspartate Aminotransferase (AST/SGOT)"),
    "1742-6": ("SGPT", "ALT", "ALT / SGPT", "Alanine Aminotransferase (ALT/SGPT)"),
    "6768-6": ("Alkaline Phosphatase", "ALP", "Serum ALP"),
    "2324-2": ("GGT", "GGTP", "Gamma Glutamyl Transferase", "Gamma Glutamyl Transpeptidase (GGT)"),
    "2885-2": ("Protein, Total", "Total Protein", "Serum Total Protein"),
    "1751-7": ("Albumin", "Serum Albumin"),
    "10834-0": ("Globulin", "Serum Globulin"),
    "1759-0": ("A/G Ratio", "Albumin/Globulin Ratio", "A:G Ratio"),
    "2160-0": ("Creatinine", "Serum Creatinine", "Creatinine, Serum"),
    "3094-0": ("Blood Urea Nitrogen", "BUN", "Serum BUN"),
    "3091-6": ("Urea", "Blood Urea", "Serum Urea"),
    "3084-1": ("Uric Acid", "Serum Uric Acid"),
    "33914-3": ("eGFR", "Estimated GFR", "Est. Glomerular Filtration Rate (eGFR)"),
    "2951-2": ("Sodium", "Sodium, Serum", "Serum Sodium", "Na+"),
    "2823-3": ("Potassium", "Potassium, Serum", "Serum Potassium", "K+"),
    "2075-0": ("Chloride", "Chloride, Serum", "Serum Chloride", "Cl-"),
    "17861-6": ("Calcium", "Calcium, Serum", "Total Calcium"),
    "3016-3": ("TSH", "Thyroid Stimulating Hormone", "TSH Ultrasensitive"),
    "3053-6": ("Total T3", "Total Triiodothyronine (T3)", "T3"),
    "3026-2": ("Total T4", "Total Thyroxine (T4)", "T4"),
    "3051-0": ("Free T3", "FT3"),
    "3024-7": ("Free T4", "FT4"),
    "1989-3": ("25-Hydroxyvitamin D", "25-OH Vitamin D (Total)", "Vitamin D Total"),
    "2132-9": ("Vitamin B12", "Vitamin B-12", "Cyanocobalamin"),
    "30522-7": ("High Sensitivity CRP", "hs-CRP", "High Sensitivity C-Reactive Protein (HS-CRP)"),
    "2500-7": ("TIBC", "Total Iron Binding Capacity"),
    "2498-4": ("Iron", "Serum Iron"),
    "2276-4": ("Ferritin", "Serum Ferritin"),
    "5778-6": ("Urine Colour", "Urine Color", "Colour"),
    "5767-9": ("Urine Transparency", "Urine Appearance", "Transparency"),
    "5803-2": ("Urine pH", "pH Urine"),
    "5811-5": ("Urine Specific Gravity", "Sp. Gravity"),
    "5804-0": ("Urine Protein", "Protein Urine"),
    "5792-7": ("Urine Glucose", "Glucose Urine"),
}

NON_LAB_NEGATIVE_QUERIES: tuple[str, ...] = (
    "Patient Name",
    "Date of Birth",
    "Specimen Collected",
    "Date Reported",
    "Ordering Physician",
    "Page 1 of 4",
    "Reference Interval",
    "Observed Value",
    "Biological Reference Range",
    "Department of Pathology",
    "NABL Accredited Laboratory",
    "Clinical Significance",
    "Conditions of Reporting",
    "Final Report",
    "Sample ID",
    "Laboratory Address",
    "Desirable Cutoff",
    "Borderline High",
    "Interpretation Notes",
    "End of Report",
    "Method: Spectrophotometry",
    "Scan QR to Verify",
    "Doctor Signature",
    "Report Availability Summary",
    "Comments and Notes",
    "Fasting Status",
    "Barcode Number",
    "Billing Summary",
    "Invoice Total",
    "Client Account",
    "Normal Values",
    "Abnormal Flag",
    "Lab Director",
    "Confidential Medical Record",
    "Sample Type",
    "Collected Time",
    "Received Time",
    "Authorized Signatory",
    "Please Consult Your Doctor",
    "Tests Outside Reference Range",
)


def _norm_key(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", text.lower()).strip()


def _entry_text(entry: LoincEntry) -> str:
    unit = entry.example_ucum_units[0] if entry.example_ucum_units else ""
    parts = [entry.long_common_name]
    if entry.short_name:
        parts.append(entry.short_name)
    if entry.system:
        parts.append(entry.system)
    if unit:
        parts.append(unit)
    return " | ".join(parts)


def _is_val_key(query_key: str, val_fraction: float, seed: int) -> bool:
    digest = hashlib.sha256(f"{seed}:{query_key}".encode("utf-8")).hexdigest()
    bucket = int(digest[:8], 16) / 0xFFFFFFFF
    return bucket < val_fraction


def _tokenize(text: str) -> set[str]:
    return {t for t in re.findall(r"[a-z0-9]+", text.lower()) if len(t) >= 3}


def _jitter_surface(query: str, rng: random.Random) -> str:
    mode = rng.random()
    if mode < 0.2:
        return query.upper()
    if mode < 0.4:
        return query.lower()
    if mode < 0.55:
        return re.sub(r"[,;/]", " ", query).strip()
    return query


def build_loinc_pairs(
    *,
    out_dir: Path = Path("data/loinc"),
    max_entries: int | None = None,
    max_hard_negatives: int = 4,
    val_fraction: float = 0.15,
    seed: int = 42,
    real_train_aliases: list[dict[str, str]] | None = None,
) -> dict[str, Any]:
    """Generate balanced contrastive and 50/50 binary LOINC pairs with disjoint splits.

    When ``max_entries`` is ``None`` (the default), every bundled lab LOINC code in
    ``assets/loinc/loinc_lab_subset.tsv.gz`` is included with at least one hard negative.
    """
    rng = random.Random(seed)
    entries = load_loinc_entries()
    entries_sorted = sorted(entries, key=lambda e: (e.common_test_rank, e.code))
    by_code = {e.code: e for e in entries}

    # Index all entries by normalized component, first token, and LOINC class for O(N) mining.
    by_component: dict[str, list[LoincEntry]] = defaultdict(list)
    by_first_token: dict[str, list[LoincEntry]] = defaultdict(list)
    by_class: dict[str, list[LoincEntry]] = defaultdict(list)
    for e in entries:
        comp_key = _norm_key(e.component.split(".")[0])
        if comp_key:
            by_component[comp_key].append(e)
            first = comp_key.split()[0]
            if len(first) >= 3:
                by_first_token[first].append(e)
        by_class[e.loinc_class or "OTHER"].append(e)

    def mine_hard_negatives(entry: LoincEntry) -> list[dict[str, str]]:
        comp_key = _norm_key(entry.component.split(".")[0])
        siblings = [s for s in by_component.get(comp_key, ()) if s.code != entry.code]
        picked: list[dict[str, str]] = []
        used_codes = {entry.code}

        diff_spec = [s for s in siblings if s.specimen != entry.specimen]
        diff_scale = [s for s in siblings if s.specimen == entry.specimen and s.scale_type != entry.scale_type]
        diff_method = [
            s
            for s in siblings
            if s.specimen == entry.specimen
            and s.scale_type == entry.scale_type
            and s.component != entry.component
        ]
        # Prefer same-class/prefix confusable components for lexical overlap hard negatives.
        first_tok = comp_key.split()[0] if comp_key else ""
        comp_toks = _tokenize(entry.component)
        lexical_pool = [
            s
            for s in by_first_token.get(first_tok, ())[:120]
            if s.code != entry.code
            and _norm_key(s.component.split(".")[0]) != comp_key
            and bool(comp_toks & _tokenize(s.component))
        ]
        class_pool = by_class.get(entry.loinc_class or "OTHER", ())

        buckets = [
            ("same_component_diff_specimen", diff_spec),
            ("same_component_diff_scale", diff_scale),
            ("same_component_diff_method", diff_method),
            ("high_lexical_overlap_diff_component", lexical_pool),
        ]
        for reason, pool in buckets:
            if len(picked) >= max_hard_negatives:
                break
            candidates = [c for c in pool if c.code not in used_codes]
            if not candidates:
                continue
            choice = rng.choice(candidates[:20])
            used_codes.add(choice.code)
            picked.append(
                {
                    "loinc_code": choice.code,
                    "reason": reason,
                    "text": _entry_text(choice),
                }
            )

        # Ensure every single LOINC code has at least one hard negative (top up from same class).
        if len(picked) < max_hard_negatives and class_pool:
            # Sample deterministically without copying large class pools.
            for _ in range(8):
                if len(picked) >= max_hard_negatives:
                    break
                choice = class_pool[rng.randrange(len(class_pool))]
                if choice.code not in used_codes:
                    used_codes.add(choice.code)
                    picked.append(
                        {
                            "loinc_code": choice.code,
                            "reason": "same_class_diff_component",
                            "text": _entry_text(choice),
                        }
                    )
        if not picked and len(entries) > 1:
            while True:
                choice = entries[rng.randrange(len(entries))]
                if choice.code != entry.code:
                    picked.append(
                        {
                            "loinc_code": choice.code,
                            "reason": "same_class_diff_component",
                            "text": _entry_text(choice),
                        }
                    )
                    break
        return picked

    # Collect positive queries grouped by (normalized_query, loinc_code) for zero-leak splits.
    raw_positives: list[dict[str, Any]] = []
    seen_pairs: set[tuple[str, str]] = set()

    def add_positive(
        entry: LoincEntry,
        query: str,
        lang: str,
        source: str,
        section_hint: str | None = None,
    ) -> None:
        q = query.strip()
        if not q or len(q) < 2:
            return
        key = (_norm_key(q), entry.code)
        if not key[0] or key in seen_pairs:
            return
        seen_pairs.add(key)
        hns = mine_hard_negatives(entry)
        raw_positives.append(
            {
                "query": q,
                "query_language": lang,
                "query_source": source,
                "unit": entry.example_ucum_units[0] if entry.example_ucum_units else None,
                "section_hint": section_hint,
                "specimen": entry.specimen,
                "scale_type": entry.scale_type,
                "label": 1,
                "positive_loinc": entry.code,
                "positive_text": _entry_text(entry),
                "negative_loinc": None,
                "negative_text": None,
                "negative_reason": None,
                "hard_negatives": hns,
                "_split_key": key[0],
            }
        )

    # 1. Curated MetricCatalog aliases + multilingual variants.
    for metric in load_metric_catalog():
        entry = by_code.get(metric.loinc_code)
        if entry is None:
            continue
        add_positive(entry, metric.canonical_name, "en", "metric_catalog_canonical", metric.panel_name)
        for alias in metric.aliases[:4]:
            add_positive(entry, _jitter_surface(alias, rng), "en", "metric_catalog_alias", metric.panel_name)
        for lang, names in metric.extra_variants.items():
            for name in names[:2]:
                add_positive(entry, name, lang, "multilingual_builtin", metric.panel_name)

    # 2. Optional LOINC LinguisticVariants CSVs.
    for code, lang_names in load_optional_loinc_variants().items():
        entry = by_code.get(code)
        if entry is None:
            continue
        for lang, name in lang_names[:3]:
            add_positive(entry, name, lang, "loinc_linguistic_variant")

    # 3. Curated UK/US/Indian clinical English aliases.
    for code, aliases in CLINICAL_ENGLISH_ALIASES.items():
        entry = by_code.get(code)
        if entry is None:
            continue
        for alias in aliases:
            add_positive(entry, alias, "en", "clinical_english_alias")
            add_positive(entry, _jitter_surface(alias, rng), "en", "clinical_english_alias")

    # 4. Optional real train-split aliases (never pass val/test aliases here).
    for item in real_train_aliases or []:
        entry = by_code.get(item.get("loinc_code", ""))
        if entry is not None and item.get("query"):
            add_positive(entry, item["query"], item.get("language", "en"), "real_train_alias", item.get("section"))

    # 4. Cover all bundled LOINC entries (or top max_entries if capped for tests).
    selected = entries_sorted if max_entries is None else entries_sorted[:max_entries]
    for entry in selected:
        add_positive(entry, entry.component, "en", "loinc_component")
        if entry.short_name:
            add_positive(entry, entry.short_name, "en", "loinc_shortname")
        if entry.long_common_name:
            add_positive(entry, entry.long_common_name, "en", "loinc_long_common_name")
        if entry.related_names:
            add_positive(entry, rng.choice(entry.related_names[:5]), "en", "loinc_related_name")

    # Assign disjoint train/val splits by normalized query text.
    train_contrastive: list[dict[str, Any]] = []
    val_contrastive: list[dict[str, Any]] = []
    pair_idx = 0

    for item in raw_positives:
        split_key = item.pop("_split_key")
        item["pair_id"] = f"lp_{pair_idx:06d}"
        pair_idx += 1
        if _is_val_key(split_key, val_fraction, seed):
            val_contrastive.append(item)
        else:
            train_contrastive.append(item)

    # Explicit unmatched/non-lab negative queries for both contrastive and binary views.
    for q in NON_LAB_NEGATIVE_QUERIES:
        rec = {
            "pair_id": f"lp_{pair_idx:06d}",
            "query": q,
            "query_language": "en",
            "query_source": "non_lab_negative",
            "unit": None,
            "section_hint": None,
            "specimen": "unknown",
            "scale_type": None,
            "label": 0,
            "positive_loinc": None,
            "positive_text": None,
            "negative_loinc": None,
            "negative_text": None,
            "negative_reason": "unmatched_non_lab",
            "hard_negatives": [],
        }
        pair_idx += 1
        if _is_val_key(_norm_key(q), val_fraction, seed):
            val_contrastive.append(rec)
        else:
            train_contrastive.append(rec)

    def build_binary_pairs(contrastive_rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
        """Build a strictly 50/50 balanced binary (query, candidate) dataset."""
        positives = [r for r in contrastive_rows if r["label"] == 1 and r["hard_negatives"]]
        binary: list[dict[str, Any]] = []
        b_idx = 0
        for r in positives:
            binary.append(
                {
                    "pair_id": f"bp_{b_idx:06d}",
                    "query": r["query"],
                    "query_language": r["query_language"],
                    "query_source": r["query_source"],
                    "unit": r["unit"],
                    "section_hint": r["section_hint"],
                    "specimen": r["specimen"],
                    "scale_type": r["scale_type"],
                    "label": 1,
                    "positive_loinc": r["positive_loinc"],
                    "positive_text": r["positive_text"],
                    "negative_loinc": None,
                    "negative_text": None,
                    "negative_reason": None,
                    "hard_negatives": [],
                }
            )
            b_idx += 1
            hn = rng.choice(r["hard_negatives"])
            binary.append(
                {
                    "pair_id": f"bp_{b_idx:06d}",
                    "query": r["query"],
                    "query_language": r["query_language"],
                    "query_source": r["query_source"],
                    "unit": r["unit"],
                    "section_hint": r["section_hint"],
                    "specimen": r["specimen"],
                    "scale_type": r["scale_type"],
                    "label": 0,
                    "positive_loinc": None,
                    "positive_text": None,
                    "negative_loinc": hn["loinc_code"],
                    "negative_text": hn["text"],
                    "negative_reason": hn["reason"],
                    "hard_negatives": [],
                }
            )
            b_idx += 1
        rng.shuffle(binary)
        return binary

    train_binary = build_binary_pairs(train_contrastive)
    val_binary = build_binary_pairs(val_contrastive)

    out_dir.mkdir(parents=True, exist_ok=True)
    for fname, rows in (
        ("pairs_train.jsonl", train_contrastive),
        ("pairs_val.jsonl", val_contrastive),
        ("pairs_binary_train.jsonl", train_binary),
        ("pairs_binary_val.jsonl", val_binary),
    ):
        with (out_dir / fname).open("w", encoding="utf-8") as fh:
            for row in rows:
                fh.write(json.dumps(row, ensure_ascii=False) + "\n")

    hn_reasons: Counter[str] = Counter()
    specimen_counts: Counter[str] = Counter()
    scale_counts: Counter[str] = Counter()
    lang_counts: Counter[str] = Counter()
    for r in train_contrastive + val_contrastive:
        specimen_counts[r["specimen"]] += 1
        scale_counts[r.get("scale_type") or "none"] += 1
        lang_counts[r["query_language"]] += 1
        for hn in r["hard_negatives"]:
            hn_reasons[hn["reason"]] += 1

    train_bin_labels = Counter(r["label"] for r in train_binary)
    val_bin_labels = Counter(r["label"] for r in val_binary)
    unique_covered = {r["positive_loinc"] for r in train_contrastive + val_contrastive if r["positive_loinc"]}
    stats = {
        "total_bundled_loinc_codes": len(entries),
        "unique_loinc_codes_covered": len(unique_covered),
        "contrastive_train": len(train_contrastive),
        "contrastive_val": len(val_contrastive),
        "binary_train_total": len(train_binary),
        "binary_train_labels": {str(k): v for k, v in sorted(train_bin_labels.items())},
        "binary_val_total": len(val_binary),
        "binary_val_labels": {str(k): v for k, v in sorted(val_bin_labels.items())},
        "hard_negative_reasons": dict(hn_reasons),
        "specimens": dict(specimen_counts),
        "scales": dict(scale_counts),
        "languages": dict(lang_counts),
    }
    (out_dir / "stats.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    return stats
