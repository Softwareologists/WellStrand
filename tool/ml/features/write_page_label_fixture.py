"""Writes test/fixtures/page_label_features.json.

The fixture holds what `box_features.py` gives for one invented two-page
report. `test/features/parsing/page_labeler_test.dart` checks that the app
computes the same numbers. Run it again after a change to `box_features.py`:

    cd tool/ml && python -m features.write_page_label_fixture
"""
import json
from pathlib import Path

from features.box_features import (
    build_doc_repeat_index,
    extract_page_features,
    normalize_unit_token,
)

WIDTH, HEIGHT = 595.0, 842.0
KNOWN_UNITS = frozenset(
    normalize_unit_token(unit) for unit in ("mg/dL", "g/dL", "%", "10*3/uL")
)
PAGES = [
    [
        (20, {40: "Example Laboratory", 430: "Page 1 of 2"}),
        (60, {40: "COMPLETE BLOOD COUNT"}),
        (80, {40: "Test", 240: "Result", 320: "Unit", 400: "Reference Range"}),
        (100, {40: "Hemoglobin", 240: "13.9", 290: "H", 320: "g/dL", 400: "12.0 - 15.5"}),
        (109, {40: "(Cyanmethaemoglobin)"}),
        (122, {40: "Platelet Count", 240: "251", 320: "x10³/µL", 400: "150–450"}),
        (140, {40: "Glucose,", 86: "Fasting", 240: "≤5.0", 320: "mg/dL", 400: "<100"}),
        (160, {40: "Urine Protein", 240: "Not Detected", 400: "Negative"}),
        (182, {40: "Collected: 03/04/2026 08:15", 300: "ID 00421-7"}),
        (200, {40: "High values can follow a meal; repeat the test after 8 hours."}),
    ],
    [
        (20, {40: "Example Laboratory", 430: "Page 2 of 2"}),
        (60, {40: "Tested by:", 240: "A. Example, MD"}),
    ],
]


def page_of(number, lines):
    boxes = []
    for top, cells in lines:
        for start, text in cells.items():
            x = float(start)
            for word in text.split():
                boxes.append(
                    {
                        "text": word,
                        "left": x,
                        "top": float(top),
                        "right": x + 4.5 * len(word),
                        "bottom": top + 8.0,
                    }
                )
                x += 4.5 * (len(word) + 1)
    return {
        "doc_id": "example",
        "page_number": number,
        "width": WIDTH,
        "height": HEIGHT,
        "boxes": boxes,
    }


def main():
    pages = [page_of(i, lines) for i, lines in enumerate(PAGES, 1)]
    features = extract_page_features(
        pages[0],
        repeat_index=build_doc_repeat_index(pages),
        page_count=len(pages),
        unit_lexicon=KNOWN_UNITS,
    )
    fixture = {
        "knownUnits": sorted(KNOWN_UNITS),
        "pages": pages,
        "order": features["visual_order"].tolist(),
        "ngramIds": features["ngram_ids"].tolist(),
        "boxFeatures": [
            [round(float(v), 6) for v in row] for row in features["box_feats"]
        ],
        "coordinates": [
            [round(float(v), 6) for v in row] for row in features["coords"]
        ],
    }
    target = Path(__file__).parents[3] / "test/fixtures/page_label_features.json"
    rows = ",\n".join(
        f"{json.dumps(key)}: {json.dumps(value, ensure_ascii=False, separators=(',', ':'))}"
        for key, value in fixture.items()
    )
    target.write_text("{\n" + rows + "\n}\n", encoding="utf-8")


if __name__ == "__main__":
    main()
