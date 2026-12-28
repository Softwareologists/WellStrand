"""Deterministic held-out splitter across lab_family and country with leakage guards."""

from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any


def _stable_rank(value: str, seed: int) -> str:
    return hashlib.sha256(f"{seed}:{value}".encode("utf-8")).hexdigest()


def build_splits(
    docs: list[dict[str, Any]],
    *,
    heldout_lab_fraction: float = 0.30,
    min_heldout_countries: int = 1,
    val_fraction: float = 0.15,
    test_seen_fraction: float = 0.15,
    seed: int = 42,
) -> dict[str, Any]:
    """Assign each document to train, val, test_seen_lab, test_heldout_lab, or test_heldout_country."""
    if not docs:
        return {
            "seed": seed,
            "heldout_countries": [],
            "heldout_lab_families": [],
            "assignments": {},
            "counts": {},
        }

    # Deduplicate by doc_id while preserving pdf_sha256 and metadata.
    by_doc: dict[str, dict[str, Any]] = {}
    for d in docs:
        by_doc[d["doc_id"]] = d
    unique_docs = list(by_doc.values())

    countries = sorted({d["country"] for d in unique_docs})
    heldout_countries: set[str] = set()
    if len(countries) >= 2 and min_heldout_countries > 0:
        ranked_countries = sorted(countries, key=lambda c: _stable_rank(f"country:{c}", seed))
        heldout_countries = set(ranked_countries[: min(min_heldout_countries, len(countries) - 1)])

    remaining_labs = sorted(
        {d["lab_family"] for d in unique_docs if d["country"] not in heldout_countries}
    )
    heldout_labs: set[str] = set()
    if len(remaining_labs) >= 2:
        target_count = max(1, round(len(remaining_labs) * heldout_lab_fraction))
        target_count = min(target_count, len(remaining_labs) - 1)
        ranked_labs = sorted(remaining_labs, key=lambda lf: _stable_rank(f"lab:{lf}", seed))
        heldout_labs = set(ranked_labs[:target_count])

    assignments: dict[str, str] = {}
    seen_docs: list[dict[str, Any]] = []
    for d in unique_docs:
        if d["country"] in heldout_countries:
            assignments[d["doc_id"]] = "test_heldout_country"
        elif d["lab_family"] in heldout_labs:
            assignments[d["doc_id"]] = "test_heldout_lab"
        else:
            seen_docs.append(d)

    seen_sorted = sorted(seen_docs, key=lambda d: _stable_rank(f"doc:{d['doc_id']}", seed))
    n_seen = len(seen_sorted)
    n_val = round(n_seen * val_fraction) if n_seen >= 4 else 0
    n_test_seen = round(n_seen * test_seen_fraction) if n_seen >= 5 else 0

    for idx, d in enumerate(seen_sorted):
        if idx < n_val:
            assignments[d["doc_id"]] = "val"
        elif idx < n_val + n_test_seen:
            assignments[d["doc_id"]] = "test_seen_lab"
        else:
            assignments[d["doc_id"]] = "train"

    verify_no_leakage(unique_docs, assignments, heldout_countries, heldout_labs)

    counts = Counter(assignments.values())
    by_country_split: dict[str, dict[str, int]] = defaultdict(lambda: defaultdict(int))
    for d in unique_docs:
        by_country_split[d["country"]][assignments[d["doc_id"]]] += 1

    return {
        "seed": seed,
        "heldout_countries": sorted(heldout_countries),
        "heldout_lab_families": sorted(heldout_labs),
        "assignments": assignments,
        "counts": dict(counts),
        "by_country": {k: dict(v) for k, v in sorted(by_country_split.items())},
    }


def verify_no_leakage(
    docs: list[dict[str, Any]],
    assignments: dict[str, str],
    heldout_countries: set[str],
    heldout_labs: set[str],
) -> None:
    """Assert zero sha256, heldout country, or heldout lab_family leakage into train/val."""
    train_val_shas: set[str] = set()
    test_shas: set[str] = set()

    for d in docs:
        split = assignments[d["doc_id"]]
        sha = d.get("pdf_sha256")
        if split in {"train", "val"}:
            if d["country"] in heldout_countries:
                raise ValueError(f"Leakage: held-out country {d['country']} in {split}")
            if d["lab_family"] in heldout_labs:
                raise ValueError(f"Leakage: held-out lab_family {d['lab_family']} in {split}")
            if sha:
                train_val_shas.add(sha)
        else:
            if sha:
                test_shas.add(sha)

    overlap = train_val_shas & test_shas
    if overlap:
        raise ValueError(f"Leakage: pdf_sha256 overlap between train/val and test: {overlap}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pages", type=Path, default=Path("data/real/scrubbed_pages.jsonl"))
    parser.add_argument("--out", type=Path, default=Path("data/real/splits.json"))
    parser.add_argument("--heldout-lab-fraction", type=float, default=0.30)
    parser.add_argument("--min-heldout-countries", type=int, default=1)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    docs: list[dict[str, Any]] = []
    seen: set[str] = set()
    for line in args.pages.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        rec = json.loads(line)
        if rec["doc_id"] in seen:
            continue
        seen.add(rec["doc_id"])
        docs.append(rec)

    manifest = build_splits(
        docs,
        heldout_lab_fraction=args.heldout_lab_fraction,
        min_heldout_countries=args.min_heldout_countries,
        seed=args.seed,
    )
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(json.dumps({k: v for k, v in manifest.items() if k != "assignments"}, indent=2))


if __name__ == "__main__":
    main()
