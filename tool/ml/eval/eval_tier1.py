"""Evaluate a Tier 1 PyTorch checkpoint on synthetic val and/or held-out real reports.

Strictly uses tool/ml/eval/metrics.py (compute_metrics) so numbers are directly
comparable to the existing Dart baseline.
"""

from __future__ import annotations

import argparse
import json
import resource
import time
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np
import torch

from decoding.box_decoder import decode_page_observations
from eval.metrics import compute_metrics
from features.box_features import (
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
)
from models.tier1_tagger import Tier1BoxTaggerLinker


def _load_model(ckpt_path: Path, device: torch.device) -> tuple[Tier1BoxTaggerLinker, dict[str, Any]]:
    ckpt = torch.load(ckpt_path, map_location=device, weights_only=False)
    model = Tier1BoxTaggerLinker(**ckpt["config"]).to(device)
    model.load_state_dict(ckpt["model_state"])
    model.eval()
    return model, ckpt


def _load_pages_grouped(pages_path: Path, *, split_filter: str | None = None) -> dict[str, list[dict[str, Any]]]:
    docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    with pages_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            p = json.loads(line)
            if split_filter is not None and p.get("split") != split_filter:
                continue
            docs[p["doc_id"]].append(p)
    for doc_id in docs:
        docs[doc_id].sort(key=lambda x: int(x["page_number"]))
    return docs


def _load_gold(gold_path: Path, *, doc_ids: set[str] | None = None) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    with gold_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            g = json.loads(line)
            if doc_ids is not None and g["doc_id"] not in doc_ids:
                continue
            out.append(g)
    return out


@torch.no_grad()
def predict_docs(
    model: Tier1BoxTaggerLinker,
    docs: dict[str, list[dict[str, Any]]],
    *,
    device: torch.device,
    role_temperature: float = 1.0,
    arc_temperature: float = 1.0,
    auto_accept_threshold: float = 0.75,
) -> tuple[list[dict[str, Any]], dict[str, list[dict[str, Any]]]]:
    unit_lex = load_unit_lexicon()
    preds: list[dict[str, Any]] = []
    page_debug: dict[str, list[dict[str, Any]]] = {}

    for doc_id in sorted(docs.keys()):
        pages = docs[doc_id]
        rep_idx = build_doc_repeat_index(pages)
        t0 = time.perf_counter()
        all_obs: list[dict[str, Any]] = []
        prev_sec: str | None = None
        dbg_list: list[dict[str, Any]] = []

        for p in pages:
            feat = extract_page_features(
                p,
                repeat_index=rep_idx,
                page_count=len(pages),
                unit_lexicon=unit_lex,
                include_labels=False,
            )
            n = feat["coords"].shape[0]
            if n == 0:
                dbg_list.append({"page": p["page_number"], "boxes": 0, "obs": 0, "page_conf": 1.0})
                continue
            ngram_ids = torch.from_numpy(feat["ngram_ids"]).unsqueeze(0).to(device)
            box_feats = torch.from_numpy(feat["box_feats"]).unsqueeze(0).to(device)
            coords = torch.from_numpy(feat["coords"]).unsqueeze(0).to(device)
            mask = torch.ones((1, n), dtype=torch.bool, device=device)

            ordered_page = {**p, "boxes": [p["boxes"][int(i)] for i in feat["visual_order"]]}
            role_logits, arc_logits, link_logits = model(ngram_ids, box_feats, coords, mask)
            obs, prev_sec, p_conf = decode_page_observations(
                ordered_page,
                role_logits[0].cpu().float().numpy(),
                arc_logits[0].cpu().float().numpy(),
                link_logits[0].cpu().float().numpy(),
                role_temperature=role_temperature,
                arc_temperature=arc_temperature,
                auto_accept_threshold=auto_accept_threshold,
                prev_section=prev_sec,
                repeat_fracs=feat["box_feats"][:, 28],
                page_count=len(pages),
            )
            all_obs.extend(obs)
            dbg_list.append(
                {
                    "page": int(p["page_number"]),
                    "boxes": n,
                    "obs": len(obs),
                    "page_conf": round(p_conf, 4),
                    "page_type": p.get("page_type"),
                }
            )

        elapsed_ms = (time.perf_counter() - t0) * 1000.0
        peak_rss_mb = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0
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
                "observations": all_obs,
            }
        )
        page_debug[doc_id] = dbg_list

    return preds, page_debug


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ckpt", type=Path, required=True)
    parser.add_argument("--calibration", type=Path, default=None)
    parser.add_argument("--pages", type=Path, required=True)
    parser.add_argument("--gold", type=Path, required=True)
    parser.add_argument("--split", type=str, default=None)
    parser.add_argument("--max-docs", type=int, default=None)
    parser.add_argument("--name", type=str, default="tier1_eval")
    parser.add_argument("--out-dir", type=Path, default=Path("data/eval_runs"))
    parser.add_argument("--device", type=str, default="cpu")
    args = parser.parse_args()

    device = torch.device(args.device if (args.device == "cpu" or torch.cuda.is_available()) else "cpu")
    model, _ = _load_model(args.ckpt, device)
    cal = {"role_temperature": 1.0, "arc_temperature": 1.0, "auto_accept_threshold": 0.75}
    if args.calibration is not None and args.calibration.exists():
        cal.update(json.loads(args.calibration.read_text(encoding="utf-8")))

    docs = _load_pages_grouped(args.pages, split_filter=args.split)
    if args.max_docs is not None:
        keep = set(sorted(docs.keys())[: args.max_docs])
        docs = {k: v for k, v in docs.items() if k in keep}
    gold = _load_gold(args.gold, doc_ids=set(docs.keys()))

    preds, page_debug = predict_docs(
        model,
        docs,
        device=device,
        role_temperature=float(cal["role_temperature"]),
        arc_temperature=float(cal["arc_temperature"]),
        auto_accept_threshold=float(cal["auto_accept_threshold"]),
    )
    metrics = compute_metrics(
        gold,
        preds,
        auto_accept_confidence=float(cal["auto_accept_threshold"]),
    )

    from datetime import datetime, timezone

    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_dir = args.out_dir / f"{stamp}_{args.name}"
    run_dir.mkdir(parents=True, exist_ok=True)
    with (run_dir / "predictions.jsonl").open("w", encoding="utf-8") as fh:
        for p in preds:
            fh.write(json.dumps(p) + "\n")
    (run_dir / "metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    (run_dir / "page_debug.json").write_text(json.dumps(page_debug, indent=2), encoding="utf-8")

    print(f"Saved eval to {run_dir}")
    print(json.dumps(metrics["overall"], indent=2))


if __name__ == "__main__":
    main()
