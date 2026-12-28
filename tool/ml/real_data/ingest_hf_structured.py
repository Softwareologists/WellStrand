"""Ingest structured non-PDF labels from all 5 downloaded Hugging Face datasets."""

from __future__ import annotations

import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

DEFAULT_HF_DIR = Path("data/external/hf")
DEFAULT_OUT_DIR = Path("data/external/hf_structured")


def _iter_jsonl(path: Path) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    out: list[dict[str, Any]] = []
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if line.strip():
                out.append(json.loads(line))
    return out


def _register_vocab(
    vocab: dict[str, dict[str, dict[str, Any]]],
    language: str,
    name: str | None,
    unit: str | None,
    ref_text: str | None,
    loinc_code: str | None = None,
) -> None:
    if not name or not str(name).strip():
        return
    clean_name = str(name).strip()
    lang_key = (language or "und").strip().lower()
    entry = vocab[lang_key].setdefault(
        clean_name.lower(),
        {"name": clean_name, "units": set(), "refs": set(), "loinc_codes": set(), "count": 0},
    )
    entry["count"] += 1
    if unit and str(unit).strip():
        entry["units"].add(str(unit).strip())
    if ref_text and str(ref_text).strip() and len(entry["refs"]) < 5:
        entry["refs"].add(str(ref_text).strip())
    if loinc_code and str(loinc_code).strip():
        entry["loinc_codes"].add(str(loinc_code).strip())


def ingest_insight2(
    root: Path,
    vocab: dict[str, dict[str, dict[str, Any]]],
) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    if not root.exists():
        return records
    files = sorted(root.glob("cases_*.jsonl")) + sorted((root / "sft").glob("*.jsonl"))
    for jf in files:
        split_tag = jf.stem if jf.parent.name == "sft" else "cases"
        for idx, row in enumerate(_iter_jsonl(jf)):
            lang = str(row.get("language") or "und").lower()
            obs: list[dict[str, Any]] = []
            for item in row.get("results") or []:
                if not isinstance(item, dict):
                    continue
                low = item.get("ref_low")
                high = item.get("ref_high")
                ref_text = f"{low} - {high}" if low is not None and high is not None else None
                obs.append(
                    {
                        "name": item.get("analyte"),
                        "value": item.get("value"),
                        "unit": item.get("unit"),
                        "ref_low": low,
                        "ref_high": high,
                        "ref_text": ref_text,
                        "flag": item.get("flag"),
                    }
                )
                _register_vocab(vocab, lang, item.get("analyte"), item.get("unit"), ref_text)
            rec_id = str(row.get("case_id") or f"{split_tag}_{idx}")
            records.append(
                {
                    "source_dataset": "kantesti/insight-2-lab-reports",
                    "source_file": str(jf.relative_to(root)),
                    "record_id": f"{split_tag}:{rec_id}",
                    "language": lang,
                    "document_class": "laboratory",
                    "lab_style": split_tag,
                    "unit_system": None,
                    "decimal_sep": None,
                    "observations": obs,
                    "traps": [],
                    "errata": [],
                }
            )
    return records


def ingest_labreportbench(
    root: Path,
    vocab: dict[str, dict[str, dict[str, Any]]],
) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    if not root.exists():
        return records
    files = (
        sorted((root / "data").glob("*.jsonl"))
        + sorted((root / "examples").glob("*.jsonl"))
        + sorted((root / "tests").glob("*.jsonl"))
    )
    for jf in files:
        for idx, row in enumerate(_iter_jsonl(jf)):
            lang = str(row.get("language") or "und").lower()
            obs: list[dict[str, Any]] = []
            for item in row.get("analytes") or []:
                if not isinstance(item, dict):
                    continue
                ref_text = item.get("ref_text")
                if not ref_text and item.get("ref_low") is not None and item.get("ref_high") is not None:
                    ref_text = f"{item.get('ref_low')} - {item.get('ref_high')}"
                name = item.get("label") or item.get("canonical_label")
                obs.append(
                    {
                        "name": name,
                        "canonical_name": item.get("canonical_label"),
                        "code": item.get("code"),
                        "panel": item.get("panel"),
                        "value": item.get("value"),
                        "text_value": item.get("value_text"),
                        "unit": item.get("unit"),
                        "ref_low": item.get("ref_low"),
                        "ref_high": item.get("ref_high"),
                        "ref_text": ref_text,
                        "flag": item.get("lab_flag_shown") or item.get("status"),
                        "previous_value": item.get("previous_value"),
                    }
                )
                _register_vocab(vocab, lang, name, item.get("unit"), ref_text)
            rec_id = str(row.get("id") or f"{jf.stem}_{idx}")
            records.append(
                {
                    "source_dataset": "kantesti/LabReportBench",
                    "source_file": str(jf.relative_to(root)),
                    "record_id": f"{jf.stem}:{rec_id}",
                    "language": lang,
                    "document_class": "laboratory",
                    "lab_style": row.get("lab_style"),
                    "unit_system": row.get("unit_system"),
                    "decimal_sep": row.get("decimal_sep"),
                    "observations": obs,
                    "traps": list(row.get("traps") or []),
                    "errata": [],
                }
            )
    return records


def ingest_medextract(
    root: Path,
    vocab: dict[str, dict[str, dict[str, Any]]],
) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    if not root.exists():
        return records

    errata_by_report: dict[str, list[dict[str, Any]]] = defaultdict(list)
    errata_path = root / "extracted" / "benchmark" / "errata.jsonl"
    for err in _iter_jsonl(errata_path):
        rid = str(err.get("report_id") or "")
        if rid:
            errata_by_report[rid].append(err)

    def _load_gt_obs(gt_path: Path, lang: str) -> list[dict[str, Any]]:
        if not gt_path.exists():
            return []
        gt_data = json.loads(gt_path.read_text(encoding="utf-8"))
        obs: list[dict[str, Any]] = []
        for item in gt_data.get("results") or []:
            if not isinstance(item, dict):
                continue
            ref_text = item.get("reference_range") or None
            obs.append(
                {
                    "name": item.get("test_name"),
                    "loinc_code": item.get("loinc"),
                    "value": item.get("value"),
                    "unit": item.get("unit"),
                    "ref_text": ref_text,
                    "flag": item.get("flag"),
                    "panel": item.get("panel"),
                    "previous_value": item.get("previous_value"),
                }
            )
            _register_vocab(vocab, lang, item.get("test_name"), item.get("unit"), ref_text, item.get("loinc"))
        return obs

    # Source reports (en-US, es-ES, es-MX) with full ground truth & layout metadata.
    for locale in ("en-US", "es-ES", "es-MX"):
        src_path = root / "extracted" / locale / "source" / "reports.jsonl"
        lang = locale.split("-")[0].lower()
        for idx, row in enumerate(_iter_jsonl(src_path)):
            rid = str(row.get("report_id") or f"{locale}_{idx}")
            gt_rel = row.get("ground_truth")
            obs = _load_gt_obs(src_path.parent / gt_rel, lang) if gt_rel else []
            records.append(
                {
                    "source_dataset": "AdrianPerez3/medextract-synthetic-lab-reports-starter",
                    "source_file": str(src_path.relative_to(root)),
                    "record_id": f"{locale}:{rid}",
                    "language": lang,
                    "document_class": "laboratory",
                    "lab_style": row.get("layout_id") or row.get("template_family_id"),
                    "unit_system": None,
                    "decimal_sep": "." if locale == "en-US" else ",",
                    "observations": obs,
                    "traps": [],
                    "errata": errata_by_report.get(rid, []),
                }
            )

    # Benchmark reports (with errata warnings).
    bm_path = root / "extracted" / "benchmark" / "reports.jsonl"
    for idx, row in enumerate(_iter_jsonl(bm_path)):
        rid = str(row.get("report_id") or f"bm_{idx}")
        gt_rel = row.get("ground_truth")
        obs = _load_gt_obs(bm_path.parent / gt_rel, "es") if gt_rel else []
        records.append(
            {
                "source_dataset": "AdrianPerez3/medextract-synthetic-lab-reports-starter",
                "source_file": str(bm_path.relative_to(root)),
                "record_id": f"benchmark:{rid}",
                "language": "es",
                "document_class": "laboratory",
                "lab_style": row.get("family"),
                "unit_system": None,
                "decimal_sep": row.get("decimal_mark"),
                "observations": obs,
                "traps": [row["condition"]] if row.get("condition") else [],
                "errata": errata_by_report.get(rid, []),
            }
        )

    # Reader-challenge key rows.
    kr_path = root / "extracted" / "reader-challenge" / "key-rows.jsonl"
    for idx, row in enumerate(_iter_jsonl(kr_path)):
        cells = row.get("cells") or {}
        name = row.get("name") or cells.get("name")
        unit = cells.get("current_unit")
        ref_text = cells.get("reference")
        _register_vocab(vocab, "es", name, unit, ref_text)
        records.append(
            {
                "source_dataset": "AdrianPerez3/medextract-synthetic-lab-reports-starter",
                "source_file": str(kr_path.relative_to(root)),
                "record_id": f"reader_challenge:{row.get('id') or idx}",
                "language": "es",
                "document_class": "laboratory",
                "lab_style": "reader_challenge",
                "unit_system": None,
                "decimal_sep": None,
                "observations": [
                    {
                        "name": name,
                        "value": cells.get("current_value"),
                        "unit": unit,
                        "ref_text": ref_text,
                        "flag": row.get("explicit_flag"),
                        "previous_value": cells.get("prior_1_value"),
                        "specimen": row.get("specimen"),
                    }
                ],
                "traps": list(row.get("features") or []),
                "errata": [],
            }
        )

    # Keep standalone errata rows not already attached to a report.
    seen_bm_ids = {str(r.get("report_id") or "") for r in _iter_jsonl(bm_path)}
    for rid, errs in sorted(errata_by_report.items()):
        if rid not in seen_bm_ids:
            records.append(
                {
                    "source_dataset": "AdrianPerez3/medextract-synthetic-lab-reports-starter",
                    "source_file": str(errata_path.relative_to(root)),
                    "record_id": f"errata:{rid}",
                    "language": "es",
                    "document_class": "laboratory",
                    "lab_style": "errata_only",
                    "unit_system": None,
                    "decimal_sep": None,
                    "observations": [],
                    "traps": [],
                    "errata": errs,
                }
            )
    return records


def ingest_ru_benchmark(root: Path) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    if not root.exists():
        return records
    for jf in sorted((root / "annotations").glob("*.jsonl")):
        for idx, row in enumerate(_iter_jsonl(jf)):
            doc_class = str(row.get("document_class") or "unknown")
            records.append(
                {
                    "source_dataset": "apararti/ru-lab-reports-benchmark",
                    "source_file": str(jf.relative_to(root)),
                    "record_id": f"{jf.stem}:{row.get('session_id') or idx}",
                    "language": "ru",
                    "document_class": doc_class,
                    "lab_style": row.get("template"),
                    "unit_system": "si",
                    "decimal_sep": ",",
                    "observations": [],
                    "traps": [] if doc_class == "laboratory" else ["non_lab_negative"],
                    "errata": [],
                }
            )
    return records


def ingest_sree1577(
    root: Path,
    vocab: dict[str, dict[str, dict[str, Any]]],
) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    if not root.exists():
        return records
    gt_dir = root / "ground_truth"
    if not gt_dir.exists():
        return records
    for jf in sorted(gt_dir.glob("*.json")):
        if jf.name.endswith(".boxes.json") or jf.name.endswith("_bbox.json"):
            continue
        data = json.loads(jf.read_text(encoding="utf-8"))
        doc_type = str(data.get("document_type") or "")
        is_lab = "lab" in jf.stem.lower() or "cbc" in doc_type.lower() or "profile" in doc_type.lower()
        fields = data.get("fields") or {}
        obs: list[dict[str, Any]] = []
        for item in fields.get("results") or fields.get("tests") or []:
            if isinstance(item, dict):
                name = item.get("name") or item.get("test_name")
                unit = item.get("unit")
                ref_text = item.get("reference_range") or item.get("ref_range")
                obs.append({"name": name, "value": item.get("value"), "unit": unit, "ref_text": ref_text})
                _register_vocab(vocab, "en", name, unit, ref_text)
        records.append(
            {
                "source_dataset": "sree1577/synthetic-lab-report-ocr-sample",
                "source_file": str(jf.relative_to(root)),
                "record_id": jf.stem,
                "language": "en",
                "document_class": "laboratory" if is_lab else "unknown",
                "lab_style": data.get("variant") or data.get("sample_class"),
                "unit_system": None,
                "decimal_sep": ".",
                "observations": obs,
                "traps": [] if is_lab else ["non_lab_negative"],
                "errata": [],
            }
        )
    return records


def ingest_all_hf_structured(
    hf_dir: Path = DEFAULT_HF_DIR,
    out_dir: Path = DEFAULT_OUT_DIR,
) -> dict[str, Any]:
    vocab: dict[str, dict[str, dict[str, Any]]] = defaultdict(dict)
    records: list[dict[str, Any]] = []
    records.extend(ingest_insight2(hf_dir / "kantesti_insight_2_lab_reports", vocab))
    records.extend(ingest_labreportbench(hf_dir / "kantesti_labreportbench", vocab))
    records.extend(ingest_medextract(hf_dir / "adrianperez3_medextract_synthetic_lab_reports_starter", vocab))
    records.extend(ingest_ru_benchmark(hf_dir / "apararti_ru_lab_reports_benchmark"))
    records.extend(ingest_sree1577(hf_dir / "sree1577_synthetic_lab_report_ocr_sample", vocab))

    out_dir.mkdir(parents=True, exist_ok=True)
    reports_path = out_dir / "structured_reports.jsonl"
    vocab_path = out_dir / "multilingual_analyte_vocab.json"
    stats_path = out_dir / "stats.json"

    by_dataset: Counter[str] = Counter()
    by_language: Counter[str] = Counter()
    by_class: Counter[str] = Counter()
    total_obs = 0
    total_errata = 0

    with reports_path.open("w", encoding="utf-8") as fh:
        for rec in records:
            by_dataset[rec["source_dataset"]] += 1
            by_language[rec["language"]] += 1
            by_class[rec["document_class"]] += 1
            total_obs += len(rec["observations"])
            total_errata += len(rec["errata"])
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

    serial_vocab: dict[str, list[dict[str, Any]]] = {}
    for lang in sorted(vocab.keys()):
        items = sorted(vocab[lang].values(), key=lambda e: (-e["count"], e["name"].lower()))
        serial_vocab[lang] = [
            {
                "name": e["name"],
                "units": sorted(e["units"]),
                "sample_refs": sorted(e["refs"]),
                "loinc_codes": sorted(e["loinc_codes"]),
                "count": e["count"],
            }
            for e in items
        ]
    vocab_path.write_text(json.dumps(serial_vocab, ensure_ascii=False, indent=2), encoding="utf-8")

    stats = {
        "total_records": len(records),
        "total_observations": total_obs,
        "total_errata": total_errata,
        "languages_in_reports": len(by_language),
        "languages_in_vocab": len(serial_vocab),
        "unique_vocab_entries": sum(len(v) for v in serial_vocab.values()),
        "by_dataset": dict(by_dataset),
        "by_document_class": dict(by_class),
        "by_language": dict(sorted(by_language.items())),
    }
    stats_path.write_text(json.dumps(stats, ensure_ascii=False, indent=2), encoding="utf-8")
    return stats


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hf-dir", type=Path, default=DEFAULT_HF_DIR)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    args = parser.parse_args()
    stats = ingest_all_hf_structured(args.hf_dir, args.out_dir)
    print(json.dumps(stats, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
