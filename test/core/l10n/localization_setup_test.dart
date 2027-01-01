import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/l10n/l10n_pdf_strings.dart';
import 'package:phr/core/utils/date_formatters.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/explanations/domain/question_templates.dart';
import 'package:phr/features/explanations/domain/template_summary.dart';
import 'package:phr/features/explanations/presentation/l10n_narrative_strings.dart';

void main() {
  group('AppLocalizations setup', () {
    test('registers app and global delegates and supports English', () {
      expect(
        AppLocalizations.localizationsDelegates,
        containsAll([
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ]),
      );
      expect(AppLocalizations.supportedLocales, contains(const Locale('en')));
    });

    testWidgets('resolves plurals and placeholders via BuildContext', (
      tester,
    ) async {
      late AppLocalizations l10n;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = context.l10n;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(l10n.profilesReportCount(0), '0 reports');
      expect(l10n.profilesReportCount(1), '1 report');
      expect(l10n.profilesReportCount(3), '3 reports');
      expect(l10n.importSavedWithCount('CBC', 1), 'Saved CBC (1 result)');
      expect(l10n.importSavedWithCount('CBC', 4), 'Saved CBC (4 results)');
    });
  });

  group('AppFailure localization', () {
    test(
      'resolves typed and parameterized codes and falls back when null',
      () async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));

        expect(
          const ValidationFailure(
            'fallback',
            code: AppFailureCode.profileNameRequired,
          ).localizedMessage(l10n),
          l10n.failureProfileNameRequired,
        );
        expect(
          const AuthFailure(
            'fallback',
            code: AppFailureCode.appLockTooManyAttempts,
            params: {'seconds': 30},
          ).localizedMessage(l10n),
          l10n.failureAppLockTooManyAttempts(30),
        );
        expect(
          const ParsingFailure(
            'fallback',
            code: AppFailureCode.pdfRenderPageFailed,
            params: {'page': 4},
          ).localizedMessage(l10n),
          l10n.failurePdfRenderPageFailed(4),
        );
        expect(
          const ValidationFailure('Diagnostic fallback').localizedMessage(l10n),
          'Diagnostic fallback',
        );
      },
    );
  });

  group('L10nNarrativeStrings and PDF strings', () {
    test('produces localized explanation summary and visit question', () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      final strings = L10nNarrativeStrings(l10n);

      final summary = templateReportSummary(
        ReportFacts(
          title: 'Annual Lab Panel',
          date: DateTime.utc(2025, 6, 15),
          results: [
            ReportResultFact(
              test: 'Hemoglobin',
              canonicalCode: '718-7',
              current: ResultPoint(
                value: 11.2,
                valueText: '11.2',
                unit: 'g/dL',
                date: DateTime.utc(2025, 6, 15),
                status: ResultStatus.low,
              ),
            ),
            ReportResultFact(
              test: 'WBC',
              canonicalCode: '6690-2',
              current: ResultPoint(
                value: 6.5,
                valueText: '6.5',
                unit: '10^3/uL',
                date: DateTime.utc(2025, 6, 15),
                status: ResultStatus.normal,
              ),
            ),
          ],
        ),
        strings: strings,
      );
      expect(summary, contains('Hemoglobin'));
      expect(summary, contains('below range'));

      final question = buildVisitQuestions(
        VisitFacts(
          start: DateTime.utc(2025, 1, 1),
          end: DateTime.utc(2025, 7, 1),
          changes: [
            VisitTestChange(
              test: 'LDL Cholesterol',
              canonicalCode: '13457-7',
              previous: ResultPoint(
                value: 140,
                valueText: '140',
                unit: 'mg/dL',
                date: DateTime.utc(2025, 1, 10),
                status: ResultStatus.high,
              ),
              latest: ResultPoint(
                value: 118,
                valueText: '118',
                unit: 'mg/dL',
                date: DateTime.utc(2025, 6, 15),
                status: ResultStatus.normal,
              ),
              change: const ResultChange(
                direction: ChangeDirection.down,
                amount: '22',
              ),
            ),
          ],
        ),
        today: DateTime.utc(2025, 7, 1),
        strings: strings,
      );
      expect(question, isNotEmpty);
      expect(question.first.text, isNotEmpty);
    });

    test('builds PDF string templates from AppLocalizations', () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      final reportStrings = pdfReportStringsFromL10n(l10n);
      final visitStrings = visitPdfStringsFromL10n(l10n);

      expect(reportStrings.footerPageOfTotal(2, 5), 'Page 2 of 5');
      expect(visitStrings.footerPageOfTotal(1, 3), 'Page 1 of 3');
      expect(reportStrings.totalReadingsInPeriodSuffix, isNotEmpty);
      expect(
        reportStrings.showingLatestReadings(3, 10),
        l10n.pdfReportShowingLatestReadings(3, 10),
      );
    });
  });

  group('date_formatters', () {
    test('keeps ISO date invariant and respects explicit locale', () async {
      await initializeDateFormatting('fr_FR');
      final sample = DateTime.utc(2025, 6, 15);

      expect(formatIsoDate(sample, utc: true), '2025-06-15');
      expect(formatHumanUtcDate(sample), 'Jun 15, 2025');
      expect(
        formatHumanUtcDate(sample, locale: 'fr_FR'),
        isNot('Jun 15, 2025'),
      );
    });
  });

  group('platform locale configuration sync', () {
    test('Android and iOS declare every supported locale', () {
      final localesConfig = File(
        'android/app/src/main/res/xml/locales_config.xml',
      ).readAsStringSync();
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

      expect(manifest, contains('android:localeConfig="@xml/locales_config"'));
      expect(infoPlist, contains('<key>CFBundleLocalizations</key>'));

      for (final locale in AppLocalizations.supportedLocales) {
        final tag = locale.toLanguageTag();
        expect(
          localesConfig,
          contains('android:name="$tag"'),
          reason: 'locales_config.xml is missing $tag',
        );
        expect(
          infoPlist,
          contains('<string>$tag</string>'),
          reason: 'Info.plist CFBundleLocalizations is missing $tag',
        );
      }
    });
  });
}
