import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/theme/design_tokens.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/core/widgets/profile_avatar.dart';
import 'package:phr/core/widgets/segmented_list_group.dart';
import 'package:phr/core/widgets/status_banner.dart';
import 'package:phr/core/widgets/strand_motifs.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/records/presentation/active_profile_card.dart';
import 'package:phr/features/records/presentation/metrics_to_watch_card.dart';
import 'package:phr/features/records/presentation/overview_screen.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/trend_line_chart.dart';

ProfileSummary _buildProfile({
  bool populated = false,
  String name = 'Param Khan',
}) {
  return ProfileSummary(
    patient: FhirPatient(
      id: 'p-1',
      displayName: name,
      gender: 'male',
      relationship: 'self',
      provenance: const SourceProvenance(
        sourceType: RecordSourceType.manual,
        sourceName: 'Test',
      ),
    ),
    reportCount: populated ? 4 : 0,
    observationCount: populated ? 32 : 0,
    latestReportId: populated ? 'r-1' : null,
    latestReportDate: populated ? DateTime(2026, 10, 21) : null,
    latestReportTitle: populated ? 'Annual Health Panel' : null,
    latestReportSource: populated ? 'Lakeview Diagnostics' : null,
    latestNormalCount: populated ? 8 : 0,
  );
}

void main() {
  test('AppTheme uses Archivo, Mint Beacon tertiary, borderless cards/chips, and 5 distinct surface container roles', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      final colors = theme.colorScheme;
      final surfaces = <Color>{
        colors.surfaceContainerLowest,
        colors.surfaceContainerLow,
        colors.surfaceContainer,
        colors.surfaceContainerHigh,
        colors.surfaceContainerHighest,
      };
      expect(surfaces.length, 5);
      expect(colors.tertiary, isNot(colors.primary));
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Archivo');
      expect(theme.textTheme.headlineSmall?.fontFamily, 'Archivo');
      expect(theme.textTheme.labelMediumEmphasized?.fontFamily, 'Archivo');
      expect(theme.textTheme.titleMediumEmphasized?.fontFamily, 'Archivo');
      expect(theme.navigationBarTheme.height, 64);
      expect(theme.navigationRailTheme.minWidth, 88);
      expect(theme.chipTheme.side, BorderSide.none);
      final chipShape = theme.chipTheme.shape! as WidgetStateOutlinedBorder;
      expect(chipShape.resolve({}), isA<RoundedRectangleBorder>());
      expect(chipShape.resolve({WidgetState.selected}), isA<StadiumBorder>());
      expect(theme.filledButtonTheme.variant, StyleVariant.material3Expressive);
      expect(
        theme.outlinedButtonTheme.variant,
        StyleVariant.material3Expressive,
      );
      expect(theme.textButtonTheme.variant, StyleVariant.material3Expressive);
      expect(
        theme.elevatedButtonTheme.variant,
        StyleVariant.material3Expressive,
      );
      expect(theme.iconButtonTheme.variant, StyleVariant.material3Expressive);
      expect(
        theme.floatingActionButtonTheme.variant,
        StyleVariant.material3Expressive,
      );

      final cardShape = theme.cardTheme.shape! as RoundedRectangleBorder;
      expect(cardShape.side, BorderSide.none);
      expect(
        cardShape.borderRadius,
        BorderRadius.circular(AppLayoutTokens.standard.cardRadius),
      );
    }

    expect(AppTheme.dark().colorScheme.tertiary, const Color(0xFF5DD39E));
    expect(AppTheme.light().colorScheme.tertiary, const Color(0xFF0E6647));

    double contrastRatio(Color fg, Color bg) {
      final l1 = fg.computeLuminance();
      final l2 = bg.computeLuminance();
      final lighter = l1 > l2 ? l1 : l2;
      final darker = l1 > l2 ? l2 : l1;
      return (lighter + 0.05) / (darker + 0.05);
    }

    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      final colors = theme.colorScheme;
      final clinical = theme.extension<AppClinicalColors>()!;
      expect(
        contrastRatio(colors.outline, colors.surface),
        greaterThanOrEqualTo(3.0),
      );
      expect(
        contrastRatio(colors.onPrimary, colors.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(colors.onError, colors.error),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(colors.onTertiaryContainer, colors.tertiaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(clinical.normalFg, clinical.normalBg),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(clinical.reviewFg, clinical.reviewBg),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(clinical.alertFg, clinical.alertBg),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrastRatio(colors.tertiary, clinical.normalBg),
        greaterThanOrEqualTo(4.5),
      );
    }

    for (final theme in [
      AppTheme.highContrastLight(),
      AppTheme.highContrastDark(),
    ]) {
      final colors = theme.colorScheme;
      final clinical = theme.extension<AppClinicalColors>()!;
      expect(
        contrastRatio(colors.onSurface, colors.surface),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        contrastRatio(colors.onPrimary, colors.primary),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        contrastRatio(colors.onTertiaryContainer, colors.tertiaryContainer),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        contrastRatio(clinical.normalFg, clinical.normalBg),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        contrastRatio(clinical.reviewFg, clinical.reviewBg),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        contrastRatio(clinical.alertFg, clinical.alertBg),
        greaterThanOrEqualTo(7.0),
      );
    }
  });

  testWidgets(
    'SegmentedListGroup applies asymmetric corner radii for 1, 2, and 3 items without Dividers',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Column(
              children: [
                SegmentedListGroup(
                  key: ValueKey('group_1'),
                  children: [SizedBox(height: 24)],
                ),
                SegmentedListGroup(
                  key: ValueKey('group_2'),
                  children: [SizedBox(height: 24), SizedBox(height: 24)],
                ),
                SegmentedListGroup(
                  key: ValueKey('group_3'),
                  children: [
                    SizedBox(height: 24),
                    SizedBox(height: 24),
                    SizedBox(height: 24),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      List<Material> materialsIn(String key) => tester
          .widgetList<Material>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(Material),
            ),
          )
          .toList();

      expect(find.byType(Divider), findsNothing);

      final single = materialsIn('group_1');
      expect(single.single.borderRadius, BorderRadius.circular(20));

      final pair = materialsIn('group_2');
      expect(
        pair[0].borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(20),
          bottom: Radius.circular(6),
        ),
      );
      expect(
        pair[1].borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(6),
          bottom: Radius.circular(20),
        ),
      );

      final triple = materialsIn('group_3');
      expect(triple[1].borderRadius, BorderRadius.circular(6));
    },
  );

  testWidgets(
    'OverviewScreen empty state renders PhrMark, tonal Export, borderless hero card, 3-step preview, and wires actions',
    (tester) async {
      var switched = false;
      var exported = false;
      var importCount = 0;

      await tester.pumpWidget(
        PhrProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.dark(),
            home: OverviewScreen(
              activeProfile: _buildProfile(),
              metricsAsync: const AsyncValue.data([]),
              onSwitchProfile: () => switched = true,
              onExport: () => exported = true,
              onSeeAllRecords: () {},
              onSeeTrends: () {},
              onImportPdf: () => importCount++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PhrMark), findsOneWidget);
      expect(find.byType(StrandWatermark), findsOneWidget);
      expect(find.text('Import a lab PDF'), findsOneWidget);
      expect(find.text('Review against the source'), findsOneWidget);
      expect(find.text('Track trends over time'), findsOneWidget);
      expect(
        find.textContaining('Everything stays private on this device.'),
        findsOneWidget,
      );
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.byType(Divider), findsNothing);

      final profileCardMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(ActiveProfileCard),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(
        profileCardMaterial.color,
        AppTheme.dark().colorScheme.primaryContainer,
      );

      await tester.tap(find.text('Param Khan'));
      await tester.tap(find.text('Export'));
      await tester.tap(find.text('Import a lab PDF'));
      await tester.tap(find.text('Import PDF'));
      expect(switched, isTrue);
      expect(exported, isTrue);
      expect(importCount, 2);
    },
  );

  testWidgets(
    'OverviewScreen populated state renders segmented MetricsToWatchCard without Dividers and opens tapped targets',
    (tester) async {
      String? openedMetric;
      var sawAll = false;
      var openedLatest = false;
      var sawTrends = false;

      final metrics = [
        ProfileMetricOverview(
          canonicalCode: 'hba1c',
          displayName: 'Hemoglobin A1c',
          latestValue: 5.8,
          unit: '%',
          interpretation: ObservationInterpretation.high,
          observationCount: 4,
          latestDate: DateTime(2026, 10, 21),
        ),
        ProfileMetricOverview(
          canonicalCode: 'ldl',
          displayName: 'LDL Cholesterol',
          latestValue: 142,
          unit: 'mg/dL',
          interpretation: ObservationInterpretation.high,
          observationCount: 3,
          latestDate: DateTime(2026, 10, 21),
        ),
      ];

      await tester.pumpWidget(
        PhrProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: OverviewScreen(
              activeProfile: _buildProfile(
                populated: true,
                name: 'Alex Morgan',
              ),
              metricsAsync: AsyncValue.data(metrics),
              onSwitchProfile: () {},
              onExport: () {},
              onSeeAllRecords: () => sawAll = true,
              onOpenLatestReport: () => openedLatest = true,
              onSeeTrends: () => sawTrends = true,
              onOpenMetric: (code) => openedMetric = code,
              onImportPdf: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(MetricsToWatchCard),
          matching: find.byType(SegmentedListGroup),
        ),
        findsOneWidget,
      );
      expect(find.byType(Divider), findsNothing);

      await tester.tap(find.text('See all ›'));
      await tester.tap(find.byKey(const ValueKey('latest_report_card_tap')));
      await tester.tap(find.text('Trends ›'));
      await tester.tap(find.byKey(const ValueKey('watch_metric_row_hba1c')));

      expect(sawAll, isTrue);
      expect(openedLatest, isTrue);
      expect(sawTrends, isTrue);
      expect(openedMetric, 'hba1c');
    },
  );

  testWidgets(
    'ProfileAvatar, StatusBanner, and TrendSparkline render cleanly in light and dark themes',
    (tester) async {
      final sparkPoints = const [
        TrendSparkPoint(
          x: 0,
          value: 98,
          refLow: 70,
          refHigh: 99,
          status: TrendPointStatus.normal,
        ),
        TrendSparkPoint(
          x: 1,
          value: 91,
          refLow: 70,
          refHigh: 99,
          status: TrendPointStatus.normal,
        ),
      ];

      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  const ProfileAvatar(initials: 'PK'),
                  const StatusBanner(message: 'Saved locally'),
                  const StatusBanner(message: 'Failed', isError: true),
                  TrendSparkline(points: sparkPoints),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final lineChart = tester.widget<LineChart>(find.byType(LineChart));
        expect(lineChart.data.clipData, const FlClipData.none());
        expect(lineChart.data.maxX, closeTo(1.35, 0.001));
      }
    },
  );
}
