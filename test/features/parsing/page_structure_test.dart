import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/patient_demographics.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/import/domain/section_annotator.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/heuristic_report_extractor.dart';
import 'package:phr/features/parsing/domain/layout_fingerprinter.dart';
import 'package:phr/features/parsing/domain/layout_template_learner.dart';
import 'package:phr/features/parsing/domain/learned_template_extractor.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/parsing/domain/parsing_pipeline.dart';

import '../../support/in_memory_layout_templates.dart';

void main() {
  test('a wrapped test name is not read as a section heading', () async {
    final pages = [
      _page([
        _line(40, {40: 'Test', 260: 'Result', 330: 'Unit', 400: 'Range'}),
        _line(60, {
          40: 'GLYCATED HEMOGLOBIN',
          260: '5.4',
          330: '%',
          400: '4.0 - 5.6',
        }),
        _line(69, {40: '(HBA1C)'}),
        _line(90, {
          40: 'PEROXIDASE ANTIBODIES,',
          260: '12',
          330: 'IU/mL',
          400: '0 - 34',
        }),
        _line(99, {40: 'THYROID'}),
        _line(120, {40: 'FERRITIN', 260: '61', 330: 'ng/mL', 400: '30 - 400'}),
        _line(140, {
          40: 'CALCIUM',
          260: '9.4',
          330: 'mg/dL',
          400: '8.6 - 10.2',
        }),
      ]),
    ];
    final draft = annotateSections(await _readDraft(pages), _document(pages));

    expect(draft.observations.map(_describe), [
      'GLYCATED HEMOGLOBIN (HBA1C) | 5.4 | % | 4.0-5.6',
      'PEROXIDASE ANTIBODIES, THYROID | 12.0 | IU/mL | 0.0-34.0',
      'FERRITIN | 61.0 | ng/mL | 30.0-400.0',
      'CALCIUM | 9.4 | mg/dL | 8.6-10.2',
    ]);
    expect(
      draft.observations.map((row) => row.sectionHeading),
      everyElement(isNull),
    );
  });

  test(
    'two tables printed side by side are read one after the other',
    () async {
      final rows = await _read([
        _page([
          _line(40, {
            30: 'Test',
            120: 'Result',
            165: 'Unit',
            210: 'Range',
            320: 'Test',
            410: 'Result',
            455: 'Unit',
            500: 'Range',
          }),
          _line(60, {
            30: 'Sodium',
            120: '141',
            165: 'mmol/L',
            210: '135 - 145',
            320: 'Calcium',
            410: '9.4',
            455: 'mg/dL',
            500: '8.6 - 10.2',
          }),
          _line(80, {
            30: 'Potassium',
            120: '4.3',
            165: 'mmol/L',
            210: '3.5 - 5.1',
            320: 'Albumin',
            410: '4.1',
            455: 'g/dL',
            500: '3.5 - 5.0',
          }),
        ]),
      ]);

      expect(rows.map(_describe), [
        'Sodium | 141.0 | mmol/L | 135.0-145.0',
        'Potassium | 4.3 | mmol/L | 3.5-5.1',
        'Calcium | 9.4 | mg/dL | 8.6-10.2',
        'Albumin | 4.1 | g/dL | 3.5-5.0',
      ]);
    },
  );

  test(
    'a table without headers is read past its row numbers and with units last',
    () async {
      final rows = await _read([
        _page([
          _line(40, {
            30: '1',
            60: 'Sodium',
            220: '135 - 145',
            330: '141',
            420: 'mmol/L',
          }),
          _line(60, {
            30: '2',
            60: 'Calcium',
            220: '8.6 - 10.2',
            330: '9.4',
            420: 'mg/dL',
          }),
          _line(80, {
            30: '3',
            60: 'Albumin',
            220: '3.5 - 5.0',
            330: '4.1',
            420: 'g/dL',
          }),
        ]),
      ]);

      expect(rows.map(_describe), [
        'Sodium | 141.0 | mmol/L | 135.0-145.0',
        'Calcium | 9.4 | mg/dL | 8.6-10.2',
        'Albumin | 4.1 | g/dL | 3.5-5.0',
      ]);
    },
  );

  test(
    'the previous result and an unfamiliar column are not read as the result',
    () async {
      final rows = await _read([
        _page([
          _line(40, {
            30: 'Analyte',
            170: 'Previous',
            240: 'Station',
            310: 'Result',
            380: 'Unit',
            450: 'Range',
          }),
          _line(60, {
            30: 'Ferritin',
            170: '88',
            240: '12',
            310: '61',
            380: 'ng/mL',
            450: '30 - 400',
          }),
          _line(80, {
            30: 'Calcium',
            170: '9.1',
            240: '14',
            310: '9.4',
            380: 'mg/dL',
            450: '8.6 - 10.2',
          }),
        ]),
      ]);

      expect(rows.map(_describe), [
        'Ferritin | 61.0 | ng/mL | 30.0-400.0',
        'Calcium | 9.4 | mg/dL | 8.6-10.2',
      ]);
    },
  );

  test('a page measured from the bottom gives the same rows', () async {
    final lines = [
      _line(40, {40: 'Analyte', 260: 'Result', 330: 'Unit', 400: 'Range'}),
      _line(60, {
        40: 'Vitamin B12',
        260: '412',
        330: 'pg/mL',
        400: '200 - 900',
      }),
      _line(70, {40: 'Level'}),
      _line(90, {40: 'Ferritin', 260: '61', 330: 'ng/mL', 400: '30 - 400'}),
    ];
    final flipped = [
      for (final line in lines)
        [
          for (final word in line)
            PdfTextBlock(
              text: word.text,
              left: word.left,
              top: _pageHeight - word.top,
              right: word.right,
              bottom: _pageHeight - word.bottom,
            ),
        ],
    ];

    final rows = await _read([_page(flipped)]);

    expect(rows.map(_describe), [
      'Vitamin B12 Level | 412.0 | pg/mL | 200.0-900.0',
      'Ferritin | 61.0 | ng/mL | 30.0-400.0',
    ]);
  });

  test('a negative result printed on two lines keeps its negation', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Test', 260: 'Result', 400: 'Range'}),
        _line(60, {40: 'Ketones', 260: 'Negative', 400: 'Negative'}),
        _line(90, {40: 'Surface Antigen', 260: 'Not'}),
        _line(99, {40: '(HBsAg)', 260: 'Detected'}),
        _line(120, {40: 'Viral Load', 260: 'Not'}),
        _line(129, {260: 'Detected'}),
        _line(150, {40: 'Nitrite', 260: 'Negative', 400: 'Negative'}),
      ]),
    ]);

    expect(
      {for (final row in rows) row.rawLabel: row.textValue},
      {
        'Ketones': 'Negative',
        'Surface Antigen (HBsAg)': 'Not Detected',
        'Viral Load': 'Not Detected',
        'Nitrite': 'Negative',
      },
    );
  });

  test(
    'a word among the ranges of a table without headers is the expected result',
    () async {
      final rows = await _read([
        _page([
          _line(60, {
            40: 'Ketones',
            200: 'Dipstick',
            300: '4.0',
            420: 'Absent',
          }),
          _line(80, {
            40: 'Specific Gravity',
            200: 'Dipstick',
            300: '1.015',
            420: '1.005 - 1.030',
          }),
          _line(100, {
            40: 'Yeast',
            200: 'Microscopy',
            300: 'Seen',
            420: 'NOT DETECTED',
          }),
        ]),
      ]);

      expect(
        {for (final row in rows) row.rawLabel: row.rawReferenceText},
        {
          'Ketones': 'Absent',
          'Specific Gravity': '1.005 - 1.030',
          'Yeast': 'NOT DETECTED',
        },
      );
    },
  );

  test('a range with a column for each band is read by its titles', () async {
    final sameLine = await _read([
      _page([
        _line(40, {40: 'Test Name', 200: 'Result', 280: 'Reference Range'}),
        _line(54, {280: 'Optimal', 340: 'Moderate', 400: 'High', 460: 'Units'}),
        _line(80, {
          40: 'Apolipoprotein B',
          200: '96',
          280: '<80',
          340: '80-120',
          400: '>120',
          460: 'mg/dL (calc)',
        }),
        _line(100, {
          40: 'HDL Cholesterol',
          200: '52',
          280: '>=45',
          340: 'N/A',
          400: '<45',
          460: 'mg/dL',
        }),
      ]),
    ]);
    final lineBelow = await _read([
      _page([
        _line(40, {
          40: 'Test Name',
          160: 'Optimal',
          220: 'Borderline',
          280: 'High Risk',
          350: 'Notes',
        }),
        _line(60, {40: 'Ferritin', 222: '310'}),
        _line(72, {160: '<300', 220: '300-400', 280: '>400', 302: 'ng/mL'}),
        _line(90, {40: 'Adiponectin', 282: '7.5'}),
        _line(102, {160: '>13', 220: '9-13', 280: '<9', 302: 'ug/mL'}),
      ]),
    ]);

    expect(sameLine.map(_describe), [
      'Apolipoprotein B | 96.0 | mg/dL | null-80.0',
      'HDL Cholesterol | 52.0 | mg/dL | 45.0-null',
    ]);
    expect(lineBelow.map(_describe), [
      'Ferritin | 310.0 | ng/mL | null-300.0',
      'Adiponectin | 7.5 | ug/mL | 13.0-null',
    ]);
  });

  test('a name that starts above its row is joined to it', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Test', 260: 'Result', 330: 'Unit', 400: 'Range'}),
        _line(60, {40: 'Ferritin', 260: '61', 330: 'ng/mL', 400: '30 - 400'}),
        _line(84, {40: 'Calcium', 260: '9.4', 330: 'mg/dL', 400: '8.6 - 10.2'}),
        _line(108, {40: 'Mean Cell Haemoglobin', 400: '<320 Low'}),
        _line(119, {
          40: 'Concentration (MCHC)',
          260: '326',
          330: 'g/L',
          400: '320 - 360',
        }),
        _line(143, {40: 'Sodium', 260: '141', 330: 'mmol/L', 400: '135 - 145'}),
      ]),
    ]);

    expect(rows.map((row) => row.rawLabel), [
      'Ferritin',
      'Calcium',
      'Mean Cell Haemoglobin Concentration (MCHC)',
      'Sodium',
    ]);
  });

  test('a note under a result is not read as another result', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Dopamine', 260: '86', 300: 'pmol/L', 360: '0 - 240'}),
        _line(56, {260: 'Seated (15 min) less than 240 pmol/L'}),
        _line(66, {260: 'Supine (30 min) up', 340: '240', 380: 'pmol/L'}),
        _line(90, {
          40: 'Epinephrine',
          260: '93',
          300: 'pmol/L',
          360: '0 - 330',
        }),
      ]),
    ]);

    expect(rows.map((row) => row.rawLabel), ['Dopamine', 'Epinephrine']);
  });

  test('a number drawn in two pieces is one result', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Test', 260: 'Result', 330: 'Unit', 400: 'Range'}),
        [
          ..._line(60, {40: 'MCHC', 260: '3', 330: '%', 400: '31.5 - 34.5'}),
          ..._line(60, {264.5: '5.7'}),
        ],
        _line(80, {40: 'Hematocrit', 260: '42', 330: '%', 400: '40 - 50'}),
      ]),
    ]);

    expect(rows.map((row) => row.numericValue), [35.7, 42.0]);
  });

  test('a page with one result is read', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Ferritin', 200: '61', 260: 'ng/mL', 330: '30 - 400'}),
      ]),
    ]);

    expect(rows.map(_describe), ['Ferritin | 61.0 | ng/mL | 30.0-400.0']);
  });

  test('limits printed in a Low and a High column are never results', () async {
    const rows = {
      'Sodium': ('141', '135', '145', 'mmol/L'),
      'Potassium': ('', '3.5', '5.1', 'mmol/L'),
      'Calcium': ('9.4', '8.6', '10.2', 'mg/dL'),
    };
    final pages = [
      _page([
        _line(40, {
          40: 'Test',
          160: 'Low',
          210: 'High',
          270: 'Result',
          340: 'Unit',
        }),
        for (final (i, MapEntry(key: name, value: row)) in rows.entries.indexed)
          _line(60 + 20.0 * i, {
            40: name,
            160: row.$2,
            210: row.$3,
            270: row.$1,
            340: row.$4,
          }),
      ]),
      _page([
        _line(40, {40: 'Test', 160: 'Result', 270: 'Reference Range'}),
        _line(52, {270: 'Lower Limit', 340: 'Upper Limit'}),
        for (final (i, MapEntry(key: name, value: row)) in rows.entries.indexed)
          _line(70 + 20.0 * i, {
            40: name,
            160: row.$1,
            200: row.$4,
            270: row.$2,
            340: row.$3,
          }),
      ], number: 2),
    ];

    for (final page in pages) {
      expect((await _read([page])).map(_describe), [
        'Sodium | 141.0 | mmol/L | 135.0-145.0',
        'Calcium | 9.4 | mg/dL | 8.6-10.2',
      ]);
    }
  });

  test('an abnormal band is never read as the normal range', () async {
    final besideRange = await _read([
      _page([
        _line(40, {
          40: 'Test',
          160: 'Result',
          200: 'Units',
          260: 'Reference Range',
          340: 'Borderline',
          410: 'High',
        }),
        _line(60, {
          40: 'Cholesterol',
          160: '210',
          200: 'mg/dL',
          260: '<200',
          340: '200-239',
          410: '>239',
        }),
      ]),
    ]);
    final unreadable = await _read([
      _page([
        _line(40, {
          40: 'Test',
          200: 'Result',
          260: 'Units',
          310: 'Optimal',
          370: 'Borderline',
          430: 'High Risk',
        }),
        _line(60, {
          40: 'HDL Cholesterol',
          200: '44',
          260: 'mg/dL',
          310: 'M >=40',
          370: '35-39',
          430: '<35',
        }),
        _line(80, {
          40: 'LDL Cholesterol',
          200: '110',
          260: 'mg/dL',
          310: 'See note',
          370: '100-159',
          430: '>159',
        }),
      ]),
    ]);

    expect(besideRange.map(_describe), [
      'Cholesterol | 210.0 | mg/dL | null-200.0',
    ]);
    expect(unreadable.map(_describe), [
      'HDL Cholesterol | 44.0 | mg/dL | 40.0-null',
      'LDL Cholesterol | 110.0 | mg/dL | null-null',
    ]);
  });

  test('bands belong to the nearest row that prints none', () async {
    final rows = await _read([
      _page([
        _line(40, {
          40: 'Test Name',
          160: 'Optimal',
          220: 'Borderline',
          280: 'High Risk',
        }),
        _line(60, {160: '<300', 220: '300-400', 280: '>400', 302: 'ng/mL'}),
        _line(70, {40: 'Ferritin', 222: '310'}),
        _line(90, {160: '<100', 220: '100-125', 280: '>125', 302: 'mg/dL'}),
        _line(100, {40: 'Glucose', 162: '85'}),
      ]),
      _page([
        _line(40, {
          40: 'Test Name',
          160: 'Optimal',
          220: 'Borderline',
          280: 'High Risk',
        }),
        _line(60, {40: 'Ferritin', 222: '310'}),
        _line(72, {160: '<300', 220: '300-400', 280: '>400'}),
        _line(84, {40: 'INR'}),
        _line(100, {40: 'hs-CRP', 162: '<0.3'}),
        _line(112, {160: '<1.0', 220: '1.0-3.0', 280: '>3.0', 302: 'mg/L'}),
      ], number: 2),
    ]);

    expect(rows.map(_describe), [
      'Ferritin | 310.0 | ng/mL | null-300.0',
      'Glucose | 85.0 | mg/dL | null-100.0',
      'Ferritin | 310.0 | null | null-300.0',
      'hs-CRP | 0.3 | mg/L | null-1.0',
    ]);
  });

  test('a row with two different ranges asks which one applies', () async {
    final rows = await _read([
      _page([
        _line(40, {
          40: 'Test',
          160: 'Result',
          210: 'Units',
          270: 'Luteal Range',
          350: 'Postmenopausal Range',
        }),
        _line(60, {
          40: 'Progesterone',
          160: '4.2',
          210: 'ng/mL',
          270: '1.8 - 23.9',
          350: '0.1 - 0.9',
        }),
        _line(80, {
          40: 'Ferritin',
          160: '61',
          210: 'ng/mL',
          270: '30 - 400',
          350: '30 - 400',
        }),
      ]),
    ]);

    expect(rows.map((row) => row.needsReview), [true, false]);
  });

  test('a digit in a test name is not its result', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Test', 200: 'Result', 330: 'Range'}),
        _line(60, {40: 'HIV 1 Antibody', 200: 'Negative', 330: 'Negative'}),
        _line(80, {40: 'HSV 2 IgG', 200: 'Positive', 330: 'Negative'}),
        _line(100, {
          40: 'Influenza Type 1',
          200: 'Not Detected',
          330: 'Not Detected',
        }),
      ]),
    ]);

    expect(rows.map((row) => (row.rawLabel, row.textValue)), [
      ('HIV 1 Antibody', 'Negative'),
      ('HSV 2 IgG', 'Positive'),
      ('Influenza Type 1', 'Not Detected'),
    ]);
  });

  test('marks printed beside a result do not change it or its range', () async {
    final rows = await _read([
      _page([
        _line(40, {
          40: 'Test',
          160: 'Result',
          190: 'Flag',
          214: 'Units',
          270: 'Range',
          330: 'Lab',
        }),
        _line(60, {
          40: 'Sodium',
          160: '141',
          186: '-',
          214: 'mmol/L',
          270: '135 - 145',
          311: '01',
        }),
        [
          ..._line(80, {
            40: 'Glucose',
            160: '185',
            186: 'H',
            214: 'mg/dL',
            270: '70 - 99',
            303: '01',
          }),
          ..._line(80, {160.4: '185'}),
        ],
      ]),
      _page([
        _line(40, {40: 'Ferritin', 176: '61', 218: '58', 260: 'ng/mL'}),
        _line(60, {
          40: 'Estimated Average Glucose Level',
          170: '117',
          218: '110',
          260: 'mg/dL',
        }),
        _line(80, {40: 'Calcium', 170: '9.4', 218: '9.1', 260: 'mg/dL'}),
      ], number: 2),
    ]);

    expect(rows.map(_describe), [
      'Sodium | 141.0 | mmol/L | 135.0-145.0',
      'Glucose | 185.0 | mg/dL | 70.0-99.0',
      'Ferritin | 61.0 | ng/mL | null-null',
      'Estimated Average Glucose Level | 117.0 | mg/dL | null-null',
      'Calcium | 9.4 | mg/dL | null-null',
    ]);
  });

  test('a range printed around its row does not go to the row above', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Test', 200: 'Result', 260: 'Units', 330: 'Range'}),
        _line(60, {40: 'Calcium', 200: '9.4', 260: 'mg/dL', 330: '8.6 - 10.2'}),
        _line(80, {40: 'Insulin', 200: '4.2', 260: 'uIU/mL'}),
        _line(100, {330: 'Male: 30 - 400'}),
        _line(110, {40: 'Ferritin', 200: '61', 260: 'ng/mL'}),
        _line(120, {330: 'Female: 13 - 150'}),
        _line(140, {40: 'Sodium', 200: '141', 260: 'mmol/L', 330: '135 - 145'}),
      ]),
    ], patient: const PatientDemographics(sex: PatientSex.male, ageYears: 40));

    expect(rows.map(_describe), [
      'Calcium | 9.4 | mg/dL | 8.6-10.2',
      'Insulin | 4.2 | uIU/mL | null-null',
      'Ferritin | 61.0 | ng/mL | 30.0-400.0',
      'Sodium | 141.0 | mmol/L | 135.0-145.0',
    ]);
  });

  test('a row that looks like a note or a header is still read', () async {
    final rows = await _read([
      _page([
        _line(40, {40: 'Weight', 180: '72', 200: 'kg'}),
        _line(80, {180: 'Test', 300: 'Result', 350: 'Units', 410: 'Range'}),
        _line(94, {180: 'Ferritin', 300: '61', 350: 'ng/mL', 410: '30 - 400'}),
        _line(108, {180: 'Sickling Test', 300: 'Normal', 410: 'Normal'}),
        _line(122, {
          180: 'Calcium',
          300: '9.4',
          350: 'mg/dL',
          410: '8.6 - 10.2',
        }),
      ]),
    ]);

    expect(rows.map(_describe), [
      'Weight | 72.0 | kg | null-null',
      'Ferritin | 61.0 | ng/mL | 30.0-400.0',
      'Sickling Test | Normal | null | null-null',
      'Calcium | 9.4 | mg/dL | 8.6-10.2',
    ]);
  });

  test(
    'a heading the app does not know ends the section and specimen above it',
    () async {
      final rows = await _read([
        _page([
          _line(40, {40: 'URINE ROUTINE'}),
          _line(60, {40: 'Test', 260: 'Result', 330: 'Unit', 400: 'Range'}),
          _line(80, {40: 'PHYSICAL EXAMINATION'}),
          _line(100, {40: 'pH', 260: '6.1', 330: 'pH', 400: '5.0 - 8.0'}),
          _line(110, {40: 'ALLERGY PROFILE'}),
          _line(150, {
            40: 'Total IgE',
            260: '44',
            330: 'IU/mL',
            400: '0 - 100',
          }),
        ]),
        _page([
          _line(40, {40: 'URINE ROUTINE'}),
          _line(60, {40: 'Test', 260: 'Result', 330: 'Unit', 400: 'Range'}),
          _line(76, {40: 'pH', 260: '6.1', 330: 'pH', 400: '5.0 - 8.0'}),
          _line(92, {40: 'MICROSCOPY'}),
          _line(108, {40: 'Pus Cells', 260: '3', 330: '/hpf', 400: '0 - 5'}),
          _line(142, {40: 'SPECIAL CHEMISTRY'}),
          _line(162, {
            40: 'Creatinine',
            260: '0.9',
            330: 'mg/dL',
            400: '0.6 - 1.2',
          }),
          _line(178, {40: 'Glucose', 260: '90', 330: 'mg/dL', 400: '70 - 99'}),
        ], number: 2),
      ]);

      expect(rows.map((row) => row.sectionHeading), [
        'Urinalysis',
        'ALLERGY PROFILE',
        'Urinalysis',
        'Urinalysis',
        'SPECIAL CHEMISTRY',
        'SPECIAL CHEMISTRY',
      ]);
      expect(rows.map((row) => row.specimen.name), [
        'urine',
        'unknown',
        'urine',
        'urine',
        'unknown',
        'unknown',
      ]);
    },
  );

  test(
    'a unit and a limit that recur on every page are not taken for a footer',
    () async {
      final rows = await _read([
        for (final (i, top) in [770.0, 780.0, 790.0].indexed)
          _page([
            _line(300, {
              40: 'Ferritin',
              260: '6$i',
              330: 'ng/mL',
              400: '30 - 400',
            }),
            _line(top, {
              40: 'Calcium',
              260: '9.$i',
              330: 'mg/dL',
              400: '8.6 - 10.2',
            }),
            _line(820, {40: 'Sample Diagnostics'}),
          ], number: i + 1),
      ]);

      expect(rows.where((row) => row.rawLabel == 'Calcium').map(_describe), [
        'Calcium | 9.0 | mg/dL | 8.6-10.2',
        'Calcium | 9.1 | mg/dL | 8.6-10.2',
        'Calcium | 9.2 | mg/dL | 8.6-10.2',
      ]);
    },
  );

  group('a second report from the same lab', () {
    IngestedPdfPage detailPage(int number, Map<String, String> values) => _page(
      [
        _line(20, {40: 'Zenith Clinical Labs'}),
        _line(40, {
          40: 'Test',
          200: 'Previous',
          260: 'Result',
          330: 'Unit',
          400: 'Range',
        }),
        for (final (i, MapEntry(key: name, value: value))
            in values.entries.indexed) ...[
          _line(60 + 30.0 * i, {
            40: name,
            200: '7.1',
            260: value,
            330: 'mg/dL',
            400: '0.2 - 1.',
            432: '2',
          }),
          if (name == 'Bilirubin Total') _line(69 + 30.0 * i, {40: '(Serum)'}),
        ],
      ],
      number: number,
    );
    final reportPages = [
      _page([
        _line(40, {40: 'Bilirubin Total', 300: '0.9', 400: 'mg/dL'}),
        _line(60, {40: 'Creatinine', 300: '0.8', 400: 'mg/dL'}),
        _line(80, {40: 'Magnesium', 300: '1.1', 400: 'mg/dL'}),
      ]),
      detailPage(2, {'Bilirubin Total': '0.9', 'Creatinine': '0.8'}),
      detailPage(3, {'Magnesium': '1.1', 'Urea': '0.7'}),
    ];

    Future<List<ExtractedObservationDraft>> readAgain({
      required ParsedReportDraft confirmed,
      List<IngestedPdfPage>? confirmedPages,
      List<IngestedPdfPage>? pages,
    }) async {
      final templates = InMemoryLayoutTemplates();
      const fingerprinter = LayoutFingerprinter();
      await LayoutTemplateLearner(
        fingerprinter: fingerprinter,
        repository: templates,
      ).learnFromConfirmedDraft(
        document: _document(confirmedPages ?? reportPages),
        confirmedDraft: confirmed,
      );
      final result = await ParsingPipeline(
        extractors: [
          LearnedTemplateExtractor(
            fingerprinter: fingerprinter,
            repository: templates,
            normalizer: MetricNormalizer(),
          ),
          HeuristicReportExtractor(MetricNormalizer()),
        ],
      ).extract(_document(pages ?? reportPages));
      return (result as Success<ParsedReportDraft>).value.observations;
    }

    test('gives the same rows through the saved layout', () async {
      final first = await _readDraft(reportPages);

      final again = await readAgain(confirmed: first);

      expect(first.observations.map(_describe), [
        'Bilirubin Total (Serum) | 0.9 | mg/dL | 0.2-1.2',
        'Creatinine | 0.8 | mg/dL | 0.2-1.2',
        'Magnesium | 1.1 | mg/dL | 0.2-1.2',
        'Urea | 0.7 | mg/dL | 0.2-1.2',
      ]);
      expect(again.map(_describe), first.observations.map(_describe));
    });

    test(
      'does not give a longer test name the code of a shorter one',
      () async {
        IngestedPdfPage page(Map<String, String> values) => _page([
          _line(20, {40: 'Zenith Clinical Labs'}),
          _line(40, {40: 'Test', 260: 'Result', 330: 'Unit', 400: 'Range'}),
          for (final (i, MapEntry(key: name, value: value))
              in values.entries.indexed)
            _line(60 + 20.0 * i, {
              40: name,
              260: value,
              330: 'mg/dL',
              400: '0.2 - 150',
            }),
        ]);
        final confirmed = [
          page({'Hemoglobin': '14.1', 'Glucose': '90', 'Ferritin': '61'}),
        ];
        final first = await _readDraft(confirmed);

        final again = await readAgain(
          confirmed: first,
          confirmedPages: confirmed,
          pages: [
            page({
              'Hemoglobin': '14.3',
              'Hemoglobin F': '0.8',
              'Glucose 2 Hour': '130',
              'Ferritin': '60',
            }),
          ],
        );

        expect(first.observations.first.canonicalCode, '718-7');
        expect(again.map((row) => row.canonicalCode), [
          '718-7',
          null,
          null,
          null,
        ]);
      },
    );

    test('takes the results from the column the user confirmed', () async {
      final first = await _readDraft(reportPages);

      final again = await readAgain(
        confirmed: first.copyWith(
          observations: [
            for (final row in first.observations)
              row.copyWith(numericValue: 7.1),
          ],
        ),
      );

      expect(
        again.where((row) => row.sourcePage > 1).map((row) => row.numericValue),
        everyElement(7.1),
      );
    });
  });
}

const _pageHeight = 842.0;

IngestedPdfDocument _document(List<IngestedPdfPage> pages) =>
    IngestedPdfDocument(
      fileName: 'report.pdf',
      sha256: 'report',
      sizeBytes: 1,
      pages: pages,
    );

Future<ParsedReportDraft> _readDraft(
  List<IngestedPdfPage> pages, {
  PatientDemographics? patient,
}) async {
  final result = await HeuristicReportExtractor(MetricNormalizer())
      .extract(_document(pages), patient: patient);
  return (result as Success<ParsedReportDraft>).value;
}

Future<List<ExtractedObservationDraft>> _read(
  List<IngestedPdfPage> pages, {
  PatientDemographics? patient,
}) async => (await _readDraft(pages, patient: patient)).observations;

String _describe(ExtractedObservationDraft row) => [
  row.rawLabel,
  row.numericValue ?? row.textValue,
  row.unit,
  '${row.refLow}-${row.refHigh}',
].join(' | ');

IngestedPdfPage _page(List<List<PdfTextBlock>> lines, {int number = 1}) =>
    IngestedPdfPage(
      pageNumber: number,
      width: 595,
      height: _pageHeight,
      fullText: '',
      blocks: [for (final line in lines) ...line],
      isLikelyScanned: false,
    );

/// One printed line, each word a block of its own as in a real PDF. [cells]
/// gives the text that starts at each horizontal position.
List<PdfTextBlock> _line(double top, Map<double, String> cells) => [
  for (final MapEntry(key: start, value: text) in cells.entries)
    for (final match in RegExp(r'\S+').allMatches(text))
      PdfTextBlock(
        text: match.group(0)!,
        left: start + match.start * 4.0,
        top: top,
        right: start + match.end * 4.0,
        bottom: top + 8,
      ),
];
