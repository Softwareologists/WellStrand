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

  Widget buildSection() => PhrProviderScope(
    overrides: [
      labTestKnowledgePortProvider.overrideWith((ref) async => fx.knowledge),
      factsDocumentBuilderPortProvider.overrideWith((ref) async => fx.builder),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ReportExplanationSection(profileId: 'p1', reportId: 'r1'),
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
    final facts = await fx.reportFacts('r1');

    await tester.pumpWidget(buildSection());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('explain_report_button')), findsNothing);
    expect(find.byIcon(Icons.auto_awesome_outlined), findsNothing);
    expect(find.text('Report summary'), findsOneWidget);

    final narrative = generateReportExplanation(facts);
    expect(find.text(narrative.summary), findsOneWidget);
    for (final h in narrative.highlights) {
      expect(find.text(h), findsOneWidget);
    }
    expect(find.text(explanationDisclaimer), findsOneWidget);
  });

  testWidgets(
    'report summary progressively discloses highlights when more than two exist',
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
      final facts = await fx.reportFacts('r1');
      final narrative = generateReportExplanation(facts);
      expect(narrative.highlights.length, greaterThan(2));

      await tester.pumpWidget(buildSection());
      await tester.pumpAndSettle();

      expect(find.text(narrative.highlights[0]), findsOneWidget);
      expect(find.text(narrative.highlights[1]), findsOneWidget);
      expect(find.text(narrative.highlights[2]), findsNothing);

      final toggle = find.byKey(
        const ValueKey('report_summary_toggle_highlights'),
      );
      expect(toggle, findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      for (final h in narrative.highlights) {
        expect(find.text(h), findsOneWidget);
      }
      expect(find.text('Show fewer'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text(narrative.highlights[2]), findsNothing);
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
    final facts = await fx.reportFacts('r1');
    final narrative = generateReportExplanation(facts);

    await tester.pumpWidget(buildSection());
    await tester.pumpAndSettle();

    expect(find.text(narrative.summary), findsOneWidget);
    expect(find.text('All in range'), findsOneWidget);
    expect(find.text('No results were outside range.'), findsNothing);
    expect(
      find.byKey(const ValueKey('report_summary_toggle_highlights')),
      findsNothing,
    );
  });
}
