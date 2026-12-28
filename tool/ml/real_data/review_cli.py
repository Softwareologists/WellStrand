"""CLI helper to review, validate, and promote prelabeled reports to gold.jsonl."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any

import jsonschema

SCHEMA_PATH = Path(__file__).resolve().parents[1] / "schemas" / "report_gold.schema.json"


def _load_jsonl(path: Path) -> list[dict[str, Any]]:
    if not path.exists():
        return []
    return [json.loads(ln) for ln in path.read_text(encoding="utf-8").splitlines() if ln.strip()]


def _write_jsonl(path: Path, records: list[dict[str, Any]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")


def promote_verified(
    prelabels_path: Path,
    gold_path: Path,
    *,
    doc_ids: list[str] | None = None,
    promote_all: bool = False,
) -> int:
    schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    prelabels = _load_jsonl(prelabels_path)
    gold = _load_jsonl(gold_path)
    gold_by_id = {r["doc_id"]: r for r in gold}
    target_ids = set(doc_ids or [])

    promoted = 0
    for rec in prelabels:
        if not promote_all and rec["doc_id"] not in target_ids:
            continue
        verified = dict(rec)
        verified["label_status"] = "verified"
        jsonschema.validate(instance=verified, schema=schema)
        gold_by_id[verified["doc_id"]] = verified
        promoted += 1

    _write_jsonl(gold_path, [gold_by_id[k] for k in sorted(gold_by_id)])
    return promoted


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    list_p = sub.add_parser("list", help="List prelabeled and verified report counts.")
    list_p.add_argument("--prelabels", type=Path, default=Path("data/real/prelabels.jsonl"))
    list_p.add_argument("--gold", type=Path, default=Path("data/real/gold.jsonl"))

    show_p = sub.add_parser("show", help="Print a prelabeled report for manual review.")
    show_p.add_argument("doc_id")
    show_p.add_argument("--prelabels", type=Path, default=Path("data/real/prelabels.jsonl"))

    prom_p = sub.add_parser("promote", help="Validate and promote reviewed doc(s) to gold.jsonl.")
    prom_p.add_argument("--prelabels", type=Path, default=Path("data/real/prelabels.jsonl"))
    prom_p.add_argument("--gold", type=Path, default=Path("data/real/gold.jsonl"))
    prom_p.add_argument("--doc-id", action="append", default=[])
    prom_p.add_argument("--all", action="store_true")

    args = parser.parse_args()
    if args.cmd == "list":
        pre = _load_jsonl(args.prelabels)
        gold = _load_jsonl(args.gold)
        gold_ids = {r["doc_id"] for r in gold}
        pending = [r["doc_id"] for r in pre if r["doc_id"] not in gold_ids]
        print(f"Verified: {len(gold)} | Pending review: {len(pending)}")
        for pid in pending:
            print(f"  - {pid}")
    elif args.cmd == "show":
        for rec in _load_jsonl(args.prelabels):
            if rec["doc_id"] == args.doc_id:
                print(json.dumps(rec, indent=2, ensure_ascii=False))
                return
        raise SystemExit(f"doc_id not found: {args.doc_id}")
    elif args.cmd == "promote":
        count = promote_verified(
            args.prelabels,
            args.gold,
            doc_ids=args.doc_id,
            promote_all=args.all,
        )
        print(f"Promoted {count} verified report(s) -> {args.gold}")


if __name__ == "__main__":
    main()
