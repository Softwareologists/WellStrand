"""Run the Reiter & Dale pyrealb NLG pipeline and evaluate via eval_bakeoff.py."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path
from typing import Any

from narrative.eval_bakeoff import _parse_spec, run_eval
from narrative.nlg import generate_narrative
from narrative.nlg.cause_registry import load_medlineplus_index


def _load_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def generate_predictions(
    facts_path: Path,
    out_preds: Path,
) -> list[dict[str, Any]]:
    rows = _load_jsonl(facts_path)
    mp_index = load_medlineplus_index()
    # Warm up once before per-item timing.
    if rows:
        generate_narrative(rows[0]["task"], rows[0]["facts"], mp_index=mp_index)

    preds: list[dict[str, Any]] = []
    for row in rows:
        t0 = time.perf_counter()
        text = generate_narrative(row["task"], row["facts"], mp_index=mp_index)
        latency_ms = (time.perf_counter() - t0) * 1000.0
        preds.append(
            {
                "example_id": row["example_id"],
                "task": row["task"],
                "scenario": row.get("scenario", ""),
                "prediction": text,
                "latency_ms": round(latency_ms, 3),
            }
        )

    out_preds.parent.mkdir(parents=True, exist_ok=True)
    out_preds.write_text(
        "\n".join(json.dumps(p, ensure_ascii=False) for p in preds) + "\n",
        encoding="utf-8",
    )
    return preds


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--facts", type=Path, required=True)
    parser.add_argument("--out-preds", type=Path, default=Path("data/eval_runs/preds_nlg_pyrealb.jsonl"))
    parser.add_argument("--out-md", type=Path, default=Path("data/eval_runs/narrative_nlg_report.md"))
    parser.add_argument("--out-json", type=Path, default=Path("data/eval_runs/narrative_nlg_metrics.json"))
    parser.add_argument("--compare", action="append", default=[], help="Extra NAME=PATH predictions to compare")
    parser.add_argument("--samples", type=int, default=25)
    parser.add_argument("--model-name", type=str, default="nlg-microrealizer")
    args = parser.parse_args()

    generate_predictions(args.facts, args.out_preds)
    specs = [(args.model_name, args.out_preds)]
    specs.extend(_parse_spec(s) for s in args.compare)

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
