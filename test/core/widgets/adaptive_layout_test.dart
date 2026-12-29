import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/fhir/fhir_provenance.dart'
    show RecordSourceType, SourceProvenance;
import 'package:phr/core/fhir/fhir_resources.dart'
    show FhirDiagnosticReport, FhirPatient;
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/profiles/domain/profile_models.dart'
    show ProfileSummary;
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/presentation/records_screen.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/trend_line_chart.dart';

void main() {
  testWidgets(
    'WindowSizeClass classifies compact, medium, and expanded widths',
    (tester) async {
      Future<WindowSizeClass> measure(double width) async {
        late WindowSizeClass result;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: MediaQueryData(size: Size(width, 800)),
              child: Builder(
                builder: (context) {
                  result = WindowSizeClass.of(context);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        return result;
      }

      expect(await measure(384), WindowSizeClass.compact);
      expect(await measure(700), WindowSizeClass.medium);
      expect(await measure(900), WindowSizeClass.expanded);
    },
  );

  testWidgets('ReadableWidthContainer caps width at 720 on wide screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: const Scaffold(
          body: ReadableWidthContainer(
            child: SizedBox(
              key: ValueKey('readable_child'),
              width: double.infinity,
              height: 40,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('readable_child'))).width,
      720,
    );

    tester.view.physicalSize = const Size(384, 832);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('readable_child'))).width,
      384,
    );
  });

  testWidgets(
    'ListDetailPane switches between single pane, expanded split, and foldable hinge',
    (tester) async {
      Widget buildPane({
        required Size size,
        List<DisplayFeature> features = const [],
      }) {
        return MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(size: size, displayFeatures: features),
            child: const Scaffold(
              body: ListDetailPane(
                listPane: Text('List pane'),
                detailPane: Text('Detail pane'),
              ),
            ),
          ),
        );
      }

      tester.view.physicalSize = const Size(384, 832);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(buildPane(size: const Size(384, 832)));
      expect(find.text('List pane'), findsOneWidget);
      expect(find.text('Detail pane'), findsNothing);

      tester.view.physicalSize = const Size(900, 800);
      await tester.pumpWidget(buildPane(size: const Size(900, 800)));
      expect(find.text('List pane'), findsOneWidget);
      expect(find.text('Detail pane'), findsOneWidget);

      tester.view.physicalSize = const Size(780, 800);
      await tester.pumpWidget(
        buildPane(
          size: const Size(780, 800),
          features: const [
            DisplayFeature(
              bounds: Rect.fromLTWH(380, 0, 20, 800),
              type: DisplayFeatureType.hinge,
              state: DisplayFeatureState.postureHalfOpened,
            ),
          ],
        ),
      );
      expect(find.text('List pane'), findsOneWidget);
      expect(find.text('Detail pane'), findsOneWidget);
    },
  );

  testWidgets('RecordsScreen clears search and unfocuses on Escape', (
    tester,
  ) async {
    final entry = RecordTimelineEntry(
      report: FhirDiagnosticReport(
        id: 'r-1',
        patientId: 'p-1',
        title: 'Glucose Panel',
        effectiveDateTime: DateTime.utc(2026, 10, 1),
        observationIds: const [],
        provenance: const SourceProvenance(
          sourceType: RecordSourceType.labPdf,
          sourceName: 'Lab A',
        ),
      ),
      observations: const [],
      normalCount: 1,
      abnormalCount: 0,
    );
    const profile = ProfileSummary(
      patient: FhirPatient(
        id: 'p-1',
        displayName: 'Alex Rivera',
        gender: 'other',
        relationship: 'self',
        provenance: SourceProvenance(
          sourceType: RecordSourceType.manual,
          sourceName: 'Test',
        ),
      ),
      reportCount: 1,
      observationCount: 1,
    );
    String query = 'glucose';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: StatefulBuilder(
          builder: (context, setState) {
            return RecordsScreen(
              activeProfile: profile,
              allEntriesAsync: AsyncValue.data([entry]),
              filteredGroupsAsync: const AsyncValue.data(<RecordMonthGroup>[]),
              filter: RecordsSearchFilter(query: query),
              onQueryChanged: (next) => setState(() => query = next),
              onToggleFlaggedOnly: () {},
              onSourceTypeChanged: (_) {},
              onDateRangeChanged: (_) {},
              onCustomDateRangeChanged: (_, _) {},
              onClearFilters: () {},
              onOpenReport: (_) {},
              onImportPdf: () {},
              onRefresh: () {},
            );
          },
        ),
      ),
    );
    await tester.pump();
    final searchField = find.byKey(const ValueKey('records_search_field'));
    expect(searchField, findsOneWidget);
    await tester.tap(searchField);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(query, isEmpty);
  });

  testWidgets('MetricTrendChart supports Left/Right arrow point selection', (
    tester,
  ) async {
    final d1 = DateTime.utc(2026, 1, 10);
    final d2 = DateTime.utc(2026, 2, 10);
    final p1 = TrendDataPoint(
      observationId: 'o1',
      date: d1,
      value: 92,
      unit: 'mg/dL',
      formattedValue: '92',
      reportedDisplay: '92 mg/dL',
      wasConverted: false,
      status: TrendPointStatus.normal,
      sourceName: 'Lab A',
      sourceType: RecordSourceType.labPdf,
    );
    final p2 = TrendDataPoint(
      observationId: 'o2',
      date: d2,
      value: 108,
      unit: 'mg/dL',
      formattedValue: '108',
      reportedDisplay: '108 mg/dL',
      wasConverted: false,
      status: TrendPointStatus.high,
      sourceName: 'Lab B',
      sourceType: RecordSourceType.labPdf,
    );
    final detail = MetricTrendDetail(
      canonicalCode: 'glucose',
      displayName: 'Glucose',
      panelName: 'Metabolic',
      kind: TrendMetricKind.numeric,
      activeUnit: 'mg/dL',
      availableUnits: const ['mg/dL'],
      timeRange: TrendTimeRange.all,
      allPoints: [p1, p2],
      visiblePoints: [p1, p2],
      bandSegments: const [],
      minX: p1.x,
      maxX: p2.x,
      minY: 80,
      maxY: 120,
      yInterval: 10,
      distinctSourceCount: 2,
      qualitativeReadings: const [],
      unplottedReadings: const [],
      hasMixedUnitSources: false,
    );

    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return MetricTrendChart(
                detail: detail,
                selectedIndex: selected,
                onSelectPoint: (idx) => setState(() => selected = idx),
              );
            },
          ),
        ),
      ),
    );

    final innerSemantics = find.descendant(
      of: find.byKey(const ValueKey('trend_chart_focus')),
      matching: find.byType(Semantics),
    );
    Focus.of(tester.element(innerSemantics.first)).requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selected, 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selected, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(selected, 0);
  });
}
