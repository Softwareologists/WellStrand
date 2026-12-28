"""Remote GPU pre-labeling client over SSH.

Refuses to transmit any record that is not explicitly marked ``phi_scrubbed: true``.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
from collections import defaultdict
from pathlib import Path
from typing import Any, Callable

import jsonschema

SCHEMA_PATH = Path(__file__).resolve().parents[1] / "schemas" / "report_gold.schema.json"

PRELABEL_SYSTEM_PROMPT = (
    "You are a clinical laboratory report labeler. Extract every patient test result row "
    "from the numbered PDFium text boxes. Copy exact values and reference strings from the "
    "boxes. Never invent digits. Ignore headers, footers, patient metadata, interpretive prose, "
    "and standalone guideline tables. Respond strictly with JSON matching report_gold schema "
    "keys: report_title, vendor_name, report_date, negative_pages, observations[row_id, "
    "source_page, name, value, text_value, unit, raw_ref, ref_low, ref_high, ref_style, "
    "flag, section, specimen, loinc_code, is_abnormal, box_ids]."
)


class UnscrubbedPhiError(ValueError):
    """Raised when attempting to send unscrubbed page data to a remote host."""


def format_page_prompt(pages: list[dict[str, Any]]) -> str:
    parts: list[str] = []
    for page in sorted(pages, key=lambda p: p["page_number"]):
        if not page.get("phi_scrubbed", False):
            raise UnscrubbedPhiError(
                f"Refusing to send unscrubbed page {page.get('doc_id')}#p{page.get('page_number')} "
                "to remote pre-labeler. Run phi_scrubber first."
            )
        lines = [f"=== Page {page['page_number']} ({page['width']}x{page['height']}) ==="]
        for b in page.get("boxes", []):
            lines.append(
                f"[{b['id']}] ({b['left']:.1f},{b['top']:.1f},{b['right']:.1f},{b['bottom']:.1f}) {b['text']}"
            )
        parts.append("\n".join(lines))
    return "\n\n".join(parts)


def call_remote_llm(
    prompt: str,
    *,
    ssh_host: str = "",
    endpoint_url: str = "http://127.0.0.1:8080/v1/chat/completions",
    model: str = "qwen3.5-9b-q4",
    timeout_s: int = 120,
) -> dict[str, Any]:
    """Call an OpenAI-compatible server running on a remote GPU host via SSH."""
    host = ssh_host or os.environ.get("WELLSTRAND_REMOTE_HOST", "")
    if not host:
        raise ValueError("Set --ssh-host or WELLSTRAND_REMOTE_HOST before calling the remote pre-labeler.")
    request_body = json.dumps(
        {
            "model": model,
            "temperature": 0.0,
            "response_format": {"type": "json_object"},
            "messages": [
                {"role": "system", "content": PRELABEL_SYSTEM_PROMPT},
                {"role": "user", "content": prompt},
            ],
        }
    )
    remote_cmd = [
        "ssh",
        host,
        "curl",
        "-fsS",
        "-X",
        "POST",
        endpoint_url,
        "-H",
        "Content-Type: application/json",
        "-d",
        "@-",
    ]
    proc = subprocess.run(
        remote_cmd,
        input=request_body,
        capture_output=True,
        text=True,
        timeout=timeout_s,
        check=True,
    )
    outer = json.loads(proc.stdout)
    content = outer["choices"][0]["message"]["content"]
    return json.loads(content)


def prelabel_documents(
    pages_path: Path,
    out_path: Path,
    *,
    ssh_host: str = "",
    endpoint_url: str = "http://127.0.0.1:8080/v1/chat/completions",
    model: str = "qwen3.5-9b-q4",
    llm_caller: Callable[..., dict[str, Any]] = call_remote_llm,
) -> list[dict[str, Any]]:
    schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    by_doc: dict[str, list[dict[str, Any]]] = defaultdict(list)

    for line in pages_path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        page = json.loads(line)
        if not page.get("phi_scrubbed", False):
            raise UnscrubbedPhiError(
                f"Page {page.get('doc_id')}#p{page.get('page_number')} is not phi_scrubbed."
            )
        by_doc[page["doc_id"]].append(page)

    records: list[dict[str, Any]] = []
    for doc_id, pages in sorted(by_doc.items()):
        first = pages[0]
        prompt = format_page_prompt(pages)
        draft = llm_caller(
            prompt,
            ssh_host=ssh_host,
            endpoint_url=endpoint_url,
            model=model,
        )
        record = {
            "doc_id": doc_id,
            "pdf_sha256": first.get("pdf_sha256"),
            "source": first.get("source", "real_volunteer"),
            "lab_family": first["lab_family"],
            "country": first["country"],
            "language": first.get("language", "en"),
            "split": first.get("split", "unassigned"),
            "label_status": "prelabeled",
            "phi_scrubbed": True,
            "report_title": draft.get("report_title"),
            "vendor_name": draft.get("vendor_name"),
            "report_date": draft.get("report_date"),
            "pages_ref": str(pages_path),
            "negative_pages": draft.get("negative_pages", []),
            "observations": draft.get("observations", []),
        }
        jsonschema.validate(instance=record, schema=schema)
        records.append(record)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
    return records


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pages", type=Path, default=Path("data/real/scrubbed_pages.jsonl"))
    parser.add_argument("--out", type=Path, default=Path("data/real/prelabels.jsonl"))
    parser.add_argument("--ssh-host", default=os.environ.get("WELLSTRAND_REMOTE_HOST", ""))
    parser.add_argument("--endpoint", default="http://127.0.0.1:8080/v1/chat/completions")
    parser.add_argument("--model", default="qwen3.5-9b-q4")
    args = parser.parse_args()

    records = prelabel_documents(
        args.pages,
        args.out,
        ssh_host=args.ssh_host,
        endpoint_url=args.endpoint,
        model=args.model,
    )
    print(f"Pre-labeled {len(records)} document(s) -> {args.out}")


if __name__ == "__main__":
    main()
