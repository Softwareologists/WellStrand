"""Behavioral tests for WellStrand ML data pipeline, schemas, balance, and eval metrics."""

from __future__ import annotations

import json
import re
from pathlib import Path

import jsonschema
import pytest

from eval.metrics import compute_metrics
from loinc_pairs.builder import build_loinc_pairs
from real_data.phi_scrubber import PhiScrubber
from real_data.prelabel_remote import UnscrubbedPhiError, format_page_prompt, prelabel_documents
from real_data.review_cli import promote_verified
from real_data.split_manager import build_splits
from synth.template_profiler import profile_real_pages

SCHEMAS_DIR = Path(__file__).resolve().parents[1] / "schemas"


def _load_schema(name: str) -> dict:
    return json.loads((SCHEMAS_DIR / name).read_text(encoding="utf-8"))


def test_phi_scrubber_redacts_common_identifiers_and_preserves_geometry() -> None:
    scrubber = PhiScrubber()
    page = {
        "height": 800.0,
        "full_text": (
            "Patient Name: Jane Doe\n"
            "DOB: 04/21/1988\n"
            "SSN: 123-45-6789\n"
            "Phone: (517) 260-0631\n"
            "Email: jane.doe@example.org\n"
            "7089 Crest Dr\n"
            "MRN: AB123456\n"
            "Ordering: Dr. John Smith\n"
            "Hemoglobin 13.4 g/dL 12.0 - 16.0"
        ),
        "blocks": [
            {"id": 0, "text": "Patient Name: Jane Doe", "left": 20, "top": 40, "right": 180, "bottom": 52},
            {"id": 1, "text": "DOB: 04/21/1988", "left": 20, "top": 56, "right": 120, "bottom": 68},
            {"id": 2, "text": "Hemoglobin", "left": 20, "top": 200, "right": 90, "bottom": 212},
            {"id": 3, "text": "13.4", "left": 120, "top": 200, "right": 145, "bottom": 212},
        ],
    }
    scrubbed, report = scrubber.scrub_page(page)
    assert scrubbed["phi_scrubbed"] is True
    assert "Jane Doe" not in scrubbed["full_text"]
    assert "04/21/1988" not in scrubbed["full_text"]
    assert "123-45-6789" not in scrubbed["full_text"]
    assert "jane.doe@example.org" not in scrubbed["full_text"]
    assert "AB123456" not in scrubbed["full_text"]
    assert "Hemoglobin 13.4 g/dL 12.0 - 16.0" in scrubbed["full_text"]
    # Bbox geometry is untouched.
    assert scrubbed["blocks"][0]["left"] == 20
    assert scrubbed["blocks"][0]["right"] == 180
    assert scrubbed["blocks"][2]["text"] == "Hemoglobin"
    assert report.get("patient_name", 0) >= 1
    assert report.get("dob", 0) >= 1
    assert report.get("ssn", 0) >= 1


def test_phi_scrubber_handles_word_level_out_of_order_pdfium_boxes() -> None:
    scrubber = PhiScrubber()
    page = {
        "height": 842.0,
        "full_text": (
            "Aarav Sharma(32Y/M)\n"
            "Patient Name : UHID/MR No : ABCD.1234567890\n"
            "Ref Doctor : Dr.Meera Iyer\n"
            "Contact: 9876543210. Call 080-12345678\n"
            "Hemoglobin 13.4 g/dL"
        ),
        "blocks": [
            # Intentionally stored value-before-label like real PDFium content streams.
            {"id": 0, "text": "Aarav", "left": 96.0, "top": 108.2, "right": 124.0, "bottom": 118.0},
            {"id": 1, "text": "Sharma(32Y/M)", "left": 127.0, "top": 108.2, "right": 190.0, "bottom": 118.0},
            {"id": 2, "text": "Patient", "left": 25.0, "top": 108.0, "right": 50.0, "bottom": 118.0},
            {"id": 3, "text": "Name", "left": 53.0, "top": 108.0, "right": 78.0, "bottom": 118.0},
            {"id": 4, "text": ":", "left": 91.0, "top": 108.0, "right": 94.0, "bottom": 118.0},
            {"id": 5, "text": "Collected", "left": 302.0, "top": 108.0, "right": 345.0, "bottom": 118.0},
            {"id": 6, "text": ":", "left": 350.0, "top": 108.0, "right": 353.0, "bottom": 118.0},
            {"id": 7, "text": "UHID/MR", "left": 25.0, "top": 122.0, "right": 65.0, "bottom": 132.0},
            {"id": 8, "text": "No", "left": 68.0, "top": 122.0, "right": 82.0, "bottom": 132.0},
            {"id": 9, "text": ":", "left": 91.0, "top": 122.0, "right": 94.0, "bottom": 132.0},
            {"id": 10, "text": "ABCD.1234567890", "left": 98.0, "top": 122.0, "right": 180.0, "bottom": 132.0},
            {"id": 11, "text": "Ref", "left": 25.0, "top": 136.0, "right": 42.0, "bottom": 146.0},
            {"id": 12, "text": "Doctor", "left": 45.0, "top": 136.0, "right": 74.0, "bottom": 146.0},
            {"id": 13, "text": ":", "left": 91.0, "top": 136.0, "right": 94.0, "bottom": 146.0},
            {"id": 14, "text": "Dr.Meera", "left": 98.0, "top": 136.0, "right": 140.0, "bottom": 146.0},
            {"id": 15, "text": "Iyer", "left": 143.0, "top": 136.0, "right": 165.0, "bottom": 146.0},
            {"id": 16, "text": "9876543210.", "left": 25.0, "top": 150.0, "right": 85.0, "bottom": 160.0},
            {"id": 17, "text": "080-12345678", "left": 90.0, "top": 150.0, "right": 150.0, "bottom": 160.0},
            {"id": 18, "text": "Hemoglobin", "left": 25.0, "top": 240.0, "right": 85.0, "bottom": 250.0},
        ],
    }
    scrubbed, _ = scrubber.scrub_page(page)
    blob = " ".join(b["text"] for b in scrubbed["blocks"])
    for leaked in ("Aarav", "Sharma", "ABCD.1234567890", "Meera", "Iyer", "9876543210", "080-12345678"):
        assert leaked not in blob
        assert leaked not in scrubbed["full_text"]
    assert "Collected" in blob
    assert "Hemoglobin" in blob
    assert "(32Y/M)" in blob
    assert all(b["text"] for b in scrubbed["blocks"])
    assert scrubbed["blocks"][0]["left"] == 96.0


def test_remote_prelabeler_refuses_unscrubbed_pages(tmp_path: Path) -> None:
    pages_file = tmp_path / "pages.jsonl"
    pages_file.write_text(
        json.dumps(
            {
                "doc_id": "d1",
                "page_number": 1,
                "width": 595,
                "height": 842,
                "country": "US",
                "lab_family": "lab_a",
                "phi_scrubbed": False,
                "boxes": [{"id": 0, "text": "Jane Doe", "left": 0, "top": 0, "right": 50, "bottom": 10}],
            }
        )
        + "\n",
        encoding="utf-8",
    )
    with pytest.raises(UnscrubbedPhiError):
        format_page_prompt([json.loads(pages_file.read_text(encoding="utf-8"))])
    with pytest.raises(UnscrubbedPhiError):
        prelabel_documents(pages_file, tmp_path / "out.jsonl", llm_caller=lambda *a, **kw: {})


def test_remote_prelabeler_and_review_promote_validate_schema(tmp_path: Path) -> None:
    pages_file = tmp_path / "pages.jsonl"
    pages_file.write_text(
        json.dumps(
            {
                "doc_id": "d1",
                "pdf_sha256": "a" * 64,
                "source": "real_volunteer",
                "page_number": 1,
                "width": 595,
                "height": 842,
                "country": "US",
                "lab_family": "lab_a",
                "language": "en",
                "split": "train",
                "phi_scrubbed": True,
                "boxes": [{"id": 0, "text": "Hemoglobin", "left": 10, "top": 100, "right": 80, "bottom": 112}],
            }
        )
        + "\n",
        encoding="utf-8",
    )
    fake_draft = {
        "report_title": "CBC",
        "vendor_name": "Sample Lab",
        "report_date": "2026-01-10",
        "negative_pages": [],
        "observations": [
            {
                "row_id": "p1_r0",
                "source_page": 1,
                "name": "Hemoglobin",
                "value": 13.4,
                "text_value": None,
                "unit": "g/dL",
                "raw_ref": "12.0 - 16.0",
                "ref_low": 12.0,
                "ref_high": 16.0,
                "ref_style": "same_line",
                "flag": None,
                "section": "CBC",
                "specimen": "blood",
                "loinc_code": "718-7",
                "is_abnormal": False,
                "box_ids": [0],
            }
        ],
    }
    pre_path = tmp_path / "prelabels.jsonl"
    gold_path = tmp_path / "gold.jsonl"
    prelabel_documents(pages_file, pre_path, llm_caller=lambda *a, **kw: fake_draft)
    promoted = promote_verified(pre_path, gold_path, doc_ids=["d1"])
    assert promoted == 1
    gold_rec = json.loads(gold_path.read_text(encoding="utf-8").strip())
    assert gold_rec["label_status"] == "verified"
    jsonschema.validate(instance=gold_rec, schema=_load_schema("report_gold.schema.json"))


def test_split_manager_holds_out_country_and_lab_families_without_leakage() -> None:
    docs = []
    idx = 0
    for country, labs in [
        ("US", ["us_a", "us_b", "us_c"]),
        ("IN", ["in_a", "in_b", "in_c", "in_d"]),
        ("GB", ["gb_a", "gb_b"]),
        ("AU", ["au_a"]),
    ]:
        for lab in labs:
            for k in range(2):
                docs.append(
                    {
                        "doc_id": f"doc_{idx}",
                        "pdf_sha256": f"{idx:064x}",
                        "country": country,
                        "lab_family": lab,
                    }
                )
                idx += 1

    manifest = build_splits(docs, heldout_lab_fraction=0.30, min_heldout_countries=1, seed=7)
    assert len(manifest["heldout_countries"]) >= 1
    assert len(manifest["heldout_lab_families"]) >= 1
    hc = set(manifest["heldout_countries"])
    hl = set(manifest["heldout_lab_families"])
    for d in docs:
        sp = manifest["assignments"][d["doc_id"]]
        if sp in {"train", "val"}:
            assert d["country"] not in hc
            assert d["lab_family"] not in hl


def test_loinc_pairs_are_balanced_schema_valid_and_disjoint(tmp_path: Path) -> None:
    stats = build_loinc_pairs(out_dir=tmp_path, max_entries=200, val_fraction=0.2, seed=13)
    schema = _load_schema("loinc_pair.schema.json")

    assert stats["binary_train_labels"]["0"] == stats["binary_train_labels"]["1"]
    assert stats["binary_val_labels"]["0"] == stats["binary_val_labels"]["1"]
    assert "same_component_diff_specimen" in stats["hard_negative_reasons"]
    assert stats["binary_train_total"] > 0

    train_queries = set()
    val_queries = set()
    for fname, qset in (("pairs_train.jsonl", train_queries), ("pairs_val.jsonl", val_queries)):
        for line in (tmp_path / fname).read_text(encoding="utf-8").splitlines():
            rec = json.loads(line)
            jsonschema.validate(instance=rec, schema=schema)
            qset.add(rec["query"].lower().strip())
    assert train_queries.isdisjoint(val_queries)


def test_template_profiler_extracts_geometry_from_real_pages(tmp_path: Path) -> None:
    pages_file = tmp_path / "scrubbed_pages.jsonl"
    pages_file.write_text(
        json.dumps(
            {
                "doc_id": "pub_test",
                "lab_family": "custom_lab_de",
                "country": "DE",
                "language": "de",
                "width": 595.28,
                "height": 841.89,
                "is_likely_scanned": False,
                "boxes": [
                    {"id": 0, "text": "Hämoglobin", "left": 35.0, "top": 200.0, "right": 110.0, "bottom": 210.0},
                    {"id": 1, "text": "13,4", "left": 220.0, "top": 200.0, "right": 240.0, "bottom": 210.0},
                    {"id": 2, "text": "Kreatinin", "left": 35.0, "top": 214.0, "right": 100.0, "bottom": 224.0},
                ],
            }
        )
        + "\n",
        encoding="utf-8",
    )
    profiles = profile_real_pages(pages_file)
    de = next(p for p in profiles if p["lab_family"] == "custom_lab_de")
    assert de["source_pages_profiled"] == 1
    assert de["median_box_height"] == 10.0
    assert de["median_line_spacing"] == 14.0


def test_eval_metrics_computes_all_six_metric_groups() -> None:
    gold = [
        {
            "doc_id": "d1",
            "country": "US",
            "lab_family": "lab_a",
            "split": "test_heldout_lab",
            "negative_pages": [2],
            "observations": [
                {
                    "row_id": "r1",
                    "source_page": 1,
                    "name": "Hemoglobin",
                    "value": 13.4,
                    "text_value": None,
                    "unit": "g/dL",
                    "raw_ref": "12.0 - 16.0",
                    "ref_low": 12.0,
                    "ref_high": 16.0,
                    "ref_style": "same_line",
                    "loinc_code": "718-7",
                },
                {
                    "row_id": "r2",
                    "source_page": 1,
                    "name": "Glucose",
                    "value": 95.0,
                    "text_value": None,
                    "unit": "mg/dL",
                    "raw_ref": "70 - 99",
                    "ref_low": 70.0,
                    "ref_high": 99.0,
                    "ref_style": "next_line",
                    "loinc_code": "2345-7",
                },
            ],
        }
    ]
    preds = [
        {
            "doc_id": "d1",
            "latency_ms": 12.5,
            "peak_rss_mb": 48.0,
            "observations": [
                {
                    "name": "Hemoglobin",
                    "value": 13.4,
                    "text_value": None,
                    "unit": "g/dL",
                    "raw_ref": "12.0 - 16.0",
                    "ref_low": 12.0,
                    "ref_high": 16.0,
                    "source_page": 1,
                    "confidence": 0.92,
                    "needs_review": False,
                    "loinc_top3": ["718-7"],
                },
                {
                    "name": "Glucose",
                    "value": 95.0,
                    "text_value": None,
                    "unit": "mg/dL",
                    "raw_ref": None,
                    "ref_low": None,
                    "ref_high": None,
                    "source_page": 1,
                    "confidence": 0.55,
                    "needs_review": True,
                    "loinc_top3": ["9999-9", "2345-7"],
                },
                {
                    "name": "Page Footer Noise",
                    "value": 1.0,
                    "text_value": None,
                    "unit": None,
                    "raw_ref": None,
                    "ref_low": None,
                    "ref_high": None,
                    "source_page": 2,
                    "confidence": 0.9,
                    "needs_review": False,
                    "loinc_top3": [],
                },
            ],
        }
    ]
    report = compute_metrics(gold, preds, auto_accept_confidence=0.75)
    ov = report["overall"]
    assert ov["label_recall"] == 1.0
    assert ov["range_attachment_by_style"]["same_line"] == 1.0
    assert ov["range_attachment_by_style"]["next_line"] == 0.0
    assert ov["neg_page_false_positives"] == 1
    assert ov["loinc_top1_accuracy"] == 0.5
    assert ov["loinc_top3_accuracy"] == 1.0
    assert ov["auto_accept_precision"] == 0.5
    assert ov["latency_p50_ms"] == 12.5
    assert ov["peak_rss_mb"] == 48.0


def test_real_and_synthetic_smoke_outputs_validate_against_schemas() -> None:
    page_schema = _load_schema("tagger_page.schema.json")
    gold_schema = _load_schema("report_gold.schema.json")

    real_pages = Path("data/real/scrubbed_pages.jsonl")
    if real_pages.exists():
        for line in real_pages.read_text(encoding="utf-8").splitlines():
            if line.strip():
                rec = json.loads(line)
                jsonschema.validate(instance=rec, schema=page_schema)
                assert rec["phi_scrubbed"] is True

    syn_stats = Path("data/synthetic/stats.json")
    if syn_stats.exists():
        stats = json.loads(syn_stats.read_text(encoding="utf-8"))
        # Verify positive/negative balance across pages, quantitative, and qualitative observations.
        assert 0.2 <= stats["negative_page_ratio"] <= 0.7
        qb = stats["quantitative_balance"]
        assert abs(qb.get("normal", 0) - qb.get("abnormal", 0)) <= 2
        qlb = stats["qualitative_balance"]
        assert abs(qlb.get("positive", 0) - qlb.get("negative", 0)) <= 2
        assert stats["mean_box_alignment_coverage"] >= 0.95
        assert stats["overflow_pages"] == 0
        assert stats["incomplete_observations"] == 0
        assert stats["orphan_row_cells"] == 0

        # Stream line-by-line so large 10k-report runs validate cleanly in constant memory.
        page_count = 0
        with Path("data/synthetic/pages.jsonl").open("r", encoding="utf-8") as fh:
            for idx, line in enumerate(fh):
                if not line.strip():
                    continue
                page_rec = json.loads(line)
                page_count += 1
                if stats.get("english_only"):
                    assert page_rec["language"] == "en"
                if idx < 100 or idx % 500 == 0:
                    jsonschema.validate(instance=page_rec, schema=page_schema)
                sec_links_by_row: dict[str, int] = {}
                for b in page_rec["boxes"]:
                    assert b["role"] is not None
                    if b["link_type"] == "row_to_section" and b["row_id"]:
                        sec_links_by_row[b["row_id"]] = sec_links_by_row.get(b["row_id"], 0) + 1
                assert all(cnt == 1 for cnt in sec_links_by_row.values())
        assert page_count == stats["total_pages"]

        report_count = 0
        with Path("data/synthetic/reports.jsonl").open("r", encoding="utf-8") as fh:
            for idx, line in enumerate(fh):
                if not line.strip():
                    continue
                rep_rec = json.loads(line)
                report_count += 1
                if stats.get("english_only"):
                    assert rep_rec["language"] == "en"
                if idx < 100 or idx % 200 == 0:
                    jsonschema.validate(instance=rep_rec, schema=gold_schema)
        assert report_count == stats["reports"]

    loinc_stats = Path("data/loinc/stats.json")
    if loinc_stats.exists():
        ls = json.loads(loinc_stats.read_text(encoding="utf-8"))
        assert ls["unique_loinc_codes_covered"] == ls["total_bundled_loinc_codes"]
        assert ls["binary_train_labels"]["0"] == ls["binary_train_labels"]["1"]
        assert ls["binary_val_labels"]["0"] == ls["binary_val_labels"]["1"]


def test_public_sample_sources_use_direct_https_urls() -> None:
    cfg_path = Path(__file__).resolve().parents[1] / "real_data" / "public_sample_sources.json"
    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    sources = cfg["sources"]
    assert len(sources) >= 20
    ids = set()
    families = set()
    countries = set()
    for src in sources:
        assert src["url"].startswith("https://")
        assert "vertexaisearch" not in src["url"]
        assert src["id"] not in ids
        ids.add(src["id"])
        families.add(src["lab_family"])
        countries.add(src["country"])
    assert len(families) >= 10
    assert len(countries) >= 4


def test_template_profiler_emits_page_archetypes_for_heterogeneous_reports(tmp_path: Path) -> None:
    pages_file = tmp_path / "scrubbed_pages.jsonl"
    records = [
        {
            "doc_id": "pub_multi",
            "lab_family": "multi_lab_x",
            "country": "IN",
            "language": "en",
            "width": 595.28,
            "height": 841.89,
            "is_likely_scanned": False,
            "boxes": [
                {"id": 0, "text": "Cover", "left": 200.0, "top": 300.0, "right": 260.0, "bottom": 320.0},
            ],
        },
        {
            "doc_id": "pub_multi",
            "lab_family": "multi_lab_x",
            "country": "IN",
            "language": "en",
            "width": 595.28,
            "height": 841.89,
            "is_likely_scanned": False,
            "boxes": [
                {"id": i, "text": f"t{i}", "left": float((i % 5) * 100 + 20), "top": float(180 + (i // 5) * 14), "right": float((i % 5) * 100 + 60), "bottom": float(190 + (i // 5) * 14)}
                for i in range(60)
            ],
        },
    ]
    pages_file.write_text("\n".join(json.dumps(r) for r in records) + "\n", encoding="utf-8")
    profiles = profile_real_pages(pages_file)
    multi = next(p for p in profiles if p["lab_family"] == "multi_lab_x")
    assert len(multi["page_archetypes"]) == 2
    families = {p["lab_family"] for p in profiles}
    assert {"apollo_multi_page", "agilus_srl_multi_page", "pharmeasy_thyrocare_multi_page"}.issubset(families)


def test_multipage_heterogeneous_modes_are_anonymized_and_switch_layouts() -> None:
    import random

    from synth.content_sources import load_metric_catalog
    from synth.multipage_modes import MULTI_PAGE_MODES, build_heterogeneous_doc_spec

    catalog = [m for m in load_metric_catalog() if m.default_ref_low is not None or m.default_ref_high is not None]
    rng = random.Random(99)
    q_flag = [False]
    ql_flag = [False]

    def _nq() -> bool:
        q_flag[0] = not q_flag[0]
        return q_flag[0]

    def _nql() -> bool:
        ql_flag[0] = not ql_flag[0]
        return ql_flag[0]

    for mode in MULTI_PAGE_MODES:
        pages_ctx, observations, negative_pages, page_spans = build_heterogeneous_doc_spec(
            mode=mode,
            catalog=catalog,
            rng=rng,
            next_quant_abn=_nq,
            next_qual_pos=_nql,
        )
        assert len(pages_ctx) >= 6
        assert len(pages_ctx) == len(page_spans)
        assert len(negative_pages) >= 2
        assert len(observations) >= 7
        archetypes = {p["archetype"] for p in pages_ctx}
        assert len(archetypes) >= 6
        blob = json.dumps({"pages": pages_ctx, "obs": observations})
        assert not re.search(r"[a-zA-Z0-9._%+\-]+@(?!example\.invalid\b)[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}", blob)
        assert not re.search(r"\b\d{3}-\d{2}-\d{4}\b", blob)


def test_hf_fetcher_helpers_and_local_artifacts_validate_schemas() -> None:
    from real_data.fetch_hf_datasets import DEFAULT_REPOS, build_hf_resolve_url, repo_slug

    assert len(DEFAULT_REPOS) == 5
    assert repo_slug("kantesti/LabReportBench") == "kantesti_labreportbench"
    assert build_hf_resolve_url("org/repo", "sub/file.pdf") == "https://huggingface.co/datasets/org/repo/resolve/main/sub/file.pdf"

    page_schema = _load_schema("tagger_page.schema.json")
    gold_schema = _load_schema("report_gold.schema.json")

    for p_path in (Path("data/real/hf_pdf_pages.jsonl"), Path("data/real/user_reports_pages.jsonl")):
        if p_path.exists():
            for line in p_path.read_text(encoding="utf-8").splitlines():
                if line.strip():
                    rec = json.loads(line)
                    jsonschema.validate(instance=rec, schema=page_schema)
                    assert rec["phi_scrubbed"] is True

    user_gold = Path("data/real/user_reports_gold.jsonl")
    if user_gold.exists():
        for line in user_gold.read_text(encoding="utf-8").splitlines():
            if line.strip():
                rec = json.loads(line)
                jsonschema.validate(instance=rec, schema=gold_schema)
                assert rec["phi_scrubbed"] is True
                assert rec["label_status"] == "verified"


def test_hf_structured_ingestion_helpers_and_stats(tmp_path: Path) -> None:
    from real_data.ingest_hf_structured import ingest_all_hf_structured

    fake_hf = tmp_path / "hf"
    insight_dir = fake_hf / "kantesti_insight_2_lab_reports"
    insight_dir.mkdir(parents=True)
    (insight_dir / "cases_001.jsonl").write_text(
        json.dumps(
            {
                "case_id": "K1",
                "language": "de",
                "results": [{"analyte": "Hämoglobin", "value": 13.5, "unit": "g/dL", "ref_low": 12.0, "ref_high": 16.0, "flag": None}],
            }
        )
        + "\n",
        encoding="utf-8",
    )
    out_dir = tmp_path / "out"
    stats = ingest_all_hf_structured(fake_hf, out_dir)
    assert stats["total_records"] == 1
    assert stats["total_observations"] == 1
    assert stats["languages_in_vocab"] == 1
    vocab = json.loads((out_dir / "multilingual_analyte_vocab.json").read_text(encoding="utf-8"))
    assert vocab["de"][0]["name"] == "Hämoglobin"

    real_stats = Path("data/external/hf_structured/stats.json")
    if real_stats.exists():
        rs = json.loads(real_stats.read_text(encoding="utf-8"))
        assert rs["total_records"] > 30000
        assert rs["languages_in_vocab"] >= 40
        assert rs["by_document_class"].get("unknown", 0) > 0


def test_enriched_english_catalog_and_extra_layout_modes() -> None:
    import random

    from synth.content_sources import load_enriched_english_catalog
    from synth.extra_modes import EXTRA_LAYOUT_MODES, build_extra_doc_spec

    catalog = load_enriched_english_catalog(max_extra_loinc=1500)
    assert len(catalog) > 1000

    rng = random.Random(7)
    q = [False]
    ql = [False]

    def _nq() -> bool:
        q[0] = not q[0]
        return q[0]

    def _nql() -> bool:
        ql[0] = not ql[0]
        return ql[0]

    profile = {"decimal_sep": ",", "unit_system": "si"}
    for mode in EXTRA_LAYOUT_MODES:
        pages_ctx, observations, negative_pages, page_spans = build_extra_doc_spec(
            mode=mode,
            catalog=catalog,
            profile=profile,
            rng=rng,
            next_quant_abn=_nq,
            next_qual_pos=_nql,
            include_negative_page=True,
        )
        assert len(pages_ctx) == len(page_spans) >= 1
        if mode == "non_lab_negative_doc":
            assert observations == []
            assert negative_pages == [1]
        else:
            assert len(observations) >= 10
            assert 2 in negative_pages
            if mode == "cumulative_3visit":
                roles = {sp[1] for sp in page_spans[0]}
                assert "previous_value" in roles

