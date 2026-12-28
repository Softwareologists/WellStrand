"""CLI to build balanced LOINC contrastive and binary training pairs."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from loinc_pairs.builder import build_loinc_pairs


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=Path("data/loinc"))
    parser.add_argument("--max-entries", type=int, default=None, help="Cap LOINC codes (default: all bundled codes)")
    parser.add_argument("--max-hard-negatives", type=int, default=4)
    parser.add_argument("--val-fraction", type=float, default=0.15)
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    stats = build_loinc_pairs(
        out_dir=args.out_dir,
        max_entries=args.max_entries,
        max_hard_negatives=args.max_hard_negatives,
        val_fraction=args.val_fraction,
        seed=args.seed,
    )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
