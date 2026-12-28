"""Profile real PDFium box layouts including per-page layout archetypes."""

from __future__ import annotations

import argparse
import json
import statistics
from collections import defaultdict
from pathlib import Path
from typing import Any

DEFAULT_FALLBACK_PROFILES: list[dict[str, Any]] = [
    {
        "lab_family": "labcorp_us",
        "country": "US",
        "language": "en",
        "template_style": "us_fixed_width",
        "decimal_sep": ".",
        "date_format": "MM/DD/YYYY",
        "page_width": 612.0,
        "page_height": 792.0,
        "header_band_frac": 0.16,
        "footer_band_frac": 0.90,
        "median_box_height": 9.0,
        "median_line_spacing": 11.5,
        "x_column_anchors": [0.04, 0.36, 0.48, 0.56, 0.72, 0.91],
        "unit_system": "conventional",
        "source_pages_profiled": 0,
        "page_archetypes": [],
    },
    {
        "lab_family": "apollo_multi_page",
        "country": "IN",
        "language": "en",
        "template_style": "apollo_multi_page",
        "decimal_sep": ".",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.21,
        "footer_band_frac": 0.80,
        "median_box_height": 8.8,
        "median_line_spacing": 13.0,
        "x_column_anchors": [0.04, 0.40, 0.54, 0.63, 0.78],
        "unit_system": "conventional",
        "source_pages_profiled": 0,
        "page_archetypes": [
            {"archetype": "dense_5col_nested_method", "page_count": 1},
            {"archetype": "single_test_multiline_unit", "page_count": 1},
            {"archetype": "panel_plus_4col_ncep_matrix", "page_count": 1},
            {"archetype": "stacked_mini_tables_repeated_headers", "page_count": 1},
            {"archetype": "qualitative_urinalysis_panel", "page_count": 1},
            {"archetype": "comment_overflow_negative", "page_count": 1},
            {"archetype": "blank_watermark_negative", "page_count": 1},
            {"archetype": "terms_and_conditions_negative", "page_count": 1},
        ],
    },
    {
        "lab_family": "agilus_srl_multi_page",
        "country": "IN",
        "language": "en",
        "template_style": "agilus_srl_multi_page",
        "decimal_sep": ".",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.22,
        "footer_band_frac": 0.83,
        "median_box_height": 8.5,
        "median_line_spacing": 11.8,
        "x_column_anchors": [0.06, 0.44, 0.60, 0.85],
        "unit_system": "conventional",
        "source_pages_profiled": 0,
        "page_archetypes": [
            {"archetype": "unit_last_inline_method_flag", "page_count": 1},
            {"archetype": "continuation_orphan_method_smear", "page_count": 1},
            {"archetype": "multiline_stratified_ref_col", "page_count": 1},
            {"archetype": "prose_only_interpretation_negative", "page_count": 1},
            {"archetype": "risk_matrix_continuation_negative", "page_count": 1},
            {"archetype": "conditions_two_col_negative", "page_count": 1},
        ],
    },
    {
        "lab_family": "pharmeasy_thyrocare_multi_page",
        "country": "IN",
        "language": "en",
        "template_style": "pharmeasy_thyrocare_multi_page",
        "decimal_sep": ".",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.24,
        "footer_band_frac": 0.88,
        "median_box_height": 8.5,
        "median_line_spacing": 12.2,
        "x_column_anchors": [0.05, 0.44, 0.67, 0.78, 0.86],
        "unit_system": "conventional",
        "source_pages_profiled": 0,
        "page_archetypes": [
            {"archetype": "cover_negative", "page_count": 1},
            {"archetype": "availability_summary_negative", "page_count": 1},
            {"archetype": "four_col_two_box_guideline_cards", "page_count": 1},
            {"archetype": "four_col_single_test_age_sex_ref", "page_count": 1},
            {"archetype": "five_col_inline_ref_ncep_bottom", "page_count": 1},
            {"archetype": "four_col_stacked_below_row_ref", "page_count": 1},
            {"archetype": "four_col_single_test_guideline_table", "page_count": 1},
            {"archetype": "conditions_rounded_boxes_negative", "page_count": 1},
        ],
    },
    {
        "lab_family": "drlogy_in",
        "country": "IN",
        "language": "en",
        "template_style": "india_boxed_panel",
        "decimal_sep": ".",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.20,
        "footer_band_frac": 0.88,
        "median_box_height": 9.5,
        "median_line_spacing": 14.0,
        "x_column_anchors": [0.05, 0.42, 0.60, 0.74],
        "unit_system": "conventional",
        "source_pages_profiled": 0,
        "page_archetypes": [],
    },
    {
        "lab_family": "labsmart_in",
        "country": "IN",
        "language": "en",
        "template_style": "india_clean_clinical",
        "decimal_sep": ".",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.18,
        "footer_band_frac": 0.89,
        "median_box_height": 9.0,
        "median_line_spacing": 13.5,
        "x_column_anchors": [0.06, 0.44, 0.58, 0.72],
        "unit_system": "conventional",
        "source_pages_profiled": 0,
        "page_archetypes": [],
    },
    {
        "lab_family": "randox_uk",
        "country": "GB",
        "language": "en",
        "template_style": "uk_si_cards",
        "decimal_sep": ".",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.14,
        "footer_band_frac": 0.91,
        "median_box_height": 9.5,
        "median_line_spacing": 15.0,
        "x_column_anchors": [0.06, 0.40, 0.56, 0.72],
        "unit_system": "si",
        "source_pages_profiled": 0,
        "page_archetypes": [],
    },
    {
        "lab_family": "eu_german_comma",
        "country": "DE",
        "language": "de",
        "template_style": "eu_comma_two_col",
        "decimal_sep": ",",
        "date_format": "DD.MM.YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.16,
        "footer_band_frac": 0.90,
        "median_box_height": 8.5,
        "median_line_spacing": 12.5,
        "x_column_anchors": [0.04, 0.25, 0.33, 0.41, 0.53, 0.74, 0.82, 0.90],
        "unit_system": "si",
        "source_pages_profiled": 0,
        "page_archetypes": [],
    },
    {
        "lab_family": "eu_french_standard",
        "country": "FR",
        "language": "fr",
        "template_style": "eu_comma_cumulative",
        "decimal_sep": ",",
        "date_format": "DD/MM/YYYY",
        "page_width": 595.28,
        "page_height": 841.89,
        "header_band_frac": 0.17,
        "footer_band_frac": 0.89,
        "median_box_height": 9.0,
        "median_line_spacing": 13.0,
        "x_column_anchors": [0.05, 0.40, 0.52, 0.64, 0.77],
        "unit_system": "si",
        "source_pages_profiled": 0,
        "page_archetypes": [],
    },
]

_FAMILY_TO_STYLE = {
    "labcorp_us": ("us_fixed_width", ".", "MM/DD/YYYY", "conventional"),
    "quest_us": ("us_fixed_width", ".", "MM/DD/YYYY", "conventional"),
    "mayo_us": ("us_fixed_width", ".", "MM/DD/YYYY", "conventional"),
    "arup_us": ("us_fixed_width", ".", "MM/DD/YYYY", "conventional"),
    "genova_us": ("uk_si_cards", ".", "MM/DD/YYYY", "conventional"),
    "directlabs_us": ("us_fixed_width", ".", "MM/DD/YYYY", "conventional"),
    "walkinlab_us": ("us_fixed_width", ".", "MM/DD/YYYY", "conventional"),
    "lifeextension_us": ("uk_si_cards", ".", "MM/DD/YYYY", "conventional"),
    "drlogy_in": ("india_boxed_panel", ".", "DD/MM/YYYY", "conventional"),
    "labsmart_in": ("india_clean_clinical", ".", "DD/MM/YYYY", "conventional"),
    "hod_in": ("india_boxed_panel", ".", "DD/MM/YYYY", "conventional"),
    "flabs_in": ("india_clean_clinical", ".", "DD/MM/YYYY", "conventional"),
    "maxlab_in": ("india_boxed_panel", ".", "DD/MM/YYYY", "conventional"),
    "thyrocare_in": ("pharmeasy_thyrocare_multi_page", ".", "DD/MM/YYYY", "conventional"),
    "niroggyan_in": ("uk_si_cards", ".", "DD/MM/YYYY", "conventional"),
    "apollo_multi_page": ("apollo_multi_page", ".", "DD/MM/YYYY", "conventional"),
    "agilus_srl_multi_page": ("agilus_srl_multi_page", ".", "DD/MM/YYYY", "conventional"),
    "pharmeasy_thyrocare_multi_page": ("pharmeasy_thyrocare_multi_page", ".", "DD/MM/YYYY", "conventional"),
    "randox_uk": ("uk_si_cards", ".", "DD/MM/YYYY", "si"),
    "tdl_uk": ("uk_si_cards", ".", "DD/MM/YYYY", "si"),
    "innoquest_my": ("apac_bilingual_cumulative", ".", "DD/MM/YYYY", "si"),
    "une_pathology_au": ("au_compact_cumulative", ".", "DD/MM/YYYY", "si"),
    "uottawa_ca": ("eu_comma_cumulative", ",", "DD/MM/YYYY", "si"),
}


def _cluster_x_anchors(xs: list[float], max_clusters: int = 6) -> list[float]:
    if not xs:
        return [0.05, 0.42, 0.58, 0.74]
    bins: dict[int, list[float]] = defaultdict(list)
    for x in xs:
        if 0.0 <= x <= 1.0:
            bins[round(x * 20)].append(x)
    top_bins = sorted(bins.items(), key=lambda kv: len(kv[1]), reverse=True)[:max_clusters]
    anchors = sorted(round(statistics.mean(vals), 3) for _, vals in top_bins)
    return anchors or [0.05, 0.42, 0.58, 0.74]


def _classify_page_archetype(page: dict[str, Any]) -> tuple[str, list[float]]:
    w = float(page.get("width") or 595.28)
    h = float(page.get("height") or 841.89)
    boxes = page.get("boxes") or []
    body_boxes = [b for b in boxes if 0.15 * h <= float(b["top"]) <= 0.88 * h]
    body_lefts = [float(b["left"]) / w for b in body_boxes]
    anchors = _cluster_x_anchors(body_lefts, max_clusters=8)
    n_body = len(body_boxes)

    if n_body < 12:
        density = "sparse_or_cover"
    elif n_body < 45:
        density = "medium"
    elif n_body < 110:
        density = "dense"
    else:
        density = "very_dense"

    n_cols = len(anchors)
    if n_cols <= 2:
        col_bucket = "prose_or_single_col"
    elif n_cols == 3:
        col_bucket = "3col"
    elif n_cols == 4:
        col_bucket = "4col"
    elif n_cols <= 6:
        col_bucket = "5to6col"
    else:
        col_bucket = "multi_col_7plus"

    return f"{density}_{col_bucket}", anchors


def profile_real_pages(pages_paths: Path | list[Path]) -> list[dict[str, Any]]:
    """Derive lab-family and per-page layout archetype profiles from real PDFium pages."""
    paths = [pages_paths] if isinstance(pages_paths, Path) else list(pages_paths)
    existing = [p for p in paths if p.exists()]
    if not existing:
        return list(DEFAULT_FALLBACK_PROFILES)

    by_family: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for pages_path in existing:
        for line in pages_path.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            page = json.loads(line)
            if page.get("is_likely_scanned"):
                continue
            by_family[page["lab_family"]].append(page)

    if not by_family:
        return list(DEFAULT_FALLBACK_PROFILES)

    profiles: list[dict[str, Any]] = []
    seen_families: set[str] = set()
    for family, pages in sorted(by_family.items()):
        seen_families.add(family)
        sample = pages[0]
        widths = [float(p["width"]) for p in pages]
        heights = [float(p["height"]) for p in pages]
        box_heights: list[float] = []
        line_spacings: list[float] = []
        norm_lefts: list[float] = []
        archetypes: dict[str, dict[str, Any]] = {}

        for p in pages:
            w = float(p["width"]) or 595.28
            h = float(p["height"]) or 841.89
            boxes = p.get("boxes") or []
            tops = sorted(float(b["top"]) for b in boxes if 0.15 * h <= float(b["top"]) <= 0.88 * h)
            for b in boxes:
                bh = float(b["bottom"]) - float(b["top"])
                if 3.0 <= bh <= 28.0:
                    box_heights.append(bh)
                if 0.15 * h <= float(b["top"]) <= 0.88 * h:
                    norm_lefts.append(float(b["left"]) / w)
            for a, b_top in zip(tops, tops[1:]):
                dy = b_top - a
                if 6.0 <= dy <= 32.0:
                    line_spacings.append(dy)

            arch_name, arch_anchors = _classify_page_archetype(p)
            entry = archetypes.setdefault(
                arch_name,
                {"archetype": arch_name, "page_count": 0, "x_column_anchors": arch_anchors},
            )
            entry["page_count"] += 1

        style_tuple = _FAMILY_TO_STYLE.get(
            family,
            (
                "india_clean_clinical",
                ".",
                "DD/MM/YYYY",
                "si" if sample["country"] in {"GB", "AU", "MY", "DE", "FR", "CA"} else "conventional",
            ),
        )
        profiles.append(
            {
                "lab_family": family,
                "country": sample["country"],
                "language": sample.get("language", "en"),
                "template_style": style_tuple[0],
                "decimal_sep": style_tuple[1],
                "date_format": style_tuple[2],
                "unit_system": style_tuple[3],
                "page_width": round(statistics.median(widths), 2),
                "page_height": round(statistics.median(heights), 2),
                "header_band_frac": 0.17,
                "footer_band_frac": 0.89,
                "median_box_height": round(statistics.median(box_heights), 2) if box_heights else 9.0,
                "median_line_spacing": round(statistics.median(line_spacings), 2) if line_spacings else 13.0,
                "x_column_anchors": _cluster_x_anchors(norm_lefts),
                "source_pages_profiled": len(pages),
                "page_archetypes": sorted(archetypes.values(), key=lambda a: (-a["page_count"], a["archetype"])),
            }
        )

    # Always include the 3 user-modeled multi-page heterogeneous profiles and EU decimal-comma profiles.
    always_include = {"apollo_multi_page", "agilus_srl_multi_page", "pharmeasy_thyrocare_multi_page"}
    for fb in DEFAULT_FALLBACK_PROFILES:
        if fb["lab_family"] not in seen_families and (fb["decimal_sep"] == "," or fb["lab_family"] in always_include):
            profiles.append(dict(fb))

    return profiles


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--pages",
        type=Path,
        nargs="+",
        default=[Path("data/real/scrubbed_pages.jsonl")],
    )
    parser.add_argument("--out", type=Path, default=Path("data/real/layout_profiles.json"))
    args = parser.parse_args()

    profiles = profile_real_pages(args.pages)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps({"profiles": profiles}, indent=2), encoding="utf-8")
    total_arch = sum(max(1, len(p.get("page_archetypes") or [])) for p in profiles)
    print(f"Wrote {len(profiles)} lab family profile(s) ({total_arch} page archetypes) -> {args.out}")


if __name__ == "__main__":
    main()
