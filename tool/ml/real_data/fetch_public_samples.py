"""Fetch public sample digital lab report PDFs locally (never committed to git)."""

from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path
from typing import Any

import httpx

from real_data.pdfium_runner import extract_pdf_boxes_batch
from real_data.phi_scrubber import PhiScrubber

DEFAULT_SOURCES = Path(__file__).resolve().parent / "public_sample_sources.json"
DEFAULT_RAW_DIR = Path("data/real/raw_pdfs")
DEFAULT_PAGES_OUT = Path("data/real/scrubbed_pages.jsonl")
DEFAULT_SUMMARY_OUT = Path("data/real/fetch_summary.json")


def _load_existing_shas(pages_out: Path) -> set[str]:
    if not pages_out.exists():
        return set()
    shas: set[str] = set()
    for line in pages_out.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        rec = json.loads(line)
        if rec.get("pdf_sha256"):
            shas.add(rec["pdf_sha256"])
    return shas


def _build_page_record(
    *,
    doc_id: str,
    pdf_sha256: str,
    source_meta: dict[str, Any],
    page: dict[str, Any],
    page_count: int,
    scrubbed_page: dict[str, Any],
    scrub_report: dict[str, int],
) -> dict[str, Any]:
    raw_boxes = scrubbed_page.get("blocks") or scrubbed_page.get("boxes") or []
    boxes = [
        {
            "id": int(b["id"]),
            "text": str(b["text"]),
            "left": float(b["left"]),
            "top": float(b["top"]),
            "right": float(b["right"]),
            "bottom": float(b["bottom"]),
            "role": None,
            "row_id": None,
            "head_box_id": None,
            "link_type": None,
        }
        for b in raw_boxes
    ]
    return {
        "doc_id": doc_id,
        "pdf_sha256": pdf_sha256,
        "source": "public_sample_test_only",
        "split": "unassigned",
        "country": source_meta["country"],
        "lab_family": source_meta["lab_family"],
        "language": source_meta.get("language", "en"),
        "page_number": int(page["page_number"]),
        "page_count": page_count,
        "width": float(page["width"]),
        "height": float(page["height"]),
        "is_likely_scanned": bool(page["is_likely_scanned"]),
        "phi_scrubbed": True,
        "scrub_report": scrub_report,
        "page_type": "unknown",
        "layout_tags": [],
        "full_text": str(scrubbed_page.get("full_text", "")),
        "boxes": boxes,
    }


def fetch_public_samples(
    sources_path: Path = DEFAULT_SOURCES,
    raw_dir: Path = DEFAULT_RAW_DIR,
    pages_out: Path = DEFAULT_PAGES_OUT,
    summary_out: Path = DEFAULT_SUMMARY_OUT,
    timeout_s: float = 25.0,
) -> dict[str, Any]:
    """Download public sample PDFs, extract PDFium boxes, scrub PHI, and append JSONL."""
    config = json.loads(sources_path.read_text(encoding="utf-8"))
    sources: list[dict[str, Any]] = config["sources"]
    raw_dir.mkdir(parents=True, exist_ok=True)
    pages_out.parent.mkdir(parents=True, exist_ok=True)

    existing_shas = _load_existing_shas(pages_out)
    downloaded: list[tuple[dict[str, Any], Path, str]] = []
    skipped: list[dict[str, Any]] = []

    headers = {
        "User-Agent": "WellStrand-EvalCorpusFetcher/0.1 (local-test-only)",
        "Accept": "application/pdf,*/*;q=0.8",
    }

    with httpx.Client(follow_redirects=True, timeout=timeout_s, headers=headers) as client:
        for src in sources:
            sid = src["id"]
            url = src["url"]
            dest = raw_dir / src["country"] / src["lab_family"] / f"{sid}.pdf"
            dest.parent.mkdir(parents=True, exist_ok=True)

            if dest.exists() and dest.read_bytes().startswith(b"%PDF-"):
                data = dest.read_bytes()
            else:
                try:
                    resp = client.get(url)
                except Exception as exc:
                    skipped.append({"id": sid, "url": url, "reason": f"request_error: {exc}"})
                    continue

                if resp.status_code != 200:
                    skipped.append({"id": sid, "url": url, "reason": f"http_{resp.status_code}"})
                    continue

                data = resp.content
                if not data.startswith(b"%PDF-"):
                    skipped.append(
                        {
                            "id": sid,
                            "url": url,
                            "reason": f"not_pdf (content-type={resp.headers.get('content-type', '')})",
                        }
                    )
                    continue
                dest.write_bytes(data)

            sha = hashlib.sha256(data).hexdigest()
            if sha in existing_shas:
                skipped.append({"id": sid, "url": url, "reason": "duplicate_sha256", "sha256": sha})
                continue
            existing_shas.add(sha)
            downloaded.append((src, dest, sha))

    extracted = extract_pdf_boxes_batch([dest for _, dest, _ in downloaded])

    scrubber = PhiScrubber()
    records_to_append: list[dict[str, Any]] = []
    fetched_ok: list[dict[str, Any]] = []
    by_country: Counter[str] = Counter()
    by_lab: Counter[str] = Counter()
    total_pages = 0

    for src, dest, sha in downloaded:
        payload = extracted.get(dest, {"error": "missing_extraction"})
        if "error" in payload:
            skipped.append({"id": src["id"], "url": src["url"], "reason": f"extract_error: {payload['error']}"})
            continue
        pages = payload.get("pages", [])
        if not pages or all(p.get("is_likely_scanned") for p in pages):
            skipped.append({"id": src["id"], "url": src["url"], "reason": "scanned_only"})
            continue

        page_count = len(pages)
        for page in pages:
            scrubbed_page, scrub_report = scrubber.scrub_page(page)
            records_to_append.append(
                _build_page_record(
                    doc_id=f"pub_{src['id']}",
                    pdf_sha256=sha,
                    source_meta=src,
                    page=page,
                    page_count=page_count,
                    scrubbed_page=scrubbed_page,
                    scrub_report=scrub_report,
                )
            )
            total_pages += 1

        by_country[src["country"]] += 1
        by_lab[src["lab_family"]] += 1
        fetched_ok.append(
            {
                "id": src["id"],
                "country": src["country"],
                "lab_family": src["lab_family"],
                "pages": page_count,
                "sha256": sha,
                "path": str(dest),
            }
        )

    if records_to_append:
        with pages_out.open("a", encoding="utf-8") as fh:
            for rec in records_to_append:
                fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

    summary = {
        "total_sources": len(sources),
        "fetched_pdfs": len(fetched_ok),
        "total_pages_added": total_pages,
        "skipped_count": len(skipped),
        "by_country": dict(by_country),
        "by_lab_family": dict(by_lab),
        "phi_scrub_totals": scrubber.total_counts,
        "fetched": fetched_ok,
        "skipped": skipped,
    }
    summary_out.parent.mkdir(parents=True, exist_ok=True)
    summary_out.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, default=DEFAULT_SOURCES)
    parser.add_argument("--raw-dir", type=Path, default=DEFAULT_RAW_DIR)
    parser.add_argument("--pages-out", type=Path, default=DEFAULT_PAGES_OUT)
    parser.add_argument("--summary-out", type=Path, default=DEFAULT_SUMMARY_OUT)
    parser.add_argument("--timeout", type=float, default=25.0)
    args = parser.parse_args()

    summary = fetch_public_samples(
        sources_path=args.sources,
        raw_dir=args.raw_dir,
        pages_out=args.pages_out,
        summary_out=args.summary_out,
        timeout_s=args.timeout,
    )
    print(
        f"Fetched {summary['fetched_pdfs']} digital PDFs "
        f"({summary['total_pages_added']} pages), skipped {summary['skipped_count']}."
    )
    print(f"Countries: {summary['by_country']}")
    print(f"Lab families: {summary['by_lab_family']}")


if __name__ == "__main__":
    main()
