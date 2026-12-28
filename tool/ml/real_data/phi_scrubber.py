"""Deterministic, auditable PHI scrubber that preserves PDF box geometry."""

from __future__ import annotations

import argparse
import json
import re
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

# Format-preserving replacements keep character counts roughly similar so PDF
# box layout geometry remains realistic after scrubbing.
_EMAIL_RE = re.compile(r"\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b")
_SSN_RE = re.compile(r"\b\d{3}-\d{2}-\d{4}\b")
_AADHAAR_RE = re.compile(r"\b\d{4}\s\d{4}\s\d{4}\b")
_NHS_RE = re.compile(r"\b\d{3}\s\d{3}\s\d{4}\b")
_PHONE_RE = re.compile(
    r"(?<!\d)(?:\+\d{1,3}[\s\-]?)?(?:\(\d{2,4}\)|\d{2,4})[\s\-]\d{3,4}[\s\-]\d{4}(?!\d)"
)
_POSTAL_ADDRESS_RE = re.compile(
    r"\b\d{1,5}\s+[A-Za-z0-9.\s]{2,28}\s+(?:St|Street|Ave|Avenue|Rd|Road|Dr|Drive|Ln|Lane|Blvd|Boulevard|Ste|Suite|Way|Ct|Court|Pl|Place)\b\.?",
    re.IGNORECASE,
)
_ZIP_CITY_RE = re.compile(
    r"\b[A-Z]{2}\s+\d{5}(?:-\d{4})?\b"
)
_DOB_LINE_RE = re.compile(
    r"((?:DOB|Date[ \t]+of[ \t]+Birth|Birth[ \t]*Date|D\.O\.B\.?|Geb\.?(?:[ \t]*Datum)?|Né\(e\)[ \t]*le)[ \t]*[:\-]?[ \t]*)"
    r"(\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}|\d{4}[/\-.]\d{1,2}[/\-.]\d{1,2})",
    re.IGNORECASE,
)
_ID_LINE_RE = re.compile(
    r"((?:MRN|Patient[ \t]*ID|PID|UHID(?:/MR)?(?:[ \t]*No\.?)?|Acct(?:[ \t]*#|[ \t]*No\.?)?|Account(?:[ \t]*#|[ \t]*No\.?)?|"
    r"Specimen[ \t]*ID|Sample[ \t]*ID|SID|Accession(?:[ \t]*#|[ \t]*No\.?)?|Control[ \t]*ID|"
    r"Alternate[ \t]*Control[ \t]*Number|Alternate[ \t]*Patient[ \t]*ID|Lab[ \t]*(?:ID|No\.?)|NPI|"
    r"Visit[ \t]*ID|Bill[ \t]*No\.?|Reg\.?[ \t]*No\.?|Ref\.?[ \t]*ID|Order[ \t]*(?:ID|No\.?)|"
    r"Barcode(?:[ \t]*No\.?)?|Passport)[ \t]*[:\-#]?[ \t]*)"
    r"([A-Za-z0-9][A-Za-z0-9\-/.]{3,})",
    re.IGNORECASE,
)
_NEXT_FIELD_STOP = (
    r"(?:Collected|Received|Reported|Registered|Sample|Specimen|Age(?:/Sex)?|Sex|Gender|DOB|Birth|"
    r"Patient[ \t]*(?:ID|Name)|UHID|Visit|Accession|Barcode|Ref\.?(?:[ \t]+|$)|Referred|"
    r"Order|Bill|Lab[ \t]*(?:ID|No)|Client|Reg\.?[ \t]*(?:No|Date))"
)
_PATIENT_NAME_LABEL_RE = re.compile(
    r"((?:Patient(?:[ \t]+Name)?|Pt\.?[ \t]*Name|Name[ \t]+of[ \t]+Patient|Client[ \t]*Name|Name)[ \t]*[:\-][ \t]*)"
    r"((?:(?:Mr|Mrs|Ms|Miss|Master|Smt|Sri)\.?[ \t]*)?"
    r"(?!" + _NEXT_FIELD_STOP + r"\b)[A-Za-z][A-Za-z'.,\-]*"
    r"(?:[ \t]+(?!" + _NEXT_FIELD_STOP + r"\b)[A-Za-z][A-Za-z'.,\-]*){0,3})"
    r"(?=[ \t]*(?:\(\d{1,3}[ \t]*[YyMmDd]|\n|$|[:|;,]|" + _NEXT_FIELD_STOP + r"\b))",
    re.IGNORECASE,
)
_PHYSICIAN_LABEL_RE = re.compile(
    r"((?:Ordering|Referring|Ref\.?[ \t]*(?:By|Doctor|Dr\.?)|Referred[ \t]*By|Physician|Doctor|Dr\.?[ \t]*Name|"
    r"Ordered[ \t]*By|Clinician|Consultant)[ \t]*[:\-][ \t]*)"
    r"((?:Dr\.?[ \t]*)?(?!" + _NEXT_FIELD_STOP + r"\b)[A-Za-z][A-Za-z'.,\-]*"
    r"(?:[ \t]+(?!" + _NEXT_FIELD_STOP + r"\b)[A-Za-z][A-Za-z'.,\-]*){0,3})",
    re.IGNORECASE,
)
_STANDALONE_DR_RE = re.compile(
    r"\b(Dr\.[ \t]*[A-Za-z][A-Za-z'.\-]*(?:[ \t]+[A-Za-z][A-Za-z'.\-]*){0,2})"
    r"(?=[ \t]*(?:\(|,|;|:|\n|$|\bMD\b|\bMBBS\b|\bMS\b|\bDNB\b|\bDM\b|\bMCh\b))",
    re.IGNORECASE,
)
_IN_MOBILE_RE = re.compile(r"(?<!\d)(?<!\.)(?:\+91[ \t\-]?)?[6-9]\d{9}(?!\d)")
_LANDLINE_RE = re.compile(r"(?<!\d)(?:0\d{2,4}|\+\d{1,3})[ \t\-]\d{6,8}(?!\d)")
_SALUTATION_RE = re.compile(r"^(?:mr|mrs|ms|miss|master|smt|sri|dr)\.?[ \t]*", re.IGNORECASE)
_AGE_SEX_SUFFIX_RE = re.compile(r"\(\d{1,3}[ \t]*[YyMmDd](?:[ \t]*/[ \t]*[A-Za-z]+)?\)$")
_HEADER_COMMA_NAME_RE = re.compile(r"^[A-Z]{2,},\s+[A-Z]{2,}(?:\s+[A-Z]\.?)?$")
_LAB_NON_NAME_WORDS = {
    "not",
    "provided",
    "unknown",
    "none",
    "na",
    "n/a",
    "null",
    "self",
    "report",
    "patient",
    "details",
    "specimen",
    "date",
    "collected",
    "received",
    "reported",
    "entered",
    "final",
    "panel",
    "test",
    "tests",
    "cbc",
    "serum",
    "plasma",
    "urine",
    "blood",
    "result",
    "results",
    "lab",
    "laboratory",
    "normal",
    "value",
    "unit",
    "units",
    "reference",
    "interval",
    "range",
    "method",
    "sample",
    "female",
    "male",
    "age",
    "sex",
    "gender",
    "md",
    "mbbs",
    "path",
    "pathology",
    "pathologist",
    "consultant",
    "clinical",
    "biochemistry",
    "haematology",
    "hematology",
    "microbiology",
    "department",
    "diagnostics",
    "collected",
    "registered",
    "verified",
    "approved",
    "authorized",
    "authorised",
    "signature",
    "page",
    "hospital",
    "centre",
    "center",
    "doctor",
    "physician",
    "direct",
    "walk",
    "walkin",
    "name",
    "the",
    "and",
    "for",
    "with",
    "from",
    "this",
    "that",
    "your",
    "more",
    "high",
    "low",
    "total",
    "mean",
    "count",
    "ratio",
    "level",
    "index",
}


class PhiScrubber:
    """Scrubs common PHI patterns from extracted PDF text blocks and full text."""

    def __init__(self) -> None:
        self._name_map: dict[str, str] = {}
        self._doctor_map: dict[str, str] = {}
        self._id_map: dict[str, str] = {}
        self._known_terms: dict[str, str] = {}
        self._counts: Counter[str] = Counter()

    def _register_known_terms(self, raw: str, token: str) -> None:
        cleaned = _AGE_SEX_SUFFIX_RE.sub("", _SALUTATION_RE.sub("", raw.strip()))
        for part in re.split(r"[\s,]+", cleaned):
            word = part.strip(".,():;")
            if len(word) >= 3 and word.isalpha() and word.lower() not in _LAB_NON_NAME_WORDS:
                self._known_terms.setdefault(word.lower(), token)

    def _token(self, mapping: dict[str, str], prefix: str, raw: str) -> str:
        key = raw.strip().lower()
        if key not in mapping:
            mapping[key] = f"{prefix}_{len(mapping) + 1:02d}"
        token = mapping[key]
        if prefix in {"PATIENT_NAME", "PHYSICIAN_NAME"}:
            self._register_known_terms(raw, token)
        return token

    def _is_non_name(self, candidate: str) -> bool:
        cleaned = _AGE_SEX_SUFFIX_RE.sub("", _SALUTATION_RE.sub("", candidate.strip()))
        words = [w.strip(".,:;()") .lower() for w in cleaned.split() if w.strip(".,:;()")]
        if not words:
            return True
        if all(w in _LAB_NON_NAME_WORDS for w in words):
            return True
        if any(ch.isdigit() for ch in cleaned):
            return True
        return False

    def _collect_line_replacements(self, text: str) -> list[tuple[int, int, str, str]]:
        """Return non-overlapping (start, end, replacement, category) edits for a line."""
        candidates: list[tuple[int, int, str, str]] = []

        for m in _EMAIL_RE.finditer(text):
            candidates.append((m.start(), m.end(), "redacted@example.invalid", "email"))
        for m in _SSN_RE.finditer(text):
            candidates.append((m.start(), m.end(), "000-00-0000", "ssn"))
        for m in _AADHAAR_RE.finditer(text):
            candidates.append((m.start(), m.end(), "0000 0000 0000", "national_id"))
        for m in _NHS_RE.finditer(text):
            candidates.append((m.start(), m.end(), "000 000 0000", "national_id"))
        for m in _DOB_LINE_RE.finditer(text):
            candidates.append((m.start(2), m.end(2), "01/01/1980", "dob"))
        for m in _ID_LINE_RE.finditer(text):
            raw_val = m.group(2)
            if raw_val.lower() in {"not", "none", "n/a", "date", "time"}:
                continue
            token = self._token(self._id_map, "ID", raw_val)
            candidates.append((m.start(2), m.end(2), token, "identifier"))
        for m in _PATIENT_NAME_LABEL_RE.finditer(text):
            cand = m.group(2).strip()
            if self._is_non_name(cand):
                continue
            token = self._token(self._name_map, "PATIENT_NAME", cand)
            candidates.append((m.start(2), m.end(2), token, "patient_name"))
        for m in _PHYSICIAN_LABEL_RE.finditer(text):
            cand = m.group(2).strip()
            if self._is_non_name(cand):
                continue
            token = self._token(self._doctor_map, "PHYSICIAN_NAME", cand)
            candidates.append((m.start(2), m.end(2), token, "physician_name"))
        for m in _STANDALONE_DR_RE.finditer(text):
            cand = m.group(1).strip()
            if self._is_non_name(cand):
                continue
            token = self._token(self._doctor_map, "PHYSICIAN_NAME", cand)
            candidates.append((m.start(1), m.end(1), token, "physician_name"))
        for m in _PHONE_RE.finditer(text):
            candidates.append((m.start(), m.end(), "555-0100", "phone"))
        for m in _IN_MOBILE_RE.finditer(text):
            candidates.append((m.start(), m.end(), "555-0100", "phone"))
        for m in _LANDLINE_RE.finditer(text):
            candidates.append((m.start(), m.end(), "555-0100", "phone"))
        for m in _POSTAL_ADDRESS_RE.finditer(text):
            candidates.append((m.start(), m.end(), "100 Sample St", "address"))
        for m in _ZIP_CITY_RE.finditer(text):
            candidates.append((m.start(), m.end(), "XX 00000", "address"))

        # Keep earliest/longest non-overlapping edits.
        candidates.sort(key=lambda item: (item[0], -(item[1] - item[0])))
        selected: list[tuple[int, int, str, str]] = []
        last_end = -1
        for start, end, repl, cat in candidates:
            if start >= last_end:
                selected.append((start, end, repl, cat))
                last_end = end
        return selected

    def _scrub_known_terms(self, text: str) -> str:
        if not self._known_terms or not text:
            return text
        terms = sorted(self._known_terms.keys(), key=len, reverse=True)
        pattern = re.compile(r"\b(?:" + "|".join(re.escape(t) for t in terms) + r")\b", re.IGNORECASE)

        def _sub(m: re.Match[str]) -> str:
            token = self._known_terms[m.group(0).lower()]
            cat = "patient_name" if token.startswith("PATIENT_NAME") else "physician_name"
            self._counts[cat] += 1
            return token

        return pattern.sub(_sub, text)

    def _group_visual_lines(self, boxes: list[dict[str, Any]]) -> list[list[int]]:
        """Group box indices into visual lines sorted top-to-bottom, left-to-right."""
        if not boxes:
            return []
        ordered = sorted(
            range(len(boxes)),
            key=lambda i: (
                (float(boxes[i].get("top", 0.0)) + float(boxes[i].get("bottom", 0.0))) / 2.0,
                float(boxes[i].get("left", 0.0)),
                i,
            ),
        )
        lines: list[list[int]] = []
        line_y: list[float] = []
        for idx in ordered:
            b = boxes[idx]
            yc = (float(b.get("top", 0.0)) + float(b.get("bottom", 0.0))) / 2.0
            bh = max(4.0, float(b.get("bottom", 0.0)) - float(b.get("top", 0.0)))
            tol = max(3.5, min(6.0, bh * 0.45))
            if lines and abs(yc - line_y[-1]) <= tol:
                lines[-1].append(idx)
                n = len(lines[-1])
                line_y[-1] = ((line_y[-1] * (n - 1)) + yc) / n
            else:
                lines.append([idx])
                line_y.append(yc)

        for line in lines:
            line.sort(key=lambda i: (float(boxes[i].get("left", 0.0)), i))
        return lines

    def scrub_text(self, text: str, *, is_header_block: bool = False) -> str:
        out = text

        def _sub_email(m: re.Match[str]) -> str:
            self._counts["email"] += 1
            return "redacted@example.invalid"

        out = _EMAIL_RE.sub(_sub_email, out)

        def _sub_ssn(m: re.Match[str]) -> str:
            self._counts["ssn"] += 1
            return "000-00-0000"

        out = _SSN_RE.sub(_sub_ssn, out)

        def _sub_aadhaar(m: re.Match[str]) -> str:
            self._counts["national_id"] += 1
            return "0000 0000 0000"

        out = _AADHAAR_RE.sub(_sub_aadhaar, out)

        def _sub_nhs(m: re.Match[str]) -> str:
            self._counts["national_id"] += 1
            return "000 000 0000"

        out = _NHS_RE.sub(_sub_nhs, out)

        def _sub_dob(m: re.Match[str]) -> str:
            self._counts["dob"] += 1
            return f"{m.group(1)}01/01/1980"

        out = _DOB_LINE_RE.sub(_sub_dob, out)

        def _sub_id(m: re.Match[str]) -> str:
            raw_val = m.group(2)
            if raw_val.lower() in {"not", "none", "n/a", "date", "time"}:
                return m.group(0)
            self._counts["identifier"] += 1
            return f"{m.group(1)}{self._token(self._id_map, 'ID', raw_val)}"

        out = _ID_LINE_RE.sub(_sub_id, out)

        def _sub_patient_name(m: re.Match[str]) -> str:
            cand = m.group(2).strip()
            if self._is_non_name(cand):
                return m.group(0)
            self._counts["patient_name"] += 1
            return f"{m.group(1)}{self._token(self._name_map, 'PATIENT_NAME', cand)}"

        out = _PATIENT_NAME_LABEL_RE.sub(_sub_patient_name, out)

        def _sub_physician(m: re.Match[str]) -> str:
            cand = m.group(2).strip()
            if self._is_non_name(cand):
                return m.group(0)
            self._counts["physician_name"] += 1
            return f"{m.group(1)}{self._token(self._doctor_map, 'PHYSICIAN_NAME', cand)}"

        out = _PHYSICIAN_LABEL_RE.sub(_sub_physician, out)

        def _sub_dr(m: re.Match[str]) -> str:
            cand = m.group(1).strip()
            if self._is_non_name(cand):
                return m.group(0)
            self._counts["physician_name"] += 1
            return self._token(self._doctor_map, "PHYSICIAN_NAME", cand)

        out = _STANDALONE_DR_RE.sub(_sub_dr, out)

        def _sub_phone(m: re.Match[str]) -> str:
            self._counts["phone"] += 1
            return "555-0100"

        out = _PHONE_RE.sub(_sub_phone, out)
        out = _IN_MOBILE_RE.sub(_sub_phone, out)
        out = _LANDLINE_RE.sub(_sub_phone, out)

        def _sub_addr(m: re.Match[str]) -> str:
            self._counts["address"] += 1
            return "100 Sample St"

        out = _POSTAL_ADDRESS_RE.sub(_sub_addr, out)

        def _sub_zip(m: re.Match[str]) -> str:
            self._counts["address"] += 1
            return "XX 00000"

        out = _ZIP_CITY_RE.sub(_sub_zip, out)

        if is_header_block and _HEADER_COMMA_NAME_RE.match(out.strip()):
            self._counts["patient_name"] += 1
            out = self._token(self._name_map, "PATIENT_NAME", out.strip())

        return out

    def scrub_page(self, page: dict[str, Any]) -> tuple[dict[str, Any], dict[str, int]]:
        """Return a new page dict with scrubbed boxes/full_text and scrub counts."""
        before = Counter(self._counts)
        height = float(page.get("height", 842.0) or 842.0)
        raw_boxes = list(page.get("blocks") or page.get("boxes") or [])
        new_boxes = [dict(b) for b in raw_boxes]

        # Pass 1: scrub reconstructed visual lines so word-level PDFium fragments
        # (even when stored out of reading order) are matched across box boundaries.
        for line_indices in self._group_visual_lines(new_boxes):
            parts: list[str] = []
            spans: list[tuple[int, int, int]] = []
            cursor = 0
            for idx in line_indices:
                txt = str(new_boxes[idx]["text"])
                if parts:
                    parts.append(" ")
                    cursor += 1
                start = cursor
                parts.append(txt)
                cursor += len(txt)
                spans.append((start, cursor, idx))
            line_text = "".join(parts)
            edits = self._collect_line_replacements(line_text)
            if not edits:
                continue

            # Split multi-token visual lines into independent edits per overlapping box
            # while keeping bbox geometry and minLength>=1 intact.
            for idx_pos, (bs, be, box_idx) in enumerate(spans):
                orig = str(new_boxes[box_idx]["text"])
                box_edits: list[tuple[int, int, str]] = []
                for es, ee, repl, cat in edits:
                    os_ = max(bs, es)
                    oe_ = min(be, ee)
                    if os_ < oe_:
                        box_edits.append((os_ - bs, oe_ - bs, repl))
                        if os_ == es:
                            self._counts[cat] += 1
                if not box_edits:
                    continue
                rebuilt: list[str] = []
                pos = 0
                for ls, le, repl in box_edits:
                    rebuilt.append(orig[pos:ls])
                    rebuilt.append(repl)
                    pos = le
                rebuilt.append(orig[pos:])
                final_txt = "".join(rebuilt).strip()
                new_boxes[box_idx]["text"] = final_txt if final_txt else box_edits[0][2]

        # Pass 2: single-box fallback for standalone header comma names and
        # vertical "Label\nValue" pairs where the value sits in the next box.
        pending_label: str | None = None
        for box in new_boxes:
            text = str(box["text"])
            is_header = float(box.get("top", 0.0)) < height * 0.25
            lower = text.strip().lower().rstrip(":-")

            if pending_label is not None and not self._is_non_name(text.strip()):
                if pending_label == "patient_name" and "PATIENT_NAME_" not in text:
                    self._counts["patient_name"] += 1
                    scrubbed_text = self._token(self._name_map, "PATIENT_NAME", text)
                elif pending_label == "physician_name" and "PHYSICIAN_NAME_" not in text:
                    self._counts["physician_name"] += 1
                    scrubbed_text = self._token(self._doctor_map, "PHYSICIAN_NAME", text)
                elif pending_label == "dob":
                    if re.search(r"\d{1,2}[/\-.]\d{1,2}[/\-.]\d{2,4}|\d{4}[/\-.]\d{1,2}[/\-.]\d{1,2}", text):
                        self._counts["dob"] += 1
                        scrubbed_text = "01/01/1980"
                    else:
                        scrubbed_text = self.scrub_text(text, is_header_block=is_header)
                elif pending_label == "identifier" and "ID_" not in text:
                    if re.match(r"^[A-Za-z0-9][A-Za-z0-9\-/.]{3,}$", text.strip()):
                        self._counts["identifier"] += 1
                        scrubbed_text = self._token(self._id_map, "ID", text)
                    else:
                        scrubbed_text = self.scrub_text(text, is_header_block=is_header)
                else:
                    scrubbed_text = text
                pending_label = None
            else:
                if is_header and _HEADER_COMMA_NAME_RE.match(text.strip()):
                    self._counts["patient_name"] += 1
                    scrubbed_text = self._token(self._name_map, "PATIENT_NAME", text.strip())
                else:
                    scrubbed_text = text
                if lower in {"patient name", "pt. name", "pt name", "name of patient"}:
                    pending_label = "patient_name"
                elif lower in {"ordering", "referring", "ref. by", "ref by", "referred by", "physician", "doctor", "dr. name"}:
                    pending_label = "physician_name"
                elif lower in {"dob", "date of birth", "d.o.b", "d.o.b."}:
                    pending_label = "dob"
                elif lower in {"mrn", "patient id", "pid", "uhid", "specimen id", "control id", "acct #", "accession", "npi", "ssn"}:
                    pending_label = "identifier"
                else:
                    pending_label = None

            box["text"] = scrubbed_text

        # Pass 3: redact any previously discovered name/doctor tokens inside other boxes and full_text.
        for box in new_boxes:
            box["text"] = self._scrub_known_terms(str(box["text"]))

        scrubbed_full_text = self._scrub_known_terms(self.scrub_text(str(page.get("full_text", ""))))
        delta = {k: self._counts[k] - before.get(k, 0) for k in self._counts if self._counts[k] > before.get(k, 0)}

        out = dict(page)
        if "blocks" in out:
            out["blocks"] = new_boxes
        else:
            out["boxes"] = new_boxes
        out["full_text"] = scrubbed_full_text
        out["phi_scrubbed"] = True
        out["scrub_report"] = delta
        return out, delta

    @property
    def total_counts(self) -> dict[str, int]:
        return dict(self._counts)


def _clamp_and_filter_boxes(
    boxes: list[dict[str, Any]],
    width: float,
    height: float,
) -> tuple[list[dict[str, Any]], int, int]:
    """Drop wholly off-page boxes and clamp partially overlapping ones to page bounds."""
    kept: list[dict[str, Any]] = []
    dropped = 0
    clamped = 0
    for b in boxes:
        left = float(b["left"])
        right = float(b["right"])
        top = float(b["top"])
        bottom = float(b["bottom"])
        if left > right:
            left, right = right, left
        if top > bottom:
            top, bottom = bottom, top
        if right <= 0.0 or left >= width or bottom <= 0.0 or top >= height:
            dropped += 1
            continue
        new_left = min(max(left, 0.0), width)
        new_right = min(max(right, 0.0), width)
        new_top = min(max(top, 0.0), height)
        new_bottom = min(max(bottom, 0.0), height)
        if (new_left, new_right, new_top, new_bottom) != (left, right, top, bottom):
            clamped += 1
        nb = dict(b)
        nb["id"] = len(kept)
        nb["left"] = round(new_left, 3)
        nb["right"] = round(new_right, 3)
        nb["top"] = round(new_top, 3)
        nb["bottom"] = round(new_bottom, 3)
        kept.append(nb)
    return kept, dropped, clamped


def rescrub_jsonl(path: Path) -> dict[str, Any]:
    """Re-scrub all pages in a JSONL file per document and clean out-of-bounds boxes."""
    import json
    from collections import defaultdict

    import jsonschema

    schema_path = Path(__file__).resolve().parents[1] / "schemas" / "tagger_page.schema.json"
    schema = json.loads(schema_path.read_text(encoding="utf-8"))

    raw_records = [
        json.loads(line)
        for line in path.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    by_doc: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for rec in raw_records:
        by_doc[rec["doc_id"]].append(rec)

    totals: Counter[str] = Counter()
    oob_dropped = 0
    oob_clamped = 0
    out_records: list[dict[str, Any]] = []

    for doc_id in sorted(by_doc.keys()):
        doc_pages = sorted(by_doc[doc_id], key=lambda p: int(p["page_number"]))
        scrubber = PhiScrubber()
        scrubbed_pages: list[dict[str, Any]] = []
        for page in doc_pages:
            sp, _ = scrubber.scrub_page(page)
            scrubbed_pages.append(sp)
        for sp in scrubbed_pages:
            raw_boxes = list(sp.get("boxes") or sp.get("blocks") or [])
            cleaned_boxes, dropped, clamped = _clamp_and_filter_boxes(
                raw_boxes,
                float(sp["width"]),
                float(sp["height"]),
            )
            oob_dropped += dropped
            oob_clamped += clamped
            for b in cleaned_boxes:
                b["text"] = scrubber._scrub_known_terms(str(b["text"])) or "REDACTED"
            sp["boxes"] = cleaned_boxes
            sp["full_text"] = scrubber._scrub_known_terms(str(sp.get("full_text", "")))
            sp["phi_scrubbed"] = True
            jsonschema.validate(instance=sp, schema=schema)
            out_records.append(sp)
        totals.update(scrubber.total_counts)

    tmp_path = path.with_suffix(path.suffix + ".tmp")
    with tmp_path.open("w", encoding="utf-8") as fh:
        for rec in out_records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
    tmp_path.replace(path)

    return {
        "path": str(path),
        "docs": len(by_doc),
        "pages": len(out_records),
        "oob_dropped": oob_dropped,
        "oob_clamped": oob_clamped,
        "scrub_totals": dict(totals),
    }


def main() -> None:
    import argparse
    import json

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rescrub", type=Path, nargs="+", required=True, help="JSONL files to re-scrub in place.")
    args = parser.parse_args()
    for p in args.rescrub:
        stats = rescrub_jsonl(p)
        print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
