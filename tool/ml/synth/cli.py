"""CLI for generating balanced, real-template-mirrored synthetic lab reports."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from synth.generator import generate_synthetic_dataset


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", type=int, default=12)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--out-dir", type=Path, default=Path("data/synthetic"))
    parser.add_argument("--profiles", type=Path, default=Path("data/real/layout_profiles.json"))
    parser.add_argument("--keep-pdfs", action="store_true")
    parser.add_argument("--chunk-size", type=int, default=200)
    parser.add_argument("--workers", type=int, default=None)
    parser.add_argument("--allow-multilingual", action="store_true")
    parser.add_argument("--max-extra-loinc", type=int, default=1500)
    parser.add_argument("--resume", action="store_true")
    parser.add_argument("--doc-prefix", type=str, default="syn")
    args = parser.parse_args()

    stats = generate_synthetic_dataset(
        count=args.count,
        seed=args.seed,
        out_dir=args.out_dir,
        profiles_path=args.profiles if args.profiles.exists() else None,
        keep_pdfs=args.keep_pdfs,
        chunk_size=args.chunk_size,
        workers=args.workers,
        english_only=not args.allow_multilingual,
        max_extra_loinc=args.max_extra_loinc,
        resume=args.resume,
        doc_prefix=args.doc_prefix,
    )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
