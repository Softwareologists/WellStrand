"""Evaluate narrative model predictions and emit a side-by-side Markdown bake-off report."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any

from narrative.verifier import verify_narrative


def _load_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def score_predictions(
    facts_rows: list[dict[str, Any]],
    pred_rows: list[dict[str, Any]],
    *,
    model_name: str,
    size_mb: float | None = None,
) -> tuple[dict[str, Any], dict[str, str]]:
    facts_by_id = {str(r["example_id"]): r for r in facts_rows}
    outputs_by_id: dict[str, str] = {}

    total = 0
    ok_n = 0
    num_ok_n = 0
    safe_ok_n = 0
    fmt_ok_n = 0
    word_counts: list[int] = []
    latencies: list[float] = []
    issue_counts: dict[str, int] = {}

    for row in pred_rows:
        ex_id = str(row["example_id"])
        src = facts_by_id.get(ex_id)
        if src is None:
            continue
        output = str(row.get("prediction", row.get("target", ""))).strip()
        outputs_by_id[ex_id] = output
        res = verify_narrative(src["task"], src["facts"], output)
        total += 1
        if res.ok:
            ok_n += 1
        if res.numeric_ok:
            num_ok_n += 1
        if res.safety_ok:
            safe_ok_n += 1
        if res.format_ok:
            fmt_ok_n += 1
        word_counts.append(len(output.split()))
        if "latency_ms" in row and row["latency_ms"] is not None:
            latencies.append(float(row["latency_ms"]))
        for issue in res.issues:
            key = issue.split(":", 1)[0]
            issue_counts[key] = issue_counts.get(key, 0) + 1

    denom = max(1, total)
    metrics = {
        "model": model_name,
        "count": total,
        "verifier_pass_rate": round(ok_n / denom, 4),
        "numeric_fidelity_rate": round(num_ok_n / denom, 4),
        "safety_pass_rate": round(safe_ok_n / denom, 4),
        "format_pass_rate": round(fmt_ok_n / denom, 4),
        "mean_words": round(sum(word_counts) / max(1, len(word_counts)), 1),
        "mean_latency_ms": round(sum(latencies) / len(latencies), 1) if latencies else None,
        "size_mb": round(size_mb, 2) if size_mb is not None else None,
        "issue_counts": dict(sorted(issue_counts.items())),
    }
    return metrics, outputs_by_id


def render_markdown_report(
    metrics_list: list[dict[str, Any]],
    facts_rows: list[dict[str, Any]],
    outputs_by_model: dict[str, dict[str, str]],
    *,
    sample_count: int = 20,
) -> str:
    lines = [
        "# Narrative D2T Bake-Off Report",
        "",
        "| Model | Count | Verifier Pass | Numeric Fidelity | Safety Pass | Format Pass | Mean Words | Latency (ms) | Size (MB) |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for m in metrics_list:
        lat = f"{m['mean_latency_ms']:.1f}" if m["mean_latency_ms"] is not None else "-"
        sz = f"{m['size_mb']:.2f}" if m["size_mb"] is not None else "-"
        lines.append(
            f"| `{m['model']}` | {m['count']} | {m['verifier_pass_rate'] * 100:.1f}% | "
            f"{m['numeric_fidelity_rate'] * 100:.1f}% | {m['safety_pass_rate'] * 100:.1f}% | "
            f"{m['format_pass_rate'] * 100:.1f}% | {m['mean_words']:.1f} | {lat} | {sz} |"
        )

    lines.extend(["", "## Side-by-Side Samples", ""])
    sample_rows = facts_rows[:sample_count]
    for row in sample_rows:
        ex_id = str(row["example_id"])
        lines.append(f"### `{ex_id}` ({row['task']} / {row.get('scenario', '')})")
        lines.append("")
        for m in metrics_list:
            name = m["model"]
            out = outputs_by_model.get(name, {}).get(ex_id, "(missing)")
            lines.append(f"**{name}:**")
            lines.append("")
            lines.append(f"> {out.replace(chr(10), chr(10) + '> ')}")
            lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def _parse_spec(raw: str) -> tuple[str, Path]:
    if "=" not in raw:
        raise ValueError(f"Expected NAME=PATH for --predictions, got {raw!r}")
    name, path_str = raw.split("=", 1)
    return name.strip(), Path(path_str.strip())


def run_eval(
    *,
    facts_path: Path,
    prediction_specs: list[tuple[str, Path]],
    out_md: Path,
    out_json: Path | None = None,
    sample_count: int = 20,
) -> list[dict[str, Any]]:
    facts_rows = _load_jsonl(facts_path)
    metrics_list: list[dict[str, Any]] = []
    outputs_by_model: dict[str, dict[str, str]] = {}

    for name, pred_path in prediction_specs:
        pred_rows = _load_jsonl(pred_path)
        metrics, outs = score_predictions(facts_rows, pred_rows, model_name=name)
        metrics_list.append(metrics)
        outputs_by_model[name] = outs

    out_md.parent.mkdir(parents=True, exist_ok=True)
    md = render_markdown_report(metrics_list, facts_rows, outputs_by_model, sample_count=sample_count)
    out_md.write_text(md, encoding="utf-8")
    if out_json is not None:
        out_json.parent.mkdir(parents=True, exist_ok=True)
        out_json.write_text(json.dumps(metrics_list, indent=2) + "\n", encoding="utf-8")
    return metrics_list


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--facts", type=Path, required=True)
    parser.add_argument("--predictions", action="append", required=True, help="NAME=PATH_TO_JSONL")
    parser.add_argument("--out-md", type=Path, default=Path("data/eval_runs/narrative_bakeoff_report.md"))
    parser.add_argument("--out-json", type=Path, default=None)
    parser.add_argument("--samples", type=int, default=20)
    args = parser.parse_args()

    specs = [_parse_spec(s) for s in args.predictions]
    metrics = run_eval(
        facts_path=args.facts,
        prediction_specs=specs,
        out_md=args.out_md,
        out_json=args.out_json,
        sample_count=args.samples,
    )
    print(json.dumps(metrics, indent=2))


if __name__ == "__main__":
    main()
