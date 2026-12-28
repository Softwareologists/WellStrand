"""Run the headless Dart eval harness and write JSON + Markdown reports."""

from __future__ import annotations

import argparse
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from eval.metrics import compute_metrics
from real_data.pdfium_runner import REPO_ROOT, build_dart_env

EVAL_HARNESS = REPO_ROOT / "tool" / "ml" / "dart" / "eval_harness.dart"


def _load_benchmark_gold(corpus_path: Path) -> list[dict[str, Any]]:
    corpus = json.loads(corpus_path.read_text(encoding="utf-8"))
    gold: list[dict[str, Any]] = []
    for c in corpus["cases"]:
        obs = []
        for idx, o in enumerate(c.get("expectedObservations") or []):
            obs.append(
                {
                    "row_id": f"b_{idx}",
                    "source_page": o.get("sourcePage", 1),
                    "name": o["label"],
                    "value": o.get("numericValue"),
                    "text_value": o.get("textValue"),
                    "unit": o.get("unit"),
                    "raw_ref": o.get("rawReferenceText"),
                    "ref_low": o.get("refLow"),
                    "ref_high": o.get("refHigh"),
                    "ref_style": "same_line" if (o.get("refLow") is not None or o.get("refHigh") is not None or o.get("rawReferenceText")) else "none",
                    "specimen": "unknown",
                    "loinc_code": o.get("loincCode"),
                }
            )
        gold.append(
            {
                "doc_id": c["id"],
                "country": c.get("country", "UNK"),
                "lab_family": c.get("provider", "unknown"),
                "split": "benchmark_corpus",
                "negative_pages": [],
                "observations": obs,
            }
        )
    return gold


def _render_markdown(title: str, report: dict[str, Any]) -> str:
    ov = report["overall"]
    lines = [
        f"# WellStrand Baseline Evaluation: {title}",
        "",
        "| Metric | Value |",
        "|---|---|",
        f"| Reports | {ov['reports']} |",
        f"| Gold / Pred rows | {ov['gold_rows']} / {ov['pred_rows']} |",
        f"| Row F1 (exact name+val+unit+ref) | {ov['row_f1_exact']:.4f} |",
        f"| Label F1 | {ov['label_f1']:.4f} |",
        f"| Value accuracy (matched) | {ov['value_accuracy_on_matched']:.4f} |",
        f"| Unit accuracy (matched) | {ov['unit_accuracy_on_matched']:.4f} |",
        f"| Range-attachment accuracy | {ov['range_attachment_accuracy']:.4f} |",
        f"| Header/footer/meta FP rate | {ov['header_footer_meta_fp_rate']:.4f} |",
        f"| LOINC top-1 / top-3 | {ov['loinc_top1_accuracy']} / {ov['loinc_top3_accuracy']} |",
        f"| Auto-accept rate / precision | {ov['auto_accept_rate']:.4f} / {ov['auto_accept_precision']:.4f} |",
        f"| Latency p50 / p95 (ms) | {ov['latency_p50_ms']:.2f} / {ov['latency_p95_ms']:.2f} |",
        f"| Peak RSS (MB) | {ov['peak_rss_mb']:.2f} |",
        "",
        "## Range Attachment by Style",
        "",
        "| Style | Accuracy |",
        "|---|---|",
    ]
    for style, acc in ov["range_attachment_by_style"].items():
        lines.append(f"| `{style}` | {acc:.4f} |")

    lines.extend(["", "## By Country", "", "| Country | Reports | Row F1 (exact) | Label F1 |", "|---|---|---|---|"])
    for country, m in report["by_country"].items():
        lines.append(f"| {country} | {m['reports']} | {m['row_f1_exact']:.4f} | {m['label_f1']:.4f} |")

    return "\n".join(lines) + "\n"


def run_eval(
    *,
    name: str,
    out_dir: Path = Path("data/eval_runs"),
    benchmark_corpus: Path | None = None,
    pages_path: Path | None = None,
    gold_path: Path | None = None,
) -> tuple[dict[str, Any], Path]:
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_dir = out_dir / f"{stamp}_{name}"
    run_dir.mkdir(parents=True, exist_ok=True)
    preds_path = run_dir / "predictions.jsonl"

    cmd = ["dart", "run", str(EVAL_HARNESS), "--out", str(preds_path)]
    if benchmark_corpus is not None:
        cmd.extend(["--benchmark-corpus", str(benchmark_corpus)])
        gold_reports = _load_benchmark_gold(benchmark_corpus)
    elif pages_path is not None and gold_path is not None:
        cmd.extend(["--pages", str(pages_path), "--gold", str(gold_path)])
        gold_reports = [json.loads(ln) for ln in gold_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    else:
        raise ValueError("Provide either benchmark_corpus or both pages_path and gold_path.")

    proc = subprocess.run(cmd, cwd=str(REPO_ROOT), env=build_dart_env(), capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f"eval_harness.dart failed (rc={proc.returncode}):\n{proc.stderr}")

    preds = [json.loads(ln) for ln in preds_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
    report = compute_metrics(gold_reports, preds)

    (run_dir / "metrics.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    (run_dir / "report.md").write_text(_render_markdown(name, report), encoding="utf-8")
    return report, run_dir


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", default="baseline")
    parser.add_argument("--out-dir", type=Path, default=Path("data/eval_runs"))
    parser.add_argument("--benchmark-corpus", type=Path)
    parser.add_argument("--pages", type=Path)
    parser.add_argument("--gold", type=Path)
    args = parser.parse_args()

    report, run_dir = run_eval(
        name=args.name,
        out_dir=args.out_dir,
        benchmark_corpus=args.benchmark_corpus,
        pages_path=args.pages,
        gold_path=args.gold,
    )
    print(f"Report written to {run_dir}")
    print(json.dumps(report["overall"], indent=2))


if __name__ == "__main__":
    main()
