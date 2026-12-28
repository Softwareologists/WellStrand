"""End-to-end CPU evaluation for the hybrid extraction + LOINC pipeline."""

from __future__ import annotations

import argparse
import json
import resource
import time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from eval.eval_llm_free import analyze_failures
from eval.metrics import compute_metrics
from hybrid.pipeline import HybridExtractorPipeline


def _bundle_size_mb(export_dir: Path) -> float:
    total_bytes = 0
    for name in (
        "tier1_tagger_int8.onnx",
        "tier1_calibration.json",
        "loinc_encoder_int8.onnx",
        "loinc_index_int8.bin",
        "loinc_index_scales_f16.bin",
        "loinc_index_meta.json.gz",
        "loinc_tokenizer.json",
        "loinc_ranker.txt",
        "loinc_aliases.json",
        "accept_gate.txt",
        "accept_gate_cal.json",
    ):
        p = export_dir / name
        if p.exists():
            total_bytes += p.stat().st_size
    return round(total_bytes / (1024 * 1024), 2)


def _render_md(name: str, report: dict[str, Any], bundle_mb: float) -> str:
    ov = report["overall"]
    rt = report.get("routing", {})
    lines = [
        f"# WellStrand Hybrid Eval: {name}",
        "",
        "| Metric | Value | Baseline |",
        "|---|---|---|",
        f"| Reports | {ov['reports']} | 3 |",
        f"| Gold / Pred rows | {ov['gold_rows']} / {ov['pred_rows']} | 156 / 239 |",
        f"| Row F1 (exact) | {ov['row_f1_exact']:.4f} | 0.6228 |",
        f"| Label precision / recall | {ov['label_precision']:.4f} / {ov['label_recall']:.4f} | 0.6402 / 0.9808 |",
        f"| Value acc (matched) | {ov['value_accuracy_on_matched']:.4f} | 0.9739 |",
        f"| Unit acc (matched) | {ov['unit_accuracy_on_matched']:.4f} | 0.8872 |",
        f"| Range attachment acc | {ov['range_attachment_accuracy']:.4f} | 0.8954 |",
        f"| Multi-line range acc | {ov['range_attachment_by_style'].get('multi_line', 'n/a')} | 0.4118 |",
        f"| Header/footer/meta FP rate | {ov['header_footer_meta_fp_rate']:.4f} | 0.0000 |",
        f"| Neg-page FPs | {ov['neg_page_false_positives']} | 0 |",
        f"| LOINC top-1 / top-3 | {ov['loinc_top1_accuracy']} / {ov['loinc_top3_accuracy']} | 0.5463 / 0.6111 |",
        f"| Auto-accept rate / precision | {ov['auto_accept_rate']:.4f} / {ov['auto_accept_precision']:.4f} | 0.7531 / 0.5944 |",
        f"| Latency p50 / p95 (ms) | {ov['latency_p50_ms']:.2f} / {ov['latency_p95_ms']:.2f} | 39.60 / 128.79 |",
        f"| Peak RSS (MB) | {ov['peak_rss_mb']:.2f} | 328.50 |",
        "",
        f"**Bundle size**: {bundle_mb:.2f} MB (budget: 50.0 MB)",
        "",
        "## Hybrid Routing Stats",
        "",
        f"- Det-only pages: {rt.get('det_only_pages', 0)}",
        f"- ML-fallback pages: {rt.get('ml_fallback_pages', 0)}",
        f"- Skipped non-lab pages: {rt.get('skipped_non_lab_pages', 0)}",
        f"- FP-filtered rows: {rt.get('fp_filtered_rows', 0)}",
        f"- Deduped summary rows: {rt.get('deduped_summary_rows', 0)}",
        f"- LOINC alias / ML hits: {rt.get('loinc_alias_hits', 0)} / {rt.get('loinc_ml_hits', 0)}",
        "",
        "## By Lab Family",
        "",
        "| Lab | Gold / Pred | Row F1 | Label P/R | Auto-accept Prec | LOINC top-1/top-3 |",
        "|---|---|---|---|---|---|",
    ]
    for lab, m in report["by_lab_family"].items():
        lines.append(
            f"| {lab} | {m['gold_rows']} / {m['pred_rows']} | {m['row_f1_exact']:.4f} | "
            f"{m['label_precision']:.4f} / {m['label_recall']:.4f} | {m['auto_accept_precision']:.4f} | "
            f"{m['loinc_top1_accuracy']} / {m['loinc_top3_accuracy']} |"
        )
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export-dir", type=Path, default=Path("checkpoints/exported_v4"))
    parser.add_argument("--pages", type=Path, required=True)
    parser.add_argument("--gold", type=Path, required=True)
    parser.add_argument("--split", type=str, default=None)
    parser.add_argument("--max-docs", type=int, default=None)
    parser.add_argument("--name", type=str, default="hybrid_v1")
    parser.add_argument("--out-dir", type=Path, default=Path("data/eval_runs"))
    parser.add_argument("--dedup-summary", dest="dedup_summary", action="store_true", default=True)
    parser.add_argument("--no-dedup-summary", dest="dedup_summary", action="store_false")
    parser.add_argument("--no-ml-fallback", action="store_true")
    parser.add_argument("--no-gate", action="store_true")
    args = parser.parse_args()

    pipeline = HybridExtractorPipeline(
        args.export_dir,
        dedup_summary=args.dedup_summary,
        enable_ml_fallback=not args.no_ml_fallback,
        enable_gate=not args.no_gate,
    )

    docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with args.pages.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            p = json.loads(line)
            if args.split is not None and p.get("split") != args.split:
                continue
            docs[p["doc_id"]].append(p)
    doc_ids = sorted(docs.keys())
    if args.max_docs is not None:
        doc_ids = doc_ids[: args.max_docs]
    keep = set(doc_ids)

    gold_reports = []
    with args.gold.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            g = json.loads(line)
            if g["doc_id"] in keep:
                gold_reports.append(g)

    preds: list[dict[str, Any]] = []
    routing_totals: Counter[str] = Counter()
    for doc_id in doc_ids:
        pages = sorted(docs[doc_id], key=lambda x: int(x["page_number"]))
        t0 = time.perf_counter()
        doc_obs, rt = pipeline.extract_document(pages)
        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        peak_rss_mb = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0
        routing_totals.update(rt)
        preds.append(
            {
                "doc_id": doc_id,
                "country": pages[0].get("country", "UNK"),
                "lab_family": pages[0].get("lab_family", "unknown"),
                "split": pages[0].get("split", "unassigned"),
                "ok": True,
                "latency_ms": round(elapsed_ms, 3),
                "peak_rss_mb": round(peak_rss_mb, 2),
                "page_count": len(pages),
                "observations": doc_obs,
            }
        )

    bundle_mb = _bundle_size_mb(args.export_dir)
    metrics = compute_metrics(gold_reports, preds, auto_accept_confidence=pipeline.accept_threshold)
    metrics["routing"] = dict(routing_totals)
    metrics["bundle_mb"] = bundle_mb
    failures = analyze_failures(gold_reports, preds)

    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_dir = args.out_dir / f"{stamp}_{args.name}"
    run_dir.mkdir(parents=True, exist_ok=True)
    with (run_dir / "predictions.jsonl").open("w", encoding="utf-8") as fh:
        for pr in preds:
            fh.write(json.dumps(pr) + "\n")
    (run_dir / "metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    (run_dir / "failures.json").write_text(json.dumps(failures, indent=2), encoding="utf-8")
    (run_dir / "report.md").write_text(_render_md(args.name, metrics, bundle_mb), encoding="utf-8")
    print(f"Saved hybrid eval to {run_dir}")
    print(json.dumps(metrics["overall"], indent=2))
    print("Routing:", json.dumps(metrics["routing"], indent=2))
    print("Failure buckets:", json.dumps(failures["counts"], indent=2))


if __name__ == "__main__":
    main()
