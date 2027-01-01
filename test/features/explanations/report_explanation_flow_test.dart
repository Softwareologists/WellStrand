import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';
import 'package:phr/features/explanations/presentation/report_explanation_section.dart';

import 'explanations_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ExplanationsFixture fx;

  setUp(() async {
    fx = await ExplanationsFixture.create();
  });

  tearDown(() async {
    await fx.close();
  });

  Widget buildSection({
    String reportId = 'r1',
    Size? size,
    double textScale = 1.0,
  }) => PhrProviderScope(
    overrides: [
      labTestKnowledgePortProvider.overrideWith((ref) async => fx.knowledge),
      factsDocumentBuilderPortProvider.overrideWith((ref) async => fx.builder),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(
          size: size ?? const Size(412, 915),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            child: ReportExplanationSection(
              profileId: 'p1',
              reportId: reportId,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('report summary renders immediately without AI button or icon', (
    tester,
  ) async {
    await fx.report(
      'r1',
      DateTime(2026, 11, 12),
      (id) => [
        fx.labObservation(
          'Hemoglobin',
          DateTime(2026, 11, 12),
          11.2,
          'g/dL',
          low: 12,
          high: 16,
          reportId: id,
        ),
      ],
    );

    await tester.pumpWidget(buildSection());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('explain_report_button')), findsNothing);
    expect(find.byIcon(Icons.auto_awesome_outlined), findsNothing);
    expect(find.text('Report summary'), findsOneWidget);
    expect(find.textContaining('hemoglobin'), findsWidgets);
    expect(find.textContaining('11.2 g/dL'), findsOneWidget);
    expect(find.textContaining('below range'), findsWidgets);
    expect(find.text(explanationDisclaimer), findsOneWidget);
  });

  testWidgets(
    'report summary progressively discloses highlights and resets expansion on report switch',
    (tester) async {
      await fx.report(
        'r1',
        DateTime(2026, 11, 12),
        (id) => [
          fx.labObservation(
            'Hemoglobin',
            DateTime(2026, 11, 12),
            10.5,
            'g/dL',
            low: 12,
            high: 16,
            reportId: id,
          ),
          fx.labObservation(
            'ALT',
            DateTime(2026, 11, 12),
            85,
            'U/L',
            low: 7,
            high: 55,
            reportId: id,
          ),
          fx.labObservation(
            'TSH',
            DateTime(2026, 11, 12),
            6.8,
            'uIU/mL',
            low: 0.4,
            high: 4.0,
            reportId: id,
          ),
        ],
      );
      await fx.report(
        'r2',
        DateTime(2026, 12, 1),
        (id) => [
          fx.labObservation(
            'Hemoglobin',
            DateTime(2026, 12, 1),
            10.2,
            'g/dL',
            low: 12,
            high: 16,
            reportId: id,
          ),
          fx.labObservation(
            'ALT',
            DateTime(2026, 12, 1),
            90,
            'U/L',
            low: 7,
            high: 55,
            reportId: id,
          ),
          fx.labObservation(
            'TSH',
            DateTime(2026, 12, 1),
            7.2,
            'uIU/mL',
            low: 0.4,
            high: 4.0,
            reportId: id,
          ),
        ],
      );

      await tester.pumpWidget(buildSection(reportId: 'r1'));
      await tester.pumpAndSettle();

      expect(find.textContaining('TSH'), findsNothing);
      final toggle = find.byKey(
        const ValueKey('report_summary_toggle_highlights'),
      );
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.textContaining('TSH'), findsOneWidget);
      expect(find.text('Show fewer'), findsOneWidget);

      await tester.pumpWidget(buildSection(reportId: 'r2'));
      await tester.pumpAndSettle();

      expect(find.textContaining('TSH'), findsNothing);
      expect(find.text('Show fewer'), findsNothing);
    },
  );

  testWidgets('all-normal report omits redundant no-flags highlight row', (
    tester,
  ) async {
    await fx.report(
      'r1',
      DateTime(2026, 11, 12),
      (id) => [
        fx.labObservation(
          'Hemoglobin',
          DateTime(2026, 11, 12),
          14.0,
          'g/dL',
          low: 12,
          high: 16,
          reportId: id,
        ),
      ],
    );

    await tester.pumpWidget(buildSection());
    await tester.pumpAndSettle();

    expect(find.text('All in range'), findsOneWidget);
    expect(find.text('No results were outside range.'), findsNothing);
    expect(
      find.byKey(const ValueKey('report_summary_toggle_highlights')),
      findsNothing,
    );
  });

  testWidgets(
    'signal pills fit cleanly without overflow at 320px width and 1.5x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await fx.report(
        'r1',
        DateTime(2026, 11, 12),
        (id) => [
          fx.labObservation(
            'Hemoglobin A1c',
            DateTime(2026, 11, 12),
            5.55,
            '%',
            low: 4.0,
            high: 5.6,
            reportId: id,
          ),
          fx.labObservation(
            'Custom Marker',
            DateTime(2026, 11, 12),
            12,
            'U/L',
            reportId: id,
          ),
        ],
      );

      await tester.pumpWidget(
        buildSection(size: const Size(320, 900), textScale: 1.5),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('missing range'), findsOneWidget);
    },
  );
}
