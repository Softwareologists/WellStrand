"""Int8 256-dim vector index over all 18,191 bundled LOINC lab codes."""

from __future__ import annotations

import gzip
import json
import re
from collections import defaultdict
from pathlib import Path
from typing import Any

import numpy as np

from loinc_pairs.builder import _entry_text
from synth.content_sources import LoincEntry, load_loinc_entries


def _norm_tok(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", text.lower()).strip()


_BRITISH_TO_US: tuple[tuple[str, str], ...] = (
    ("haemoglobin", "hemoglobin"),
    ("haematocrit", "hematocrit"),
    ("haematology", "hematology"),
    ("leucocytes", "leukocytes"),
    ("leucocyte", "leukocyte"),
    ("leucocytic", "leukocytic"),
    ("oestradiol", "estradiol"),
    ("oestrogen", "estrogen"),
    ("colour", "color"),
    ("faecal", "fecal"),
    ("oesophagus", "esophagus"),
    ("anaemia", "anemia"),
    ("paediatric", "pediatric"),
    ("tumour", "tumor"),
    ("litre", "liter"),
    ("millimetre", "millimeter"),
    ("analyse", "analyze"),
    ("serum", "serum"),
)

_ABBREV_EXPANSIONS: dict[str, str] = {
    "hb": "hemoglobin hb",
    "hgb": "hemoglobin hgb",
    "pcv": "hematocrit pcv",
    "hct": "hematocrit hct",
    "tlc": "white blood cell count wbc tlc",
    "wbc": "white blood cell count wbc",
    "rbc": "red blood cell count rbc",
    "plt": "platelet count plt",
    "rdw": "red cell distribution width rdw",
    "mcv": "mean corpuscular volume mcv",
    "mch": "mean corpuscular hemoglobin mch",
    "mchc": "mean corpuscular hemoglobin concentration mchc",
    "esr": "erythrocyte sedimentation rate esr",
    "sgpt": "alanine aminotransferase alt sgpt",
    "alt": "alanine aminotransferase alt",
    "sgot": "aspartate aminotransferase ast sgot",
    "ast": "aspartate aminotransferase ast",
    "alp": "alkaline phosphatase alp",
    "ggt": "gamma glutamyl transferase ggt",
    "ggtp": "gamma glutamyl transferase ggtp",
    "bun": "urea nitrogen bun",
    "fbs": "fasting glucose fbs",
    "ppbs": "postprandial glucose ppbs",
    "rbs": "random glucose rbs",
    "hba1c": "hemoglobin a1c hba1c",
    "a1c": "hemoglobin a1c",
    "tsh": "thyrotropin tsh",
    "ft3": "free triiodothyronine ft3",
    "ft4": "free thyroxine ft4",
    "t3": "triiodothyronine t3",
    "t4": "thyroxine t4",
    "crp": "c reactive protein crp",
    "hscrp": "high sensitivity c reactive protein hscrp",
    "hs-crp": "high sensitivity c reactive protein hscrp",
    "egfr": "estimated glomerular filtration rate egfr",
    "tibc": "total iron binding capacity tibc",
    "uibc": "unsaturated iron binding capacity uibc",
    "uacr": "urine albumin creatinine ratio uacr",
    "vldl": "very low density lipoprotein cholesterol vldl",
    "hdl": "high density lipoprotein cholesterol hdl",
    "ldl": "low density lipoprotein cholesterol ldl",
    "pt": "prothrombin time pt",
    "inr": "international normalized ratio inr",
    "aptt": "activated partial thromboplastin time aptt",
}


def normalize_clinical_query(text: str) -> str:
    """Normalize UK/US spellings, dotted acronyms, and common clinical abbreviations."""
    s = (text or "").strip().lower()
    if not s:
        return ""
    # Collapse dotted acronyms like r.d.w -> rdw, e.s.r -> esr, p.c.v -> pcv.
    s = re.sub(r"\b(?:[a-z]\.){2,}[a-z]?\b", lambda m: m.group(0).replace(".", ""), s)
    # Reorder common inverted comma phrases like "bilirubin, total" -> "total bilirubin".
    m_inv = re.match(r"^([a-z0-9\s\-]+),\s*(total|direct|indirect|free|fasting|random|serum|urine|plasma)$", s)
    if m_inv:
        s = f"{m_inv.group(2)} {m_inv.group(1)}"
    for uk, us in _BRITISH_TO_US:
        if uk in s:
            s = s.replace(uk, us)
    s = re.sub(r"[,;/()]+", " ", s)
    s = re.sub(r"\s+", " ", s).strip()

    # Expand exact acronym tokens without blowing up long phrases.
    toks = s.split()
    if len(toks) <= 4:
        expanded: list[str] = []
        seen: set[str] = set()
        for t in toks:
            rep = _ABBREV_EXPANSIONS.get(t, t)
            for rt in rep.split():
                if rt not in seen:
                    seen.add(rt)
                    expanded.append(rt)
        s = " ".join(expanded)
    elif s in _ABBREV_EXPANSIONS:
        s = _ABBREV_EXPANSIONS[s]
    return s


def format_query_text(query: str, unit: str | None = None, section_hint: str | None = None) -> str:
    """Format dense bi-encoder query text without raw units.

    Raw units (e.g. cells/cu.mm, Million/cu.mm) pull dense embeddings toward
    unrelated codes sharing unit tokens; unit matching is handled by the ranker.
    """
    norm_q = normalize_clinical_query(query)
    parts = [norm_q or query.strip()]
    if section_hint:
        sh = normalize_clinical_query(section_hint)
        if sh and sh != norm_q:
            parts.append(sh)
    return " | ".join(p for p in parts if p)


def format_entry_text(entry: LoincEntry) -> str:
    return _entry_text(entry)


def quantize_int8_per_vector(vectors: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Quantize L2-normalized float32 vectors [M, D] -> (int8 [M, D], float16 scales [M])."""
    v = vectors.astype(np.float32)
    max_abs = np.max(np.abs(v), axis=1)
    scales = np.where(max_abs > 1e-8, max_abs / 127.0, 1.0 / 127.0).astype(np.float32)
    q = np.rint(v / scales[:, None]).clip(-127, 127).astype(np.int8)
    return q, scales.astype(np.float16)


def build_meta_records(entries: list[LoincEntry]) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    for e in entries:
        records.append(
            {
                "c": e.code,
                "cp": e.component,
                "sn": e.short_name,
                "ln": e.long_common_name,
                "sy": e.system,
                "sp": e.specimen,
                "sc": e.scale_type,
                "cl": e.loinc_class,
                "u": list(e.example_ucum_units[:6]),
                "r": int(e.common_test_rank),
                "rn": list(e.related_names[:8]),
            }
        )
    return records


def save_int8_index(
    out_dir: Path,
    entries: list[LoincEntry],
    vectors_fp32: np.ndarray,
    *,
    dim: int = 256,
) -> dict[str, Any]:
    out_dir.mkdir(parents=True, exist_ok=True)
    q, scales = quantize_int8_per_vector(vectors_fp32)
    (out_dir / "loinc_index_int8.bin").write_bytes(q.tobytes())
    (out_dir / "loinc_index_scales_f16.bin").write_bytes(scales.tobytes())
    meta = {
        "num_codes": len(entries),
        "dim": int(dim),
        "dtype": "int8_per_vec_f16_scale",
        "records": build_meta_records(entries),
    }
    meta_gz_path = out_dir / "loinc_index_meta.json.gz"
    with gzip.open(meta_gz_path, "wt", encoding="utf-8", compresslevel=9) as gz_fh:
        json.dump(meta, gz_fh, separators=(",", ":"), ensure_ascii=False)
    return {
        "num_codes": len(entries),
        "dim": int(dim),
        "vectors_bytes": int(q.nbytes),
        "scales_bytes": int(scales.nbytes),
        "meta_bytes": int(meta_gz_path.stat().st_size),
    }


class LoincInt8Index:
    """In-memory int8 LOINC index with fast quantized cosine search and lexical lookup."""

    def __init__(self, index_dir: Path) -> None:
        gz_path = index_dir / "loinc_index_meta.json.gz"
        raw_path = index_dir / "loinc_index_meta.json"
        if gz_path.exists():
            with gzip.open(gz_path, "rt", encoding="utf-8") as gz_fh:
                meta = json.load(gz_fh)
        else:
            meta = json.loads(raw_path.read_text(encoding="utf-8"))
        self.num_codes: int = int(meta["num_codes"])
        self.dim: int = int(meta["dim"])
        self.records: list[dict[str, Any]] = meta["records"]
        self.code_to_idx: dict[str, int] = {r["c"]: i for i, r in enumerate(self.records)}

        q_raw = np.fromfile(index_dir / "loinc_index_int8.bin", dtype=np.int8)
        self.vectors_q = q_raw.reshape(self.num_codes, self.dim)
        self.scales = np.fromfile(index_dir / "loinc_index_scales_f16.bin", dtype=np.float16).astype(np.float32)
        # Dequantized fp32 view cached for fast BLAS dot-product in Python evaluation (~18 MB RAM).
        self.vectors_f32 = (self.vectors_q.astype(np.float32) * self.scales[:, None])

        # Inverted index for fast lexical candidate augmentation.
        self._exact_map: dict[str, list[int]] = defaultdict(list)
        self._tok_map: dict[str, list[int]] = defaultdict(list)
        for i, r in enumerate(self.records):
            for key_src in (r["cp"], r["sn"]):
                nk = _norm_tok(key_src)
                if nk:
                    self._exact_map[nk].append(i)
                    for tok in nk.split():
                        if len(tok) >= 3:
                            self._tok_map[tok].append(i)

    def search_vectors(self, query_vec: np.ndarray, top_k: int = 25) -> tuple[np.ndarray, np.ndarray]:
        q = query_vec.astype(np.float32).reshape(-1)
        norm = float(np.linalg.norm(q))
        if norm > 1e-8:
            q = q / norm
        sims = self.vectors_f32 @ q
        k = min(top_k, self.num_codes)
        idx = np.argpartition(-sims, k - 1)[:k]
        idx = idx[np.argsort(-sims[idx])]
        return idx, sims[idx]

    def search_batch(self, query_vecs: np.ndarray, top_k: int = 25) -> tuple[np.ndarray, np.ndarray]:
        q = query_vecs.astype(np.float32)
        sims = q @ self.vectors_f32.T  # [B, M]
        k = min(top_k, self.num_codes)
        part = np.argpartition(-sims, k - 1, axis=1)[:, :k]
        row_arange = np.arange(sims.shape[0])[:, None]
        part_sims = sims[row_arange, part]
        order = np.argsort(-part_sims, axis=1)
        return part[row_arange, order], part_sims[row_arange, order]

    def lexical_candidates(self, query: str, max_candidates: int = 10) -> list[int]:
        nq = _norm_tok(normalize_clinical_query(query))
        if not nq:
            return []
        hits: list[int] = list(self._exact_map.get(nq, ()))
        if len(hits) < max_candidates:
            toks = [t for t in nq.split() if len(t) >= 3]
            counts: dict[int, int] = defaultdict(int)
            for t in toks[:4]:
                for idx in self._tok_map.get(t, ())[:200]:
                    counts[idx] += 1
            for idx, _ in sorted(
                counts.items(),
                key=lambda kv: (-kv[1], self.records[kv[0]]["r"]),
            ):
                if idx not in hits:
                    hits.append(idx)
                if len(hits) >= max_candidates:
                    break
        return hits[:max_candidates]
