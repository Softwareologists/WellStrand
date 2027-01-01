import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:path/path.dart' as p;
import 'package:phr/app/app.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/fhir/drift_fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/normalization/unit_preferences_providers.dart';
import 'package:phr/core/storage/attachment_blob_store.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/data/asset_lab_test_knowledge_repository.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/explanations/domain/nlg_strings.dart';
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';
import 'package:phr/features/insights/domain/health_insight_models.dart';
import 'package:phr/features/insights/presentation/insights_controller.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/pdf_report/domain/pdf_share_port.dart';
import 'package:phr/features/profiles/data/drift_profile_repository.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/domain/profile_service.dart';
import 'package:phr/features/profiles/presentation/profiles_controller.dart';
import 'package:phr/features/visit_prep/data/drift_visit_prep_repository.dart';
import 'package:phr/features/visit_prep/data/pw_visit_pdf_renderer.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:phr/features/visit_prep/presentation/visit_prep_controller.dart';

import '../../support/explanation_overrides.dart';
import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

/// The words of every text run in a PDF, in drawing order.
String pdfWords(Uint8List bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  final words = <String>[];
  for (final stream in RegExp(r'stream\r?\n').allMatches(raw)) {
    final end = raw.indexOf('endstream', stream.end);
    if (end < 0) continue;
    var slice = bytes.sublist(stream.end, end);
    while (slice.isNotEmpty && (slice.last == 10 || slice.last == 13)) {
      slice = slice.sublist(0, slice.length - 1);
    }
    final String content;
    try {
      content = latin1.decode(zlib.decode(slice), allowInvalid: true);
    } on FormatException {
      continue;
    }
    for (final run in RegExp(
      r'\[\(((?:\\.|[^\\)])*)\)\]TJ',
    ).allMatches(content)) {
      words.add(run[1]!.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!));
    }
  }
  return words.join(' ');
}

const String _secretNote = 'Secret-note-42 about my sleep';

class _CapturingShare implements PdfSharePort {
  final List<Uint8List> exported = [];
  final List<Uint8List> shared = [];

  @override
  Future<Result<String?>> savePdf({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    exported.add(bytes);
    return const Success('/tmp/visit.pdf');
  }

  @override
  Future<Result<bool>> sharePdf({
    required String fileName,
    required Uint8List bytes,
    String? subject,
  }) async {
    shared.add(bytes);
    return const Success(true);
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late AttachmentBlobStore blobStore;
  late DriftFhirRecordRepository fhirRepo;
  late DriftProfileRepository profileRepo;
  late DriftLayoutTemplateRepository templateRepo;
  late DriftVisitPrepRepository visitRepo;
  late _CapturingShare share;
  late String profileId;
  var seq = 0;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_visit_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'visit_ui.db')),
        passphrase: 'visit-ui-test-key',
        runInBackground: false,
      ),
    );
    final codec = HostZstdCompressionCodec();
    final payloadCodec = CompressedPayloadCodec(codec);
    blobStore = AttachmentBlobStore(db, codec);
    fhirRepo = DriftFhirRecordRepository(
      db: db,
      payloadCodec: payloadCodec,
      normalizer: MetricNormalizer(),
    );
    profileRepo = DriftProfileRepository(
      db: db,
      payloadCodec: payloadCodec,
      attachmentStore: blobStore,
    );
    templateRepo = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: payloadCodec,
    );
    visitRepo = DriftVisitPrepRepository(db);
    share = _CapturingShare();
    final snapshot =
        (await ProfileService(
                  repository: profileRepo,
                  nowProvider: () => DateTime.utc(2026, 12, 15),
                ).createProfile(const ProfileInput(displayName: 'Aarav Sharma'))
                as Success<ProfilesSnapshot>)
            .value;
    profileId = snapshot.profiles.single.id;
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<void> lab(
    String name,
    DateTime date,
    double value,
    String unit, {
    required double low,
    required double high,
    String? loinc,
  }) => fhirRepo.saveStandaloneObservation(
    FhirObservation(
      id: 'lab-${seq++}',
      patientId: profileId,
      code: FhirCodeableConcept(
        text: name,
        coding: [
          if (loinc != null)
            FhirCoding(system: MetricNormalizer.loincSystem, code: loinc),
        ],
      ),
      effectiveDateTime: date,
      valueQuantity: FhirQuantity(value: value, unit: unit),
      referenceRange: [
        FhirReferenceRange(
          low: FhirQuantity(value: low, unit: unit),
          high: FhirQuantity(value: high, unit: unit),
        ),
      ],
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.labPdf,
        sourceName: 'City Lab',
      ),
    ),
  );

  Future<void> seedLabs() async {
    await lab(
      'Hemoglobin',
      DateTime(2026, 6, 14),
      12.4,
      'g/dL',
      low: 12,
      high: 16,
    );
    await lab(
      'Hemoglobin',
      DateTime(2026, 11, 12),
      11.2,
      'g/dL',
      low: 12,
      high: 16,
    );
    await lab('Ferritin', DateTime(2026, 7, 1), 8, 'ng/mL', low: 15, high: 150);
  }

  Widget buildApp() {
    final List<Override> overrides = [
      visitFactsBuilderPortProvider.overrideWith((ref) async {
        return FactsDocumentBuilder(
          recordRepository: fhirRepo,
          insights: ref.watch(healthInsightsServicePortProvider),
          knowledge: await AssetLabTestKnowledgeRepository.load(rootBundle),
          formatter: ref.watch(metricDisplayFormatterProvider),
          preferences: ref.watch(effectiveUnitPreferencesProvider),
        );
      }),
      visitPrepRepositoryPortProvider.overrideWithValue(visitRepo),
      visitPdfRendererPortProvider.overrideWithValue(
        const PwVisitPdfRenderer(),
      ),
      visitNarrativeStringsPortProvider.overrideWithValue(
        L10nNarrativeStrings.new,
      ),
      visitPrepNowProvider.overrideWithValue(() => DateTime(2026, 12, 15)),
      visitPdfSharePortProvider.overrideWithValue(share),
      profileRepositoryPortProvider.overrideWithValue(profileRepo),
      fhirRecordRepositoryPortProvider.overrideWithValue(fhirRepo),
      layoutTemplateRepositoryPortProvider.overrideWithValue(templateRepo),
    ];
    return PhrProviderScope(overrides: overrides, child: const PhrApp());
  }

  void useTallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(412, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openVisit(WidgetTester tester) async {
    await tester.tap(find.text('Prepare for a visit'));
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    useTallPhone(tester);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await openVisit(tester);
  }

  const hemoglobinQuestion =
      'Could we review my hemoglobin, which fell from 12.4 to 11.2 g/dL?';
  const ferritinQuestion = 'Should we recheck my low ferritin (8 ng/mL)?';
  const hemoglobinId = 'labChange:hematologic_cells:718-7';
  const ferritinId = 'notRetested:other_clinical:custom:ferritin';

  Finder row(String questionId) => find.byKey(ValueKey('question_$questionId'));

  bool included(WidgetTester tester, String questionId) {
    final value = tester.getSemantics(row(questionId)).value;
    expect(value, anyOf('Included in PDF', 'Left out of PDF'));
    return value == 'Included in PDF';
  }

  Future<void> editQuestionText(
    WidgetTester tester,
    String questionId,
    String text,
  ) async {
    await tester.longPress(row(questionId));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(ValueKey('question_text_$questionId')),
      text,
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'first visit defaults to the last 6 months and lists template questions',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedLabs();
      await saveHomeReading(
        fhirRepo,
        profileId,
        'body_weight',
        DateTime(2026, 11, 12, 7),
        70,
      );
      await start(tester);

      expect(find.text('Prepare for a visit'), findsOneWidget);
      expect(
        find.text('Covers 15 Jun 2026 – today (the last 6 months)'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('visit_summary_card')), findsOneWidget);
      expect(find.text('Visit summary'), findsOneWidget);
      expect(find.text(hemoglobinQuestion), findsOneWidget);
      expect(included(tester, hemoglobinId), isTrue);
      expect(find.text('WHAT CHANGED'), findsOneWidget);
      expect(find.text('12.4 → 11.2 g/dL'), findsOneWidget);
      expect(find.text('14 Jun → 12 Nov 2026'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsWidgets);
      expect(find.textContaining('Weight near'), findsNothing);
      semantics.dispose();
    },
  );

  testWidgets('the next visit starts where the last saved one ended', (
    tester,
  ) async {
    await seedLabs();
    await start(tester);

    await tester.tap(find.byKey(const ValueKey('visit_date_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '06/14/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Visit 14 Jun 2026'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('visit_save_button')));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await openVisit(tester);

    expect(
      find.text('Covers 14 Jun 2026 – today (since your last prepared visit)'),
      findsOneWidget,
    );
    expect(find.text('Visit on 14 Jun 2026'), findsOneWidget);
  });

  testWidgets(
    'crossed-off questions stay out of the PDF and the PDF has no summary',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedLabs();
      await start(tester);
      await tester.pumpAndSettle();

      await tester.tap(row(ferritinId));
      await tester.pumpAndSettle();
      expect(included(tester, ferritinId), isFalse);
      await tester.tap(row(ferritinId));
      await tester.pumpAndSettle();
      expect(included(tester, ferritinId), isTrue);
      await tester.tap(row(ferritinId));
      await tester.pumpAndSettle();
      expect(included(tester, ferritinId), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey('add_question_field')),
        'Own question about my knee',
      );
      await tester.tap(find.byKey(const ValueKey('add_question_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('visit_notes_field')),
        _secretNote,
      );
      await tester.tap(find.byKey(const ValueKey('visit_period_change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      final count = fields.evaluate().length;
      await tester.enterText(fields.at(count - 2), '06/15/2026');
      await tester.enterText(fields.at(count - 1), '12/01/2026');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('visit_export_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('visit_share_button')));
      await tester.pumpAndSettle();
      expect(share.shared, hasLength(1));

      const hemoglobinPdfText =
          'Could we review my hemoglobin, which fell from 12.4 to 11.2 g/dL?';
      final text = pdfWords(share.exported.single);
      expect(text, contains(hemoglobinPdfText));
      expect(text, isNot(contains('ferritin')));
      expect(text, contains('Own question about my knee'));
      expect(pdfWords(share.shared.single), contains(hemoglobinPdfText));
      expect(text, contains(_secretNote));
      expect(text, isNot(contains('Summary')));

      final saved = (await visitRepo.listForProfile(
        profileId,
      ) as Success<List<VisitPrep>>).value.single;
      expect(saved.notes, _secretNote);
      expect(
        {for (final q in saved.questions) q.text: q.selected},
        {
          hemoglobinQuestion: true,
          ferritinQuestion: false,
          'Own question about my knee': true,
        },
      );
      semantics.dispose();
    },
  );

  testWidgets('between visits shows only metrics with data', (tester) async {
    for (final day in [1, 2, 3]) {
      await saveHomeReading(
        fhirRepo,
        profileId,
        'blood_pressure_systolic',
        DateTime(2026, 11, day, 8),
        120.0 + day,
      );
    }
    await start(tester);

    expect(find.text('BETWEEN VISITS'), findsOneWidget);
    expect(find.text('Systolic blood pressure'), findsOneWidget);
    expect(find.text('122 mmHg'), findsOneWidget);
    expect(find.textContaining('mm[Hg]'), findsNothing);
    expect(find.textContaining('Steps'), findsNothing);
    expect(find.textContaining('Unable'), findsNothing);
    expect(find.text('WHAT CHANGED'), findsNothing);
  });

  testWidgets(
    'a period change keeps the user\'s questions and a saved visit reopens with them and its notes',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedLabs();
      await start(tester);
      const edited = 'My hemoglobin worries me. Is it a concern?';

      await editQuestionText(tester, hemoglobinId, edited);
      await tester.tap(row(ferritinId));
      await tester.enterText(
        find.byKey(const ValueKey('add_question_field')),
        'Own question',
      );
      await tester.tap(find.byKey(const ValueKey('add_question_button')));
      await tester.enterText(
        find.byKey(const ValueKey('visit_notes_field')),
        _secretNote,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('visit_period_change')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      final count = fields.evaluate().length;
      await tester.enterText(fields.at(count - 2), '06/15/2026');
      await tester.enterText(fields.at(count - 1), '11/20/2026');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Covers 15 Jun 2026 – 20 Nov 2026'), findsOneWidget);
      void expectKept() {
        expect(find.text(edited), findsOneWidget);
        expect(included(tester, ferritinId), isFalse);
        expect(find.text('Own question'), findsOneWidget);
      }

      expectKept();
      await tester.tap(find.byKey(const ValueKey('visit_save_button')));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      await openVisit(tester);
      expect(find.text(hemoglobinQuestion), findsOneWidget);
      await tester.tap(find.textContaining('Visit on 15 Dec 2026'));
      await tester.pumpAndSettle();

      expectKept();
      expect(find.text(_secretNote), findsOneWidget);
      expect(find.text('Covers 15 Jun 2026 – 20 Nov 2026'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('editing a question by long press changes what the PDF holds', (
    tester,
  ) async {
    await seedLabs();
    await start(tester);
    const edited = 'My hemoglobin worries me. Is it a concern?';

    await editQuestionText(tester, hemoglobinId, edited);
    expect(find.text(edited), findsOneWidget);
    expect(find.text(hemoglobinQuestion), findsNothing);
    await tester.tap(find.byKey(const ValueKey('visit_export_button')));
    await tester.pumpAndSettle();

    final text = pdfWords(share.exported.single);
    expect(text, contains(edited));
    expect(text, isNot(contains(hemoglobinQuestion)));
  });

  testWidgets(
    'out-of-range changes come before normal ones, and the PDF lists new out-of-range results',
    (tester) async {
      await lab(
        'Glucose',
        DateTime(2026, 6, 1),
        90,
        'mg/dL',
        low: 70,
        high: 100,
      );
      await lab(
        'Glucose',
        DateTime(2026, 11, 20),
        95,
        'mg/dL',
        low: 70,
        high: 100,
      );
      await seedLabs();
      await lab('TSH', DateTime(2026, 2, 1), 9, 'uIU/mL', low: 0.4, high: 4);
      await lab(
        'Potassium',
        DateTime(2026, 11, 20),
        6.9,
        'mmol/L',
        low: 3.5,
        high: 5.1,
        loinc: '2823-3',
      );
      await lab('RDW', DateTime(2026, 11, 25), 15.1, '%', low: 11.6, high: 14);
      await start(tester);

      final glucose = tester.getTopLeft(find.textContaining('Glucose')).dy;
      final hemoglobin = tester.getTopLeft(find.text('Hemoglobin')).dy;
      expect(hemoglobin, lessThan(glucose));

      await tester.tap(find.byKey(const ValueKey('visit_export_button')));
      await tester.pumpAndSettle();
      final text = pdfWords(share.exported.single);
      expect(text.indexOf('Hemoglobin'), isNonNegative);
      expect(text.indexOf('Hemoglobin'), lessThan(text.indexOf('Glucose')));

      final newResults = text
          .split('NEW RESULTS OUTSIDE RANGE')
          .last
          .split('QUESTIONS FOR MY DOCTOR')
          .first;
      expect(
        newResults,
        stringContainsInOrder([
          'Potassium',
          '6.9 mmol/L',
          'Critical high',
          'Ferritin',
          '8 ng/mL',
          '15 - 150',
          'Low',
          'RDW',
          '15.1%',
        ]),
      );
      expect(newResults, isNot(contains('TSH')));
      expect(newResults, isNot(contains('Hemoglobin')));
    },
  );

  testWidgets(
    'the PDF lists ratios that MedlinePlus explains with the main results',
    (tester) async {
      final date = DateTime(2026, 11, 25);
      await lab('Cholesterol/HDL Ratio', date, 12, '', low: 0, high: 5);
      await lab('BUN/Creatinine Ratio', date, 60, '', low: 10, high: 20);
      await lab('Ferritin', date, 12, 'ng/mL', low: 15, high: 150);
      await lab('A/G Ratio', date, 0.9, '', low: 1.1, high: 2.5);
      await lab('Kappa/Lambda Ratio', date, 1.8, '', low: 0.3, high: 1.7);
      await lab(
        'International Normalized Ratio',
        date,
        1.5,
        '',
        low: 0.8,
        high: 1.2,
      );
      await lab(
        'Albumin/Creatinine Ratio, Urine',
        date,
        300,
        'mg/g',
        low: 0,
        high: 30,
      );
      await start(tester);
      await tester.tap(find.byKey(const ValueKey('visit_export_button')));
      await tester.pumpAndSettle();

      final text = pdfWords(share.exported.single)
          .split('NEW RESULTS OUTSIDE RANGE')
          .last
          .split('QUESTIONS FOR MY DOCTOR')
          .first;
      final names = [
        'Albumin/Creatinine',
        'Ferritin',
        'A/G',
        'Kappa/Lambda',
        'Normalized',
        'Cholesterol/HDL',
        'BUN/Creatinine',
      ];
      for (final name in names) {
        expect(text, contains(name));
      }
      names.sort((a, b) => text.indexOf(a).compareTo(text.indexOf(b)));
      expect(names.first, 'Albumin/Creatinine');
      expect(names.skip(5), ['Cholesterol/HDL', 'BUN/Creatinine']);
    },
  );

  testWidgets('a metric with one value every day says so', (tester) async {
    for (final day in [1, 2, 3]) {
      await saveHomeReading(
        fhirRepo,
        profileId,
        'blood_pressure_systolic',
        DateTime(2026, 11, day, 8),
        120,
      );
    }
    await start(tester);

    expect(find.text('Same every day · 3 days'), findsOneWidget);
  });

  testWidgets('tapping the edit icon edits a question and updates the PDF', (
    tester,
  ) async {
    await seedLabs();
    await start(tester);
    const edited = 'Can we review my latest hemoglobin level?';

    await tester.tap(find.byKey(const ValueKey('question_edit_$hemoglobinId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('question_text_$hemoglobinId')),
      edited,
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text(edited), findsOneWidget);
    expect(find.text(hemoglobinQuestion), findsNothing);
    await tester.tap(find.byKey(const ValueKey('visit_export_button')));
    await tester.pumpAndSettle();

    final text = pdfWords(share.exported.single);
    expect(text, contains(edited));
    expect(text, isNot(contains(hemoglobinQuestion)));
  });

  testWidgets('visit summary card updates when the period changes', (
    tester,
  ) async {
    await seedLabs();
    await start(tester);

    final summaryCard = find.byKey(const ValueKey('visit_summary_card'));
    expect(summaryCard, findsOneWidget);
    final initialText = tester
        .widgetList<Text>(
          find.descendant(of: summaryCard, matching: find.byType(Text)),
        )
        .map((t) => t.data ?? '')
        .toList();
    expect(initialText.join(' '), contains('shifted outside range'));

    await tester.tap(find.byKey(const ValueKey('visit_period_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final count = fields.evaluate().length;
    await tester.enterText(fields.at(count - 2), '06/01/2026');
    await tester.enterText(fields.at(count - 1), '06/30/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final updatedText = tester
        .widgetList<Text>(
          find.descendant(of: summaryCard, matching: find.byType(Text)),
        )
        .map((t) => t.data ?? '')
        .toList();
    expect(updatedText.join(' '), isNot(equals(initialText.join(' '))));
  });

  testWidgets(
    'Visit Prep UI and PDF distinguish Critical high and Critical low',
    (tester) async {
      await fhirRepo.saveStandaloneObservations([
        FhirObservation(
          id: 'crit-k-prev',
          patientId: profileId,
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2823-3')],
            text: 'Potassium',
          ),
          effectiveDateTime: DateTime(2026, 6, 15),
          valueQuantity: const FhirQuantity(value: 4.1, unit: 'mmol/L'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'City Lab',
          ),
        ),
        FhirObservation(
          id: 'crit-k-now',
          patientId: profileId,
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2823-3')],
            text: 'Potassium',
          ),
          effectiveDateTime: DateTime(2026, 11, 15),
          valueQuantity: const FhirQuantity(value: 6.8, unit: 'mmol/L'),
          interpretation: ObservationInterpretation.criticalHigh,
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'City Lab',
          ),
        ),
        FhirObservation(
          id: 'crit-na-prev',
          patientId: profileId,
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2951-2')],
            text: 'Sodium',
          ),
          effectiveDateTime: DateTime(2026, 6, 15),
          valueQuantity: const FhirQuantity(value: 138, unit: 'mmol/L'),
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'City Lab',
          ),
        ),
        FhirObservation(
          id: 'crit-na-now',
          patientId: profileId,
          code: const FhirCodeableConcept(
            coding: [FhirCoding(system: 'http://loinc.org', code: '2951-2')],
            text: 'Sodium',
          ),
          effectiveDateTime: DateTime(2026, 11, 15),
          valueQuantity: const FhirQuantity(value: 112, unit: 'mmol/L'),
          interpretation: ObservationInterpretation.criticalLow,
          provenance: const SourceProvenance(
            sourceType: RecordSourceType.labPdf,
            sourceName: 'City Lab',
          ),
        ),
      ]);

      await start(tester);
      expect(find.text('Very High'), findsOneWidget);
      expect(find.text('Very Low'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('visit_export_button')));
      await tester.pumpAndSettle();
      final text = pdfWords(share.exported.single);
      expect(text, contains('Critical high'));
      expect(text, contains('Critical low'));
    },
  );

  testWidgets(
    'Visit Prep summary pills do not overflow at 320px width and 1.5x text scale',
    (tester) async {
      await seedLabs();
      await start(tester);

      tester.view.physicalSize = const Size(320, 2600);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('visit_summary_card')), findsOneWidget);
    },
  );

  testWidgets('Visit Prep expands and resets changes list on period switch', (
    tester,
  ) async {
    for (var i = 0; i < 6; i++) {
      final name = 'Marker $i';
      await lab(name, DateTime(2026, 6, 14), 10.0 + i, 'U/L', low: 5, high: 20);
      await lab(
        name,
        DateTime(2026, 11, 12),
        25.0 + i,
        'U/L',
        low: 5,
        high: 20,
      );
    }
    await start(tester);

    final toggle = find.byKey(const ValueKey('visit_changes_toggle'));
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Marker 5'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('visit_period_change')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final count = fields.evaluate().length;
    await tester.enterText(fields.at(count - 2), '06/01/2026');
    await tester.enterText(fields.at(count - 1), '12/01/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Marker 5'), findsNothing);
  });

  group('VisitPrepController lifecycle', () {
    late VisitPrepArgs args;
    setUp(() => args = (profileId: profileId, profileName: 'Aarav'));
    TimeRange range(int month) =>
        TimeRange(start: DateTime(2026, month), end: DateTime(2026, month, 20));
    VisitPrep saved(String id, int month) => VisitPrep(
      id: id,
      profileId: args.profileId,
      visitDate: DateTime(2026, month, 21),
      periodStart: range(month).start,
      periodEnd: range(month).end,
      questions: const [],
      notes: 'notes of $id',
    );

    late Future<VisitFacts> Function(DateTime start, DateTime end) onVisit;
    late ProviderContainer container;
    late ProviderSubscription<AsyncValue<VisitPrepState>> sub;
    late List<AsyncValue<VisitPrepState>> seen;
    late Completer<void> saveGate;

    AsyncValue<VisitPrepState> current() =>
        container.read(visitPrepControllerProvider(args));
    VisitPrepController notifier() =>
        container.read(visitPrepControllerProvider(args).notifier);

    void open() {
      onVisit = (start, end) async => VisitFacts(start: start, end: end);
      seen = [];
      saveGate = Completer<void>();
      container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          visitFactsBuilderPortProvider.overrideWith(
            (ref) async => _GatedFactsBuilder(
              recordRepository: fhirRepo,
              onVisit: (start, end) => onVisit(start, end),
            ),
          ),
          visitPrepRepositoryPortProvider.overrideWithValue(
            _GatedVisitRepository(visitRepo, () => saveGate.future),
          ),
          visitPdfRendererPortProvider.overrideWithValue(
            const PwVisitPdfRenderer(),
          ),
          visitPdfSharePortProvider.overrideWithValue(share),
          visitPrepNowProvider.overrideWithValue(() => DateTime(2026, 12, 15)),
        ],
      );
      addTearDown(container.dispose);
      sub = container.listen(
        visitPrepControllerProvider(args),
        (_, next) => seen.add(next),
      );
    }

    test(
      'Retry recovers from a failed load, and later edits still apply',
      () async {
        open();
        final healthy = onVisit;
        onVisit = (_, _) async => throw StateError('database busy');
        await expectLater(
          container.read(visitPrepControllerProvider(args).future),
          throwsStateError,
        );

        onVisit = healthy;
        container.invalidate(visitPrepControllerProvider(args));
        await container.read(visitPrepControllerProvider(args).future);
        notifier().setNotes('ask about sleep');
        expect(current().requireValue.notes, 'ask about sleep');
      },
    );

    test(
      'the newest of overlapping period, open and new-visit requests wins',
      () async {
        open();
        await container.read(visitPrepControllerProvider(args).future);
        final gates = {
          for (final month in [1, 2, 3]) month: Completer<void>(),
        };
        final reached = {
          for (final month in [1, 2, 3]) month: Completer<void>(),
        };
        onVisit = (start, end) async {
          final gate = end.day == 20 ? gates[start.month] : null;
          if (gate != null) {
            reached[start.month]!.complete();
            await gate.future;
          }
          return VisitFacts(start: start, end: end);
        };

        final period = notifier().setPeriod(range(1));
        await reached[1]!.future;
        final first = notifier().openSaved(saved('old', 2));
        await reached[2]!.future;
        final second = notifier().openSaved(saved('newer', 3));
        await reached[3]!.future;
        gates[3]!.complete();
        await second;
        gates[2]!.complete();
        gates[1]!.complete();
        await Future.wait([period, first]);
        expect(current().requireValue.visitId, 'newer');
        expect(current().requireValue.period, range(3));

        final reopening = notifier().openSaved(saved('old', 5));
        final fresh = notifier().startNewVisit();
        await Future.wait([reopening, fresh]);
        expect(current().requireValue.visitId, isNot('old'));
        expect(current().requireValue.isSaved, isFalse);
      },
    );

    test(
      'opening a visit during the first load shows that visit, never an error',
      () async {
        open();
        await notifier().openSaved(saved('chosen', 4));
        await container.read(visitPrepControllerProvider(args).future);
        await pumpEventQueue();
        expect(current().requireValue.visitId, 'chosen');
        expect(seen.where((state) => state.hasError), isEmpty);
      },
    );

    test(
      'a language switch during a period load keeps the new period',
      () async {
        open();
        await container.read(visitPrepControllerProvider(args).future);
        final period = notifier().setPeriod(range(6));
        await notifier().refreshTemplateLanguage(
          const EnglishNarrativeStrings(),
        );
        await period;
        expect(current().requireValue.period, range(6));
      },
    );

    test('a PDF export finishes after the user leaves the screen', () async {
      open();
      await container.read(visitPrepControllerProvider(args).future);
      final export = notifier().exportPdf();
      sub.close();
      await container.pump();
      saveGate.complete();
      final outcome = await export;
      expect(outcome.isError, isFalse);
      expect(share.exported, hasLength(1));
    });
  });
}

class _GatedFactsBuilder extends Fake implements FactsDocumentBuilder {
  _GatedFactsBuilder({required this.recordRepository, required this.onVisit});

  @override
  final DriftFhirRecordRepository recordRepository;
  @override
  final LabTestKnowledgeRepository knowledge =
      const _EmptyKnowledgeRepository();
  final Future<VisitFacts> Function(DateTime start, DateTime end) onVisit;

  @override
  Future<Result<VisitFacts>> forVisit({
    required String profileId,
    required DateTime start,
    required DateTime end,
  }) async => Success(await onVisit(start, end));
}

class _GatedVisitRepository implements VisitPrepRepository {
  _GatedVisitRepository(this._inner, this._beforeSave);

  final VisitPrepRepository _inner;
  final Future<void> Function() _beforeSave;

  @override
  Future<Result<void>> save(VisitPrep visit) async {
    await _beforeSave();
    return _inner.save(visit);
  }

  @override
  Future<Result<List<VisitPrep>>> listForProfile(String profileId) =>
      _inner.listForProfile(profileId);

  @override
  Future<Result<VisitPrep?>> lastPrepared(
    String profileId, {
    required DateTime today,
  }) => _inner.lastPrepared(profileId, today: today);
}

class _EmptyKnowledgeRepository implements LabTestKnowledgeRepository {
  const _EmptyKnowledgeRepository();

  @override
  Future<LabTestEntry?> forLoinc(String code) async => null;

  @override
  Map<String, String> get loincToPageMap => const {};
}
