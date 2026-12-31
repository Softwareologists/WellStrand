import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/phr_provider_scope.dart';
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

  testWidgets('report explanation renders the local template summary', (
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

    await tester.pumpWidget(
      PhrProviderScope(
        overrides: [
          labTestKnowledgePortProvider.overrideWith(
            (ref) async => fx.knowledge,
          ),
          factsDocumentBuilderPortProvider.overrideWith(
            (ref) async => fx.builder,
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReportExplanationSection(profileId: 'p1', reportId: 'r1'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('explain_report_button')));
    await tester.pumpAndSettle();

    final narrative = generateReportExplanation(facts);
    expect(find.text(narrative.summary), findsOneWidget);
    for (final h in narrative.highlights) {
      expect(find.text('• $h'), findsOneWidget);
    }
    expect(find.text(explanationDisclaimer), findsOneWidget);
  });
}
