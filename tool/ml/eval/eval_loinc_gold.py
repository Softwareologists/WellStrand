"""Evaluate exported int8 LOINC embedder + int8 index + LightGBM ranker on gold rows."""

from __future__ import annotations

import argparse
import json
import time
from collections import Counter
from pathlib import Path
from typing import Any

from eval.eval_llm_free import OnnxLoincMatcher


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export-dir", type=Path, default=Path("checkpoints/exported"))
    parser.add_argument("--gold", type=Path, default=Path("data/real/user_reports_gold.jsonl"))
    parser.add_argument("--out", type=Path, default=None)
    args = parser.parse_args()

    matcher = OnnxLoincMatcher(args.export_dir)
    rows: list[dict[str, Any]] = []
    with args.gold.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            g = json.loads(line)
            for o in g.get("observations") or ():
                if o.get("loinc_code"):
                    rows.append({"doc_id": g["doc_id"], "lab_family": g.get("lab_family", "unknown"), **o})

    t0 = time.perf_counter()
    top3_embed_only = []
    q_texts_vecs_done = matcher.match_batch(rows)
    elapsed_ms = (time.perf_counter() - t0) * 1000.0

    # Also measure embed-only (no ranker) for honest ablation.
    saved_ranker = matcher.ranker
    matcher.ranker = None
    top3_embed = matcher.match_batch(rows)
    matcher.ranker = saved_ranker

    def _score(preds: list[list[str]]) -> dict[str, Any]:
        t1 = t3 = 0
        by_lab: dict[str, list[int]] = {}
        misses = []
        for r, top in zip(rows, preds):
            lab = r["lab_family"]
            by_lab.setdefault(lab, [0, 0, 0])
            by_lab[lab][2] += 1
            hit1 = bool(top and top[0] == r["loinc_code"])
            hit3 = r["loinc_code"] in top[:3]
            if hit1:
                t1 += 1
                by_lab[lab][0] += 1
            if hit3:
                t3 += 1
                by_lab[lab][1] += 1
            else:
                misses.append(
                    {
                        "doc_id": r["doc_id"],
                        "name": r["name"],
                        "unit": r.get("unit"),
                        "section": r.get("section"),
                        "gold": r["loinc_code"],
                        "pred_top3": top[:3],
                    }
                )
        n = max(len(rows), 1)
        return {
            "total": len(rows),
            "top1": round(t1 / n, 4),
            "top3": round(t3 / n, 4),
            "by_lab": {
                k: {"n": v[2], "top1": round(v[0] / v[2], 4), "top3": round(v[1] / v[2], 4)}
                for k, v in sorted(by_lab.items())
            },
            "sample_misses": misses[:15],
        }

    result = {
        "latency_total_ms": round(elapsed_ms, 2),
        "latency_per_obs_ms": round(elapsed_ms / max(len(rows), 1), 3),
        "embed_only": _score(top3_embed),
        "embed_plus_ranker": _score(q_texts_vecs_done),
    }
    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
