"""Ingest local real digital PDF reports -> PDFium boxes -> PHI scrubber -> JSONL."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path
from typing import Any

from real_data.fetch_public_samples import _build_page_record, _load_existing_shas
from real_data.pdfium_runner import extract_pdf_boxes_batch
from real_data.phi_scrubber import PhiScrubber


def _slug(raw: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", raw.lower()).strip("_") or "doc"


def ingest_pdfs(
    target: Path,
    *,
    lab_family: str,
    country: str,
    language: str = "en",
    source_type: str = "real_volunteer",
    pages_out: Path = Path("data/real/scrubbed_pages.jsonl"),
) -> dict[str, Any]:
    if not target.exists():
        raise FileNotFoundError(f"Input path does not exist: {target}")
    pdf_paths = sorted(target.rglob("*.pdf")) if target.is_dir() else [target]
    if not pdf_paths:
        return {"ingested_pdfs": 0, "ingested_pages": 0, "skipped": []}

    pages_out.parent.mkdir(parents=True, exist_ok=True)
    existing_shas = _load_existing_shas(pages_out)

    to_extract: list[tuple[Path, str]] = []
    skipped: list[dict[str, str]] = []
    for path in pdf_paths:
        data = path.read_bytes()
        if not data.startswith(b"%PDF-"):
            skipped.append({"path": str(path), "reason": "not_pdf"})
            continue
        sha = hashlib.sha256(data).hexdigest()
        if sha in existing_shas:
            skipped.append({"path": str(path), "reason": "duplicate_sha256"})
            continue
        existing_shas.add(sha)
        to_extract.append((path, sha))

    extracted = extract_pdf_boxes_batch([p for p, _ in to_extract])
    scrubber = PhiScrubber()
    records: list[dict[str, Any]] = []
    ingested_pdfs = 0

    for path, sha in to_extract:
        payload = extracted.get(path, {"error": "missing_extraction"})
        if "error" in payload:
            skipped.append({"path": str(path), "reason": f"extract_error: {payload['error']}"})
            continue
        pages = payload.get("pages", [])
        if not pages or all(p.get("is_likely_scanned") for p in pages):
            skipped.append({"path": str(path), "reason": "scanned_only"})
            continue

        doc_id = f"real_{_slug(country)}_{_slug(path.stem)}_{sha[:8]}"
        page_count = len(pages)
        meta = {
            "country": country.upper(),
            "lab_family": lab_family,
            "language": language,
        }
        for page in pages:
            scrubbed_page, scrub_report = scrubber.scrub_page(page)
            rec = _build_page_record(
                doc_id=doc_id,
                pdf_sha256=sha,
                source_meta=meta,
                page=page,
                page_count=page_count,
                scrubbed_page=scrubbed_page,
                scrub_report=scrub_report,
            )
            rec["source"] = source_type
            records.append(rec)
        ingested_pdfs += 1

    if records:
        with pages_out.open("a", encoding="utf-8") as fh:
            for rec in records:
                fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

    return {
        "ingested_pdfs": ingested_pdfs,
        "ingested_pages": len(records),
        "phi_scrub_totals": scrubber.total_counts,
        "skipped": skipped,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path, help="PDF file or directory of PDFs")
    parser.add_argument("--lab-family", required=True)
    parser.add_argument("--country", required=True)
    parser.add_argument("--language", default="en")
    parser.add_argument(
        "--source-type",
        default="real_volunteer",
        choices=["real_volunteer", "public_sample_test_only"],
    )
    parser.add_argument("--pages-out", type=Path, default=Path("data/real/scrubbed_pages.jsonl"))
    args = parser.parse_args()

    result = ingest_pdfs(
        args.target,
        lab_family=args.lab_family,
        country=args.country,
        language=args.language,
        source_type=args.source_type,
        pages_out=args.pages_out,
    )
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
