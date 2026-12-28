"""Download all configured HuggingFace lab report datasets into gitignored data/external/hf/.

Extracts any .zip archives, runs app-parity Dart PDFium box extraction + PHI
scrubbing on every discovered digital PDF, and writes data/real/hf_pdf_pages.jsonl
plus data/external/hf/summary.json.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import zipfile
from pathlib import Path
from typing import Any

import httpx

from real_data.fetch_public_samples import _build_page_record, _load_existing_shas
from real_data.pdfium_runner import extract_pdf_boxes_batch
from real_data.phi_scrubber import PhiScrubber

DEFAULT_REPOS: tuple[str, ...] = (
    "kantesti/insight-2-lab-reports",
    "kantesti/LabReportBench",
    "AdrianPerez3/medextract-synthetic-lab-reports-starter",
    "apararti/ru-lab-reports-benchmark",
    "sree1577/synthetic-lab-report-ocr-sample",
)
DEFAULT_OUT_DIR = Path("data/external/hf")
DEFAULT_PAGES_OUT = Path("data/real/hf_pdf_pages.jsonl")

REPO_META_HINTS: dict[str, tuple[str, str]] = {
    "kantesti/insight-2-lab-reports": ("XX", "en"),
    "kantesti/LabReportBench": ("XX", "en"),
    "AdrianPerez3/medextract-synthetic-lab-reports-starter": ("US", "en"),
    "apararti/ru-lab-reports-benchmark": ("RU", "ru"),
    "sree1577/synthetic-lab-report-ocr-sample": ("IN", "en"),
}


def repo_slug(repo_id: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", repo_id.lower()).strip("_")


def build_hf_resolve_url(repo_id: str, filename: str) -> str:
    return f"https://huggingface.co/datasets/{repo_id}/resolve/main/{filename}"


def _count_jsonl_lines(path: Path) -> int:
    try:
        with path.open("r", encoding="utf-8", errors="replace") as fh:
            return sum(1 for ln in fh if ln.strip())
    except OSError:
        return 0


def fetch_hf_datasets(
    repos: tuple[str, ...] = DEFAULT_REPOS,
    out_dir: Path = DEFAULT_OUT_DIR,
    pages_out: Path = DEFAULT_PAGES_OUT,
    timeout_s: float = 60.0,
) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    pages_out.parent.mkdir(parents=True, exist_ok=True)

    existing_shas = _load_existing_shas(pages_out)
    repo_summaries: list[dict[str, Any]] = []
    all_pdf_items: list[tuple[str, Path, str]] = []

    headers = {"User-Agent": "WellStrand-DatasetFetcher/0.1"}
    with httpx.Client(follow_redirects=True, timeout=timeout_s, headers=headers) as client:
        for repo_id in repos:
            slug = repo_slug(repo_id)
            repo_dir = out_dir / slug
            repo_dir.mkdir(parents=True, exist_ok=True)

            meta_resp = client.get(f"https://huggingface.co/api/datasets/{repo_id}")
            meta_resp.raise_for_status()
            meta = meta_resp.json()
            card = meta.get("cardData") or {}
            license_tag = card.get("license")
            siblings = [s.get("rfilename", "") for s in (meta.get("siblings") or []) if s.get("rfilename")]

            downloaded_files = 0
            total_bytes = 0
            failed_files: list[dict[str, str]] = []

            for rfilename in siblings:
                dest = repo_dir / rfilename
                dest.parent.mkdir(parents=True, exist_ok=True)
                if not dest.exists():
                    url = build_hf_resolve_url(repo_id, rfilename)
                    try:
                        resp = client.get(url)
                        if resp.status_code != 200:
                            failed_files.append({"file": rfilename, "reason": f"http_{resp.status_code}"})
                            continue
                        dest.write_bytes(resp.content)
                    except Exception as exc:
                        failed_files.append({"file": rfilename, "reason": str(exc)})
                        continue
                downloaded_files += 1
                total_bytes += dest.stat().st_size

            # Extract zip archives safely into repo_dir / "extracted" / <zip_stem>.
            extracted_zips = 0
            for zpath in sorted(repo_dir.rglob("*.zip")):
                target = repo_dir / "extracted" / zpath.stem
                if target.exists() and any(target.iterdir()):
                    continue
                target.mkdir(parents=True, exist_ok=True)
                try:
                    with zipfile.ZipFile(zpath, "r") as zf:
                        for member in zf.infolist():
                            resolved_target = (target / member.filename).resolve()
                            if not str(resolved_target).startswith(str(target.resolve())):
                                continue
                            zf.extract(member, target)
                    extracted_zips += 1
                except zipfile.BadZipFile:
                    failed_files.append({"file": str(zpath.relative_to(repo_dir)), "reason": "bad_zip"})

            license_snippet = None
            for lic_name in ("LICENSE", "LICENSE.md", "LOINC_short_license.txt"):
                lic_path = repo_dir / lic_name
                if lic_path.exists():
                    text = lic_path.read_text(encoding="utf-8", errors="replace").strip()
                    license_snippet = f"{lic_name}: {text[:600]}"
                    break

            pdfs = sorted(repo_dir.rglob("*.pdf"))
            jsonls = sorted(repo_dir.rglob("*.jsonl"))
            htmls = sorted(repo_dir.rglob("*.html"))
            csvs = sorted(repo_dir.rglob("*.csv"))
            jsonl_records = sum(_count_jsonl_lines(j) for j in jsonls)

            for pdf_path in pdfs:
                raw = pdf_path.read_bytes()
                if not raw.startswith(b"%PDF-"):
                    continue
                sha = hashlib.sha256(raw).hexdigest()
                if sha in existing_shas:
                    continue
                existing_shas.add(sha)
                all_pdf_items.append((repo_id, pdf_path, sha))

            repo_summaries.append(
                {
                    "repo_id": repo_id,
                    "slug": slug,
                    "license": license_tag,
                    "license_snippet": license_snippet,
                    "files_listed": len(siblings),
                    "files_downloaded": downloaded_files,
                    "total_bytes": total_bytes,
                    "extracted_zips": extracted_zips,
                    "pdf_count": len(pdfs),
                    "jsonl_files": len(jsonls),
                    "jsonl_records": jsonl_records,
                    "html_files": len(htmls),
                    "csv_files": len(csvs),
                    "failed_files": failed_files,
                }
            )

    extracted_boxes = extract_pdf_boxes_batch([p for _, p, _ in all_pdf_items])
    scrubber = PhiScrubber()
    records_to_append: list[dict[str, Any]] = []
    digital_pdfs_ok = 0
    scanned_pdfs_skipped = 0
    extract_errors = 0

    for repo_id, pdf_path, sha in all_pdf_items:
        payload = extracted_boxes.get(pdf_path, {"error": "missing"})
        if "error" in payload:
            extract_errors += 1
            continue
        pages = payload.get("pages") or []
        if not pages or all(p.get("is_likely_scanned") for p in pages):
            scanned_pdfs_skipped += 1
            continue
        country, lang = REPO_META_HINTS.get(repo_id, ("XX", "en"))
        slug = repo_slug(repo_id)
        doc_id = f"hf_{slug}_{re.sub(r'[^a-z0-9]+', '_', pdf_path.stem.lower()).strip('_')[:32]}_{sha[:8]}"
        meta = {"country": country, "lab_family": f"hf_{slug}", "language": lang}
        for page in pages:
            scrubbed_page, scrub_report = scrubber.scrub_page(page)
            rec = _build_page_record(
                doc_id=doc_id,
                pdf_sha256=sha,
                source_meta=meta,
                page=page,
                page_count=len(pages),
                scrubbed_page=scrubbed_page,
                scrub_report=scrub_report,
            )
            rec["source"] = "public_sample_test_only"
            records_to_append.append(rec)
        digital_pdfs_ok += 1

    if records_to_append:
        with pages_out.open("a", encoding="utf-8") as fh:
            for rec in records_to_append:
                fh.write(json.dumps(rec, ensure_ascii=False) + "\n")

    summary = {
        "repos": repo_summaries,
        "pdf_extraction": {
            "candidate_pdfs": len(all_pdf_items),
            "digital_pdfs_extracted": digital_pdfs_ok,
            "pages_extracted": len(records_to_append),
            "scanned_pdfs_skipped": scanned_pdfs_skipped,
            "extract_errors": extract_errors,
            "phi_scrub_totals": scrubber.total_counts,
            "pages_out": str(pages_out),
        },
    }
    (out_dir / "summary.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    parser.add_argument("--pages-out", type=Path, default=DEFAULT_PAGES_OUT)
    parser.add_argument("--timeout", type=float, default=60.0)
    args = parser.parse_args()

    summary = fetch_hf_datasets(
        out_dir=args.out_dir,
        pages_out=args.pages_out,
        timeout_s=args.timeout,
    )
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
