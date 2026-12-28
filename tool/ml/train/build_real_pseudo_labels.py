"""Build strictly-disjoint English real pseudo-labeled pages from Tier 1 checkpoint.

Uses only public scrubbed English pages and English HF PDF pages. Hard-aborts if
any doc_id or pdf_sha256 overlaps the held-out real test set.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

import numpy as np
import torch

from decoding.box_decoder import decode_page_observations, parse_reference_range
from features.box_features import (
    LINK_TYPES,
    ROLES,
    build_doc_repeat_index,
    extract_page_features,
    load_unit_lexicon,
)
from models.tier1_tagger import Tier1BoxTaggerLinker


def _load_held_out_ids(path: Path) -> tuple[set[str], set[str]]:
    doc_ids: set[str] = set()
    shas: set[str] = set()
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            if not line.strip():
                continue
            r = json.loads(line)
            if r.get("doc_id"):
                doc_ids.add(str(r["doc_id"]))
            if r.get("pdf_sha256"):
                shas.add(str(r["pdf_sha256"]))
    return doc_ids, shas


def _assign_split(doc_id: str, val_frac: float = 0.15) -> str:
    h = int(hashlib.sha256(doc_id.encode("utf-8")).hexdigest()[:8], 16)
    return "val" if (h / 0x100000000) < val_frac else "train"


def _softmax_np(logits: np.ndarray) -> np.ndarray:
    x = logits.astype(np.float64)
    x = x - x.max(axis=-1, keepdims=True)
    e = np.exp(x)
    return (e / np.maximum(e.sum(axis=-1, keepdims=True), 1e-12)).astype(np.float32)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--sources",
        type=Path,
        nargs="+",
        default=[Path("data/real/scrubbed_pages.jsonl"), Path("data/real/hf_pdf_en_pages.jsonl")],
    )
    parser.add_argument("--held-out", type=Path, default=Path("data/real/user_reports_pages.jsonl"))
    parser.add_argument("--ckpt", type=Path, default=Path("checkpoints/tier1_v5/best.pt"))
    parser.add_argument("--out", type=Path, default=Path("data/real/pseudo_en_pages.jsonl"))
    parser.add_argument("--stats-out", type=Path, default=Path("data/real/pseudo_en_stats.json"))
    parser.add_argument("--min-page-prob", type=float, default=0.85)
    parser.add_argument("--min-obs-conf", type=float, default=0.85)
    parser.add_argument("--min-box-role-prob", type=float, default=0.80)
    parser.add_argument("--min-box-arc-prob", type=float, default=0.75)
    args = parser.parse_args()

    held_docs, held_shas = _load_held_out_ids(args.held_out)
    docs: dict[str, list[dict[str, Any]]] = defaultdict(list)
    skipped_lang = 0
    for src in args.sources:
        with src.open("r", encoding="utf-8") as fh:
            for line in fh:
                if not line.strip():
                    continue
                p = json.loads(line)
                lang = str(p.get("language") or p.get("lang") or "").lower()
                if lang != "en":
                    skipped_lang += 1
                    continue
                doc_id = str(p.get("doc_id") or "")
                sha = str(p.get("pdf_sha256") or "")
                if doc_id in held_docs:
                    raise RuntimeError(f"Overlap detected with held-out doc_id={doc_id} in {src}")
                if sha and sha in held_shas:
                    raise RuntimeError(f"Overlap detected with held-out pdf_sha256={sha} in {src}")
                docs[doc_id].append(p)

    device = torch.device("cuda:0" if torch.cuda.is_available() else "cpu")
    ckpt = torch.load(args.ckpt, map_location=device, weights_only=False)
    model = Tier1BoxTaggerLinker(**ckpt["config"]).to(device)
    model.load_state_dict(ckpt["model_state"])
    model.eval()

    unit_lex = load_unit_lexicon()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    kept_pages = 0
    dropped_prob = 0
    dropped_obs = 0
    kept_by_split: Counter[str] = Counter()
    kept_by_fam: Counter[str] = Counter()
    labeled_boxes = 0
    ignored_boxes = 0
    total_obs = 0

    with args.out.open("w", encoding="utf-8") as out_fh, torch.no_grad():
        for doc_id in sorted(docs.keys()):
            pages = sorted(docs[doc_id], key=lambda x: int(x["page_number"]))
            rep_idx = build_doc_repeat_index(pages)
            pcount = len(pages)
            split = _assign_split(doc_id)
            prev_sec: str | None = None

            for p in pages:
                raw_boxes = p.get("boxes") or []
                if not raw_boxes:
                    continue
                feat = extract_page_features(
                    p,
                    repeat_index=rep_idx,
                    page_count=pcount,
                    unit_lexicon=unit_lex,
                    include_labels=False,
                )
                n = feat["coords"].shape[0]
                if n == 0 or n > 1024:
                    continue
                order = feat["visual_order"]
                ordered_boxes = [raw_boxes[int(i)] for i in order]
                ordered_page = {**p, "boxes": ordered_boxes}

                ng = torch.from_numpy(feat["ngram_ids"]).unsqueeze(0).to(device)
                bf = torch.from_numpy(feat["box_feats"]).unsqueeze(0).to(device)
                co = torch.from_numpy(feat["coords"]).unsqueeze(0).to(device)
                mk = torch.ones((1, n), dtype=torch.bool, device=device)
                r_log, a_log, l_log = model(ng, bf, co, mk)

                r_np = r_log[0].cpu().float().numpy()
                a_np = a_log[0].cpu().float().numpy()
                l_np = l_log[0].cpu().float().numpy()

                obs, prev_sec, _ = decode_page_observations(
                    ordered_page,
                    r_np,
                    a_np,
                    l_np,
                    auto_accept_threshold=args.min_obs_conf,
                    prev_section=prev_sec,
                    repeat_fracs=feat["box_feats"][:, 28],
                    page_count=pcount,
                    unit_lexicon=unit_lex,
                )

                role_probs = _softmax_np(r_np[:n])
                arc_probs = _softmax_np(a_np[:n, : n + 1])
                link_probs = _softmax_np(l_np[:n])

                max_role_p = role_probs.max(axis=-1)
                mean_page_prob = float(np.mean(max_role_p))
                if mean_page_prob < args.min_page_prob:
                    dropped_prob += 1
                    continue

                obs_ok = True
                for o in obs:
                    _, _, ref_ok = parse_reference_range(o.get("raw_ref"))
                    if float(o.get("confidence", 0.0)) < args.min_obs_conf or not ref_ok:
                        obs_ok = False
                        break
                if not obs_ok:
                    dropped_obs += 1
                    continue

                pred_roles = role_probs.argmax(axis=-1)
                pred_heads = arc_probs.argmax(axis=-1)
                pred_links = link_probs.argmax(axis=-1)
                max_arc_p = arc_probs.max(axis=-1)

                # Write pseudo-labels back onto original box indices.
                new_boxes: list[dict[str, Any]] = []
                orig_labels: dict[int, tuple[str | None, int | None, str | None]] = {}
                for pos in range(n):
                    orig_idx = int(order[pos])
                    if float(max_role_p[pos]) >= args.min_box_role_prob:
                        role_name = ROLES[int(pred_roles[pos])]
                        if float(max_arc_p[pos]) >= args.min_box_arc_prob:
                            h_pos = int(pred_heads[pos])
                            if h_pos > 0:
                                h_id = int(ordered_boxes[h_pos - 1]["id"])
                                lt_name = LINK_TYPES[int(pred_links[pos])]
                            else:
                                h_id = None
                                lt_name = None
                        else:
                            h_id = None
                            lt_name = None
                        orig_labels[orig_idx] = (role_name, h_id, lt_name)
                        labeled_boxes += 1
                    else:
                        orig_labels[orig_idx] = (None, None, None)
                        ignored_boxes += 1

                for orig_idx, b in enumerate(raw_boxes):
                    r_name, h_id, lt_name = orig_labels.get(orig_idx, (None, None, None))
                    nb = dict(b)
                    nb["role"] = r_name
                    nb["head_box_id"] = h_id
                    nb["link_type"] = lt_name
                    new_boxes.append(nb)

                rec = dict(p)
                rec["split"] = split
                rec["boxes"] = new_boxes
                rec["pseudo_mean_role_prob"] = round(mean_page_prob, 4)
                rec["pseudo_obs_count"] = len(obs)
                out_fh.write(json.dumps(rec) + "\n")
                kept_pages += 1
                total_obs += len(obs)
                kept_by_split[split] += 1
                kept_by_fam[str(p.get("lab_family") or "unknown")] += 1

    stats = {
        "sources": [str(s) for s in args.sources],
        "held_out_docs_checked": len(held_docs),
        "held_out_shas_checked": len(held_shas),
        "skipped_non_en_pages": skipped_lang,
        "input_en_docs": len(docs),
        "kept_pages": kept_pages,
        "dropped_low_page_prob": dropped_prob,
        "dropped_low_obs_or_bad_ref": dropped_obs,
        "kept_by_split": dict(kept_by_split),
        "kept_by_lab_family": dict(kept_by_fam.most_common()),
        "labeled_boxes": labeled_boxes,
        "ignored_boxes": ignored_boxes,
        "total_decoded_obs": total_obs,
    }
    args.stats_out.parent.mkdir(parents=True, exist_ok=True)
    args.stats_out.write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
