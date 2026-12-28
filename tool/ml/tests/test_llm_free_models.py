"""Behavioral unit tests for LLM-free tagger features, model, decoder, and LOINC stack."""

from __future__ import annotations

import math
from pathlib import Path
from typing import Any

import numpy as np
import pytest

from decoding.box_decoder import (
    decode_page_observations,
    parse_numeric_value,
    parse_reference_range,
)
from features.box_features import (
    LINK_TYPES,
    MAX_NGRAMS_PER_BOX,
    NUM_BOX_FEATURES,
    NUM_HASH_BUCKETS,
    NUM_ROLES,
    ROLES,
    ROLE_TO_ID,
    build_doc_repeat_index,
    extract_page_features,
    hash_text_ngrams,
)
from loinc_model.index import (
    LoincInt8Index,
    quantize_int8_per_vector,
    save_int8_index,
)
from loinc_model.ranker import (
    RANKER_FEATURE_NAMES,
    build_candidate_feature_matrix,
)
from synth.content_sources import LoincEntry


def test_hash_text_ngrams_is_deterministic_and_bounded() -> None:
    a = hash_text_ngrams("Hemoglobin")
    b = hash_text_ngrams("  HEMOGLOBIN  ")
    c = hash_text_ngrams("")
    assert np.array_equal(a, b)
    assert a.shape == (MAX_NGRAMS_PER_BOX,)
    assert int(a[0]) >= 1
    assert int(a.max()) < NUM_HASH_BUCKETS
    assert np.all(c == 0)


def test_extract_page_features_cross_page_repetition_and_large_page() -> None:
    p1 = {
        "doc_id": "d1",
        "page_number": 1,
        "page_count": 2,
        "width": 600.0,
        "height": 800.0,
        "boxes": [
            {"id": 0, "text": "Confidential", "left": 20, "top": 760, "right": 90, "bottom": 772, "role": "footer", "row_id": None, "head_box_id": None, "link_type": None},
            {"id": 1, "text": "Hemoglobin", "left": 20, "top": 200, "right": 90, "bottom": 212, "role": "test_name", "row_id": "r0", "head_box_id": None, "link_type": None},
            {"id": 2, "text": "13.5", "left": 200, "top": 200, "right": 230, "bottom": 212, "role": "value", "row_id": "r0", "head_box_id": 1, "link_type": "cell_to_row"},
            {"id": 3, "text": "g/dL", "left": 260, "top": 200, "right": 290, "bottom": 212, "role": "unit", "row_id": "r0", "head_box_id": 1, "link_type": "cell_to_row"},
        ],
    }
    p2 = {
        "doc_id": "d1",
        "page_number": 2,
        "page_count": 2,
        "width": 600.0,
        "height": 800.0,
        "boxes": [
            {"id": 0, "text": "Confidential", "left": 20, "top": 760, "right": 90, "bottom": 772, "role": "footer", "row_id": None, "head_box_id": None, "link_type": None},
        ],
    }
    rep = build_doc_repeat_index([p1, p2])
    f1 = extract_page_features(p1, repeat_index=rep, page_count=2, include_labels=True)
    assert f1["box_feats"].shape == (4, NUM_BOX_FEATURES)
    assert f1["coords"].shape == (4, 4)
    # Visual reading order places top=200 boxes (Hemoglobin, 13.5, g/dL) at indices 0,1,2
    # and bottom footer ("Confidential", top=760) at index 3.
    order = f1["visual_order"].tolist()
    conf_pos = order.index(0)
    hemo_pos = order.index(1)
    val_pos = order.index(2)
    unit_pos = order.index(3)
    assert f1["box_feats"][conf_pos, 27] == 1.0
    assert f1["box_feats"][conf_pos, 28] == pytest.approx(1.0)
    assert f1["box_feats"][hemo_pos, 27] == 0.0
    # Unit lexicon flag (index 33) fires on g/dL.
    assert f1["box_feats"][unit_pos, 33] == 1.0
    # Labels map row anchor to root (0) and cells to visual anchor position + 1.
    assert int(f1["arc_heads"][hemo_pos]) == 0
    assert int(f1["arc_heads"][val_pos]) == hemo_pos + 1
    assert int(f1["link_type_ids"][val_pos]) == LINK_TYPES.index("cell_to_row")

    # Verify >512-box real-style page featurizes cleanly without truncation.
    big_boxes = [
        {
            "id": i,
            "text": f"tok{i}",
            "left": float((i % 8) * 65 + 10),
            "top": float((i // 8) * 8 + 10),
            "right": float((i % 8) * 65 + 55),
            "bottom": float((i // 8) * 8 + 16),
            "role": None,
            "row_id": None,
            "head_box_id": None,
            "link_type": None,
        }
        for i in range(870)
    ]
    big_page = {"doc_id": "big", "page_number": 1, "page_count": 1, "width": 600.0, "height": 900.0, "boxes": big_boxes}
    f_big = extract_page_features(big_page, include_labels=False)
    assert f_big["box_feats"].shape == (870, NUM_BOX_FEATURES)
    assert f_big["ngram_ids"].shape == (870, MAX_NGRAMS_PER_BOX)


def test_parsers_handle_real_lab_formats() -> None:
    assert parse_numeric_value("6,320") == pytest.approx(6320.0)
    assert parse_numeric_value("13,4") == pytest.approx(13.4)
    assert parse_numeric_value("<0.5") == pytest.approx(0.5)
    assert parse_numeric_value("2-4 /hpf") is None

    lo, hi, ok = parse_reference_range("13.0 - 17.0")
    assert (lo, hi, ok) == (13.0, 17.0, True)

    lo, hi, ok = parse_reference_range("Below 5.7% : Normal\n5.7 - 6.4% : Prediabetes\n>= 6.5% : Diabetes")
    assert (lo, hi, ok) == (None, 5.7, True)

    lo, hi, ok = parse_reference_range("<50 yr : Male: 0-15 mm/hr")
    assert (lo, hi, ok) == (0.0, 15.0, True)

    lo, hi, ok = parse_reference_range("Negative")
    assert ok is True


def test_box_decoder_handles_multiline_ref_and_negative_pages() -> None:
    boxes = [
        {"id": 0, "text": "METABOLIC", "left": 20, "top": 100, "right": 90, "bottom": 110},
        {"id": 1, "text": "HbA1c", "left": 20, "top": 130, "right": 60, "bottom": 140},
        {"id": 2, "text": "5.5", "left": 180, "top": 130, "right": 200, "bottom": 140},
        {"id": 3, "text": "%", "left": 220, "top": 130, "right": 230, "bottom": 140},
        {"id": 4, "text": "Below", "left": 260, "top": 130, "right": 290, "bottom": 140},
        {"id": 5, "text": "5.7%", "left": 295, "top": 130, "right": 320, "bottom": 140},
        {"id": 6, "text": ":", "left": 322, "top": 130, "right": 325, "bottom": 140},
        {"id": 7, "text": "Normal", "left": 328, "top": 130, "right": 365, "bottom": 140},
        {"id": 8, "text": "5.7-6.4%", "left": 260, "top": 144, "right": 310, "bottom": 154},
        {"id": 9, "text": "Prediabetes", "left": 315, "top": 144, "right": 370, "bottom": 154},
        {"id": 10, "text": "Page", "left": 20, "top": 780, "right": 45, "bottom": 790},
    ]
    n = len(boxes)
    role_logits = np.full((n, NUM_ROLES), -5.0, dtype=np.float32)
    arc_logits = np.full((n, n + 1), -5.0, dtype=np.float32)
    link_logits = np.full((n, len(LINK_TYPES)), -5.0, dtype=np.float32)

    roles_map = {
        0: "section",
        1: "test_name",
        2: "value",
        3: "unit",
        4: "ref_condition",
        5: "ref_condition",
        6: "ref_condition",
        7: "ref_condition",
        8: "ref_range_cont",
        9: "ref_range_cont",
        10: "footer",
    }
    for i, rname in roles_map.items():
        role_logits[i, ROLE_TO_ID[rname]] = 5.0

    # Section & footer -> root (0). Anchor 1 -> section 0 (index 1). Cells -> anchor 1 (index 2).
    arc_logits[0, 0] = 5.0
    arc_logits[10, 0] = 5.0
    arc_logits[1, 1] = 5.0
    link_logits[1, LINK_TYPES.index("row_to_section")] = 5.0
    for cell_i in (2, 3, 4, 5, 6, 7, 8, 9):
        arc_logits[cell_i, 2] = 5.0
        link_logits[cell_i, LINK_TYPES.index("cell_to_row")] = 5.0

    page = {"page_number": 1, "boxes": boxes}
    obs, last_sec, p_conf = decode_page_observations(page, role_logits, arc_logits, link_logits)
    assert len(obs) == 1
    assert last_sec == "METABOLIC"
    assert obs[0]["name"] == "HbA1c"
    assert obs[0]["value"] == pytest.approx(5.5)
    assert obs[0]["unit"] == "%"
    assert obs[0]["ref_high"] == pytest.approx(5.7)
    assert obs[0]["ref_low"] is None
    assert obs[0]["section"] == "METABOLIC"
    assert obs[0]["needs_review"] is False
    assert p_conf > 0.9

    # Negative page (only footer/header) emits zero observations.
    neg_role = np.full((1, NUM_ROLES), -5.0, dtype=np.float32)
    neg_role[0, ROLE_TO_ID["footer"]] = 5.0
    neg_arc = np.full((1, 2), -5.0, dtype=np.float32)
    neg_arc[0, 0] = 5.0
    neg_link = np.zeros((1, len(LINK_TYPES)), dtype=np.float32)
    neg_obs, _, _ = decode_page_observations({"page_number": 2, "boxes": [boxes[10]]}, neg_role, neg_arc, neg_link)
    assert neg_obs == []


def test_loinc_int8_index_quantization_and_ranker_features(tmp_path: Path) -> None:
    rng = np.random.default_rng(7)
    entries = [
        LoincEntry(
            code="718-7",
            component="Hemoglobin",
            system="Bld",
            scale_type="Qn",
            loinc_class="HEM/BC",
            short_name="Hgb Bld-mCnc",
            long_common_name="Hemoglobin [Mass/volume] in Blood",
            related_names=("Hb", "Haemoglobin"),
            example_ucum_units=("g/dL",),
            common_test_rank=10,
        ),
        LoincEntry(
            code="2345-7",
            component="Glucose",
            system="Ser/Plas",
            scale_type="Qn",
            loinc_class="CHEM",
            short_name="Glucose SerPl-mCnc",
            long_common_name="Glucose [Mass/volume] in Serum or Plasma",
            related_names=("Blood sugar", "FBS"),
            example_ucum_units=("mg/dL",),
            common_test_rank=15,
        ),
        LoincEntry(
            code="2350-7",
            component="Glucose",
            system="Urine",
            scale_type="Qn",
            loinc_class="UA",
            short_name="Glucose Ur-mCnc",
            long_common_name="Glucose [Mass/volume] in Urine",
            related_names=("Urine sugar",),
            example_ucum_units=("mg/dL",),
            common_test_rank=80,
        ),
    ]
    vecs = rng.standard_normal((3, 256)).astype(np.float32)
    vecs /= np.linalg.norm(vecs, axis=1, keepdims=True)
    stats = save_int8_index(tmp_path, entries, vecs, dim=256)
    assert stats["vectors_bytes"] == 3 * 256

    index = LoincInt8Index(tmp_path)
    idx, sims = index.search_vectors(vecs[0], top_k=3)
    assert int(idx[0]) == 0
    assert float(sims[0]) > 0.99

    mat = build_candidate_feature_matrix(
        "Hemoglobin",
        "g/dL",
        "CBC",
        "blood",
        False,
        [0, 1, 2],
        {0: 0.95, 1: 0.4, 2: 0.3},
        index.records,
    )
    assert mat.shape == (3, len(RANKER_FEATURE_NAMES))
    # Row 0 (Hemoglobin blood g/dL) matches exact_comp, unit_exact, specimen, section_class, and scale.
    assert mat[0, RANKER_FEATURE_NAMES.index("exact_comp_match")] == 1.0
    assert mat[0, RANKER_FEATURE_NAMES.index("unit_exact_hit")] == 1.0
    assert mat[0, RANKER_FEATURE_NAMES.index("specimen_match")] == 1.0
    assert mat[0, RANKER_FEATURE_NAMES.index("section_class_hit")] == 1.0
    assert mat[2, RANKER_FEATURE_NAMES.index("specimen_mismatch")] == 1.0


def test_extract_page_features_is_invariant_to_pdfium_stream_order() -> None:
    boxes = [
        {"id": 0, "text": "Hemoglobin", "left": 20, "top": 100, "right": 90, "bottom": 112, "role": "test_name", "row_id": "r0", "head_box_id": None, "link_type": None},
        {"id": 1, "text": "13.5", "left": 180, "top": 100, "right": 205, "bottom": 112, "role": "value", "row_id": "r0", "head_box_id": 0, "link_type": "cell_to_row"},
        {"id": 2, "text": "g/dL", "left": 230, "top": 100, "right": 260, "bottom": 112, "role": "unit", "row_id": "r0", "head_box_id": 0, "link_type": "cell_to_row"},
        {"id": 3, "text": "Glucose", "left": 20, "top": 130, "right": 75, "bottom": 142, "role": "test_name", "row_id": "r1", "head_box_id": None, "link_type": None},
        {"id": 4, "text": "92", "left": 180, "top": 130, "right": 200, "bottom": 142, "role": "value", "row_id": "r1", "head_box_id": 3, "link_type": "cell_to_row"},
    ]
    shuffled = [boxes[4], boxes[2], boxes[3], boxes[0], boxes[1]]
    p_clean = {"doc_id": "o1", "page_number": 1, "page_count": 1, "width": 600.0, "height": 800.0, "boxes": boxes}
    p_shuf = {"doc_id": "o1", "page_number": 1, "page_count": 1, "width": 600.0, "height": 800.0, "boxes": shuffled}
    fc = extract_page_features(p_clean, include_labels=True)
    fs = extract_page_features(p_shuf, include_labels=True)
    assert np.allclose(fc["box_feats"], fs["box_feats"])
    assert np.array_equal(fc["ngram_ids"], fs["ngram_ids"])
    assert np.array_equal(fc["arc_heads"], fs["arc_heads"])
    assert np.array_equal(fc["role_ids"], fs["role_ids"])


def test_box_decoder_unit_cleanup_and_multipage_boilerplate_rejection() -> None:
    boxes = [
        {"id": 0, "text": "BENGALURU", "left": 20, "top": 760, "right": 80, "bottom": 772},
        {"id": 1, "text": "999999", "left": 90, "top": 760, "right": 130, "bottom": 772},
        {"id": 2, "text": "AST", "left": 20, "top": 200, "right": 50, "bottom": 212},
        {"id": 3, "text": "28", "left": 180, "top": 200, "right": 200, "bottom": 212},
        {"id": 4, "text": "OR", "left": 215, "top": 200, "right": 235, "bottom": 212},
        {"id": 5, "text": "U/L", "left": 240, "top": 200, "right": 265, "bottom": 212},
    ]
    n = len(boxes)
    rl = np.full((n, NUM_ROLES), -5.0, dtype=np.float32)
    al = np.full((n, n + 1), -5.0, dtype=np.float32)
    ll = np.full((n, len(LINK_TYPES)), -5.0, dtype=np.float32)

    rl[0, ROLE_TO_ID["test_name"]] = 5.0
    rl[1, ROLE_TO_ID["value"]] = 5.0
    rl[2, ROLE_TO_ID["test_name"]] = 5.0
    rl[3, ROLE_TO_ID["value"]] = 5.0
    rl[4, ROLE_TO_ID["unit"]] = 5.0
    rl[5, ROLE_TO_ID["unit"]] = 5.0
    al[0, 0] = 5.0
    al[1, 1] = 5.0
    ll[1, LINK_TYPES.index("cell_to_row")] = 5.0
    al[2, 0] = 5.0
    for ci in (3, 4, 5):
        al[ci, 3] = 5.0
        ll[ci, LINK_TYPES.index("cell_to_row")] = 5.0

    repeat_fracs = np.array([0.30, 0.30, 0.0, 0.0, 0.0, 0.0], dtype=np.float32)
    obs, _, _ = decode_page_observations(
        {"page_number": 1, "width": 600.0, "height": 800.0, "boxes": boxes},
        rl,
        al,
        ll,
        repeat_fracs=repeat_fracs,
        page_count=10,
    )
    assert len(obs) == 1
    assert obs[0]["name"] == "AST"
    assert obs[0]["unit"] == "U/L"

    lo, hi, ok = parse_reference_range("< OR = 50")
    assert (lo, hi, ok) == (None, 50.0, True)


def test_tier1_model_forward_handles_870_boxes() -> None:
    torch = pytest.importorskip("torch")
    from models.tier1_tagger import Tier1BoxTaggerLinker, count_parameters

    model = Tier1BoxTaggerLinker()
    n_params = count_parameters(model)
    assert 1_500_000 <= n_params <= 5_000_000

    ng = torch.randint(0, 1000, (1, 870, MAX_NGRAMS_PER_BOX))
    bf = torch.randn(1, 870, NUM_BOX_FEATURES)
    co = torch.rand(1, 870, 4)
    mk = torch.ones(1, 870, dtype=torch.bool)
    r, a, l = model(ng, bf, co, mk)
    assert r.shape == (1, 870, len(ROLES))
    assert a.shape == (1, 870, 871)
    assert l.shape == (1, 870, len(LINK_TYPES))


def test_repeat_index_preserves_exact_digits_for_pincodes_without_colliding_results() -> None:
    pages = []
    for pnum in range(1, 6):
        pages.append(
            {
                "doc_id": "ag",
                "page_number": pnum,
                "page_count": 5,
                "width": 600.0,
                "height": 800.0,
                "boxes": [
                    {"id": 0, "text": "BENGALURU", "left": 20, "top": 135, "right": 80, "bottom": 145},
                    {"id": 1, "text": "999999", "left": 90, "top": 135, "right": 130, "bottom": 145},
                    {"id": 2, "text": f"{10 + pnum}.5", "left": 200, "top": 250, "right": 230, "bottom": 260},
                ],
            }
        )
    rep = build_doc_repeat_index(pages)
    f1 = extract_page_features(pages[0], repeat_index=rep, page_count=5, include_labels=False)
    order = f1["visual_order"].tolist()
    assert f1["box_feats"][order.index(0), 28] == pytest.approx(1.0)
    assert f1["box_feats"][order.index(1), 28] == pytest.approx(1.0)
    assert f1["box_feats"][order.index(2), 28] == pytest.approx(0.2)

    # Decode suppresses repeated pincode row using the computed repeat_fracs.
    n = 3
    rl = np.full((n, NUM_ROLES), -5.0, dtype=np.float32)
    al = np.full((n, n + 1), -5.0, dtype=np.float32)
    ll = np.full((n, len(LINK_TYPES)), -5.0, dtype=np.float32)
    rl[0, ROLE_TO_ID["test_name"]] = 5.0
    rl[1, ROLE_TO_ID["value"]] = 5.0
    rl[2, ROLE_TO_ID["noise"]] = 5.0
    al[0, 0] = 5.0
    al[1, 1] = 5.0
    ll[1, LINK_TYPES.index("cell_to_row")] = 5.0
    al[2, 0] = 5.0
    ordered_page = {**pages[0], "boxes": [pages[0]["boxes"][i] for i in order]}
    obs, _, _ = decode_page_observations(
        ordered_page,
        rl,
        al,
        ll,
        repeat_fracs=f1["box_feats"][:, 28],
        page_count=5,
    )
    assert obs == []


def test_parse_reference_range_pharmeasy_multiline_formats() -> None:
    assert parse_reference_range("Below 5.7% : Normal\n5.7% - 6.4% : Prediabetic") == (None, 5.7, True)
    assert parse_reference_range(
        "Deficiency : <=20 ng/ml || Insufficiency : 21-29 ng/ml\nSufficiency : >= 30 ng/ml"
    ) == (30.0, None, True)
    assert parse_reference_range("< 1.00 - Low Risk\n1.00 - 3.00 - Average Risk") == (None, 1.0, True)
    assert parse_reference_range("> = 90 : Normal\n60 - 89 : Mild Decrease") == (90.0, None, True)
    assert parse_reference_range("Normal 70 to 100 mg/dl\nPrediabetes 100 mg/dl to 125 mg/dl") == (70.0, 100.0, True)


def test_box_decoder_rejects_interpretation_tier_row_and_keeps_below_row_ref() -> None:
    boxes = [
        {"id": 0, "text": "PRE-DIABETIC", "left": 20, "top": 120, "right": 90, "bottom": 130},
        {"id": 1, "text": "100-125", "left": 180, "top": 120, "right": 220, "bottom": 130},
        {"id": 2, "text": "mg/dl", "left": 240, "top": 120, "right": 270, "bottom": 130},
        {"id": 3, "text": "HbA1c", "left": 20, "top": 200, "right": 60, "bottom": 210},
        {"id": 4, "text": "5.5", "left": 180, "top": 200, "right": 200, "bottom": 210},
        {"id": 5, "text": "%", "left": 240, "top": 200, "right": 250, "bottom": 210},
        {"id": 6, "text": "Below 5.7% : Normal", "left": 20, "top": 350, "right": 140, "bottom": 360},
    ]
    n = len(boxes)
    rl = np.full((n, NUM_ROLES), -5.0, dtype=np.float32)
    al = np.full((n, n + 1), -5.0, dtype=np.float32)
    ll = np.full((n, len(LINK_TYPES)), -5.0, dtype=np.float32)

    rl[0, ROLE_TO_ID["test_name"]] = 5.0
    rl[1, ROLE_TO_ID["text_value"]] = 5.0
    rl[2, ROLE_TO_ID["unit"]] = 5.0
    al[0, 0] = 5.0
    al[1, 1] = 5.0
    al[2, 1] = 5.0
    ll[1, LINK_TYPES.index("cell_to_row")] = 5.0
    ll[2, LINK_TYPES.index("cell_to_row")] = 5.0

    rl[3, ROLE_TO_ID["test_name"]] = 5.0
    rl[4, ROLE_TO_ID["value"]] = 5.0
    rl[5, ROLE_TO_ID["unit"]] = 5.0
    rl[6, ROLE_TO_ID["ref_range"]] = 5.0
    al[3, 0] = 5.0
    for ci in (4, 5, 6):
        al[ci, 4] = 5.0
        ll[ci, LINK_TYPES.index("cell_to_row")] = 5.0

    obs, _, _ = decode_page_observations({"page_number": 1, "width": 600.0, "height": 800.0, "boxes": boxes}, rl, al, ll)
    assert len(obs) == 1
    assert obs[0]["name"] == "HbA1c"
    assert obs[0]["ref_high"] == pytest.approx(5.7)
