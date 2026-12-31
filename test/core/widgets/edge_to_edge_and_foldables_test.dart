import 'dart:typed_data';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/app_shell.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/fhir/fhir_provenance.dart';
import 'package:phr/core/fhir/fhir_record_repository.dart';
import 'package:phr/core/fhir/fhir_resources.dart';
import 'package:phr/core/fhir/fhir_types.dart';
import 'package:phr/core/normalization/metric_normalizer.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/core/widgets/adaptive_layout.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/backup/presentation/restore_backup_screen.dart';
import 'package:phr/features/explanations/domain/lab_test_knowledge.dart';
import 'package:phr/features/explanations/presentation/explanations_controller.dart';
import 'package:phr/features/explanations/presentation/result_explanation_sheet.dart';
import 'package:phr/features/import/presentation/observation_check_page.dart';
import 'package:phr/features/import/presentation/observation_edit_form.dart';
import 'package:phr/features/import/presentation/observation_editor_sheet.dart';
import 'package:phr/features/import/presentation/pdf_import_controller.dart';
import 'package:phr/features/import/presentation/source_page_inspector_sheet.dart';
import 'package:phr/features/import/presentation/source_page_view.dart';
import 'package:phr/features/ingestion/domain/pdf_document_models.dart';
import 'package:phr/features/parsing/domain/parsed_report_draft.dart';
import 'package:phr/features/profiles/domain/profile_models.dart';
import 'package:phr/features/profiles/presentation/onboarding_profile_screen.dart';
import 'package:phr/features/profiles/presentation/profile_editor_dialog.dart';
import 'package:phr/features/records/domain/records_models.dart';
import 'package:phr/features/records/domain/records_service.dart';
import 'package:phr/features/records/presentation/active_profile_card.dart';
import 'package:phr/features/records/presentation/metrics_to_watch_card.dart';
import 'package:phr/features/records/presentation/overview_screen.dart';
import 'package:phr/features/records/presentation/records_screen.dart';
import 'package:phr/features/records/presentation/retained_pdf_viewer_sheet.dart';
import 'package:phr/features/security/domain/app_lock_models.dart';
import 'package:phr/features/security/presentation/app_lock_controller.dart';
import 'package:phr/features/security/presentation/app_lock_screen.dart';
import 'package:phr/features/security/presentation/pin_entry_view.dart';
import 'package:phr/features/trends/domain/trend_models.dart';
import 'package:phr/features/trends/presentation/metric_trend_detail_screen.dart';
import 'package:phr/features/trends/presentation/trends_controller.dart';
import 'package:phr/features/trends/presentation/trends_screen.dart';

class _FixedAppLockController extends AppLockController {
  _FixedAppLockController(this._state);
  final AppLockState _state;

  @override
  Future<AppLockState> build() async => _state;
}

class _FixedPendingRestore extends PendingRestoreNotifier {
  _FixedPendingRestore(this._entry);
  final AutoBackupEntry? _entry;

  @override
  AutoBackupEntry? build() => _entry;
}

class _SeededPdfImportController extends PdfImportController {
  _SeededPdfImportController(this._initial);
  final PdfImportState _initial;

  @override
  PdfImportState build() => _initial;

  @override
  Future<Result<RenderedPagePreview>> renderSourcePage(int pageNumber) async {
    return Success(
      RenderedPagePreview(
        pageNumber: pageNumber,
        width: 2,
        height: 2,
        rgbaBytes: Uint8List.fromList(List<int>.filled(16, 255)),
      ),
    );
  }
}

class _NoopFhirRepository implements FhirRecordRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubRecordsService extends RecordsService {
  _StubRecordsService()
    : super(
        recordRepository: _NoopFhirRepository(),
        metricNormalizer: MetricNormalizer(),
      );

  @override
  Future<Result<RetainedPdfDocument>> loadRetainedPdf(
    FhirDiagnosticReport report,
  ) async {
    return Success(
      RetainedPdfDocument(
        fileName: 'lab.pdf',
        sizeBytes: 1024,
        pageCount: 2,
        pdfBytes: Uint8List.fromList(const [1, 2, 3]),
      ),
    );
  }

  @override
  Future<Result<RenderedPagePreview>> renderRetainedPdfPage({
    required Uint8List pdfBytes,
    required int pageNumber,
    int targetDpi = 150,
  }) async {
    return Success(
      RenderedPagePreview(
        pageNumber: pageNumber,
        width: 2,
        height: 2,
        rgbaBytes: Uint8List.fromList(List<int>.filled(16, 255)),
      ),
    );
  }
}

class _StubLabTestKnowledge implements LabTestKnowledgeRepository {
  @override
  Map<String, String> get loincToPageMap => const {};

  @override
  Future<LabTestEntry?> forLoinc(String code) async => LabTestEntry(
    pageId: '1',
    title: 'Glucose',
    url: Uri.parse('https://medlineplus.gov/lab-tests/blood-glucose-test/'),
    lastUpdated: DateTime.utc(2026, 1, 1),
    whatIsIt: 'Measures glucose in your blood. ' * 20,
    usedFor: 'Screens for diabetes and monitors treatment. ' * 20,
    resultsMean: 'High results may suggest elevated blood sugar. ' * 30,
  );
}

const _sampleProfile = ProfileSummary(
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

const _sampleDocument = IngestedPdfDocument(
  fileName: 'lab_report.pdf',
  sha256: 'abc123',
  sizeBytes: 2048,
  pages: [
    IngestedPdfPage(
      pageNumber: 1,
      width: 612,
      height: 792,
      fullText: 'Glucose 108 mg/dL',
      blocks: [],
      isLikelyScanned: false,
    ),
  ],
);

const _sampleObsDraft = ExtractedObservationDraft(
  id: 'obs-1',
  rawLabel: 'Glucose',
  numericValue: 108,
  unit: 'mg/dL',
  confidence: 0.6,
  sourcePage: 1,
  sourceSnippet: 'Glucose 108 mg/dL',
  needsReview: true,
);

const _sampleDraft = ParsedReportDraft(
  reportTitle: 'Metabolic Panel',
  vendorName: 'Lab A',
  observations: [_sampleObsDraft],
  strategyUsed: ExtractionStrategy.heuristic,
  overallConfidence: 0.6,
);

final _sampleReport = FhirDiagnosticReport(
  id: 'r-1',
  patientId: 'p-1',
  title: 'Metabolic Panel',
  effectiveDateTime: DateTime.utc(2026, 10, 1),
  observationIds: const ['o-1'],
  attachmentSha256: 'abc123',
  provenance: const SourceProvenance(
    sourceType: RecordSourceType.labPdf,
    sourceName: 'Lab A',
  ),
);

final _sampleIndexedObs = IndexedObservation(
  observation: FhirObservation(
    id: 'o-1',
    patientId: 'p-1',
    code: const FhirCodeableConcept(text: 'Glucose'),
    effectiveDateTime: DateTime.utc(2026, 10, 1),
    valueQuantity: const FhirQuantity(value: 108, unit: 'mg/dL'),
    referenceRange: const [
      FhirReferenceRange(
        low: FhirQuantity(value: 70, unit: 'mg/dL'),
        high: FhirQuantity(value: 99, unit: 'mg/dL'),
      ),
    ],
    provenance: const SourceProvenance(
      sourceType: RecordSourceType.labPdf,
      sourceName: 'Lab A',
    ),
  ),
  canonicalCode: '2345-7',
  canonicalDisplayName: 'Glucose',
  normalizedValue: 108,
  normalizedUnit: 'mg/dL',
  normalizedRefLow: 70,
  normalizedRefHigh: 99,
  interpretation: ObservationInterpretation.high,
);

final _sampleTrendOverview = TrendsOverviewData(
  panels: [
    TrendPanelGroup(
      panelName: 'Metabolic',
      metrics: [
        TrendMetricCardData(
          canonicalCode: '2345-7',
          displayName: 'Glucose',
          panelName: 'Metabolic',
          kind: TrendMetricKind.numeric,
          formattedLatestValue: '108',
          latestUnit: 'mg/dL',
          latestDate: DateTime.utc(2026, 10, 1),
          readingCount: 1,
          isFlagged: true,
          isSingleReading: true,
          latestInterpretation: ObservationInterpretation.high,
        ),
      ],
    ),
  ],
  totalMetricCount: 1,
  flaggedMetricCount: 1,
);

const _lockedState = AppLockState(
  isLockEnabled: true,
  isLocked: true,
  biometricsEnabled: false,
  biometricsAvailable: false,
  autoLockTimeout: AutoLockTimeout.oneMinute,
  failedAttempts: 0,
);

void _setViewport(
  WidgetTester tester, {
  required Size size,
  FakeViewPadding padding = FakeViewPadding.zero,
  FakeViewPadding viewInsets = FakeViewPadding.zero,
  List<DisplayFeature> displayFeatures = const [],
}) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  tester.view.viewInsets = viewInsets;
  tester.view.displayFeatures = displayFeatures;
  addTearDown(() {
    tester.view.resetDisplayFeatures();
    tester.view.resetViewInsets();
    tester.view.resetViewPadding();
    tester.view.resetPadding();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('System bar icon brightness and contrast enforcement', () {
    test('AppTheme sets explicit nav bar brightness and keeps scrim on', () {
      for (final light in [AppTheme.light(), AppTheme.highContrastLight()]) {
        final style = light.appBarTheme.systemOverlayStyle!;
        expect(style.systemNavigationBarIconBrightness, Brightness.dark);
        expect(style.statusBarIconBrightness, Brightness.dark);
        expect(style.systemNavigationBarContrastEnforced, isTrue);
      }
      for (final dark in [AppTheme.dark(), AppTheme.highContrastDark()]) {
        final style = dark.appBarTheme.systemOverlayStyle!;
        expect(style.systemNavigationBarIconBrightness, Brightness.light);
        expect(style.statusBarIconBrightness, Brightness.light);
        expect(style.systemNavigationBarContrastEnforced, isTrue);
      }
    });

    for (final brightness in Brightness.values) {
      final expectedIconBrightness = brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark;

      testWidgets(
        'Non-AppBar screens set explicit nav bar icons (${brightness.name})',
        (tester) async {
          _setViewport(tester, size: const Size(400, 860));
          final theme = brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light();

          final screens = <Widget>[
            const OnboardingProfileScreen(),
            const AppLockScreen(),
            const RestoreBackupScreen(),
          ];

          for (final screen in screens) {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  appLockControllerProvider.overrideWith(
                    () => _FixedAppLockController(_lockedState),
                  ),
                  pendingRestoreProvider.overrideWith(
                    () => _FixedPendingRestore(null),
                  ),
                ],
                child: MaterialApp(
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: theme,
                  home: screen,
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));

            final regions = tester
                .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
                  find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
                );
            expect(regions, isNotEmpty, reason: '${screen.runtimeType}');
            final style = regions.first.value;
            expect(
              style.systemNavigationBarIconBrightness,
              expectedIconBrightness,
              reason: '${screen.runtimeType}',
            );
            expect(
              style.systemNavigationBarContrastEnforced,
              isTrue,
              reason: '${screen.runtimeType}',
            );
          }
        },
      );
    }

    testWidgets(
      'AppShell disables nav scrim only for docked NavigationBar and keeps it on for NavigationRail',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/overview',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) => AppShell(navigationShell: shell),
              branches: [
                for (final path in [
                  '/overview',
                  '/records',
                  '/trends',
                  '/settings',
                ])
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: path,
                        builder: (_, _) => Scaffold(body: Text(path)),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        );

        _setViewport(
          tester,
          size: const Size(400, 860),
          padding: const FakeViewPadding(top: 24, bottom: 48),
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NavigationBar), findsOneWidget);
        final barRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find
              .ancestor(
                of: find.byType(NavigationBar),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .first,
        );
        expect(
          barRegion.value.systemNavigationBarIconBrightness,
          Brightness.dark,
        );
        expect(barRegion.value.systemNavigationBarContrastEnforced, isFalse);

        _setViewport(
          tester,
          size: const Size(800, 600),
          padding: const FakeViewPadding(
            left: 56,
            top: 24,
            right: 48,
            bottom: 48,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        final railRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find
              .ancestor(
                of: find.byType(NavigationRail),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .first,
        );
        expect(
          railRegion.value.systemNavigationBarIconBrightness,
          Brightness.dark,
        );
        expect(railRegion.value.systemNavigationBarContrastEnforced, isTrue);
      },
    );
  });

  group('Modal bottom sheet top and bottom safe-area insets', () {
    Future<void> openSheet(
      WidgetTester tester, {
      required Future<void> Function(BuildContext context) show,
      List<dynamic> overrides = const [],
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides.cast(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  key: const ValueKey('open_sheet'),
                  onPressed: () => show(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_sheet')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    testWidgets(
      'ObservationEditorSheet clears 3-button nav when closed and does not double-pad when keyboard opens',
      (tester) async {
        _setViewport(
          tester,
          size: const Size(400, 800),
          padding: const FakeViewPadding(top: 32, bottom: 48),
        );
        await openSheet(
          tester,
          show: (ctx) => showObservationEditorSheet(ctx, pageCount: 2),
        );

        final sheetTop = tester.getTopLeft(find.byType(BottomSheet)).dy;
        expect(sheetTop, greaterThanOrEqualTo(32));
        final closedScroll = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect((closedScroll.padding! as EdgeInsets).bottom, 48 + 24);

        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        tester.view.padding = const FakeViewPadding(top: 32, bottom: 48);
        await tester.pumpAndSettle();

        final openScroll = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect((openScroll.padding! as EdgeInsets).bottom, 300 + 24);
      },
    );

    testWidgets(
      'ProfileEditorSheet clears 3-button nav when closed and does not double-pad when keyboard opens',
      (tester) async {
        _setViewport(
          tester,
          size: const Size(400, 800),
          padding: const FakeViewPadding(top: 32, bottom: 48),
        );
        await openSheet(tester, show: showProfileEditorSheet);

        final closedScroll = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect((closedScroll.padding! as EdgeInsets).bottom, 48 + 24);

        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        tester.view.padding = const FakeViewPadding(top: 32, bottom: 0);
        await tester.pumpAndSettle();

        final openScroll = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect((openScroll.padding! as EdgeInsets).bottom, 300 + 24);
      },
    );

    testWidgets(
      'SourcePageInspectorSheet and RetainedPdfViewerSheet clear top cutout and bottom 3-button nav',
      (tester) async {
        _setViewport(
          tester,
          size: const Size(400, 800),
          padding: const FakeViewPadding(top: 32, bottom: 48),
        );

        await openSheet(
          tester,
          show: (ctx) => showSourcePageInspectorSheet(
            ctx,
            document: _sampleDocument,
            renderPage: (_) async => Success(
              RenderedPagePreview(
                pageNumber: 1,
                width: 2,
                height: 2,
                rgbaBytes: Uint8List.fromList(List<int>.filled(16, 255)),
              ),
            ),
          ),
        );
        expect(
          tester.getTopLeft(find.byType(BottomSheet)).dy,
          greaterThanOrEqualTo(32),
        );
        expect(
          tester.getBottomLeft(find.byType(SourcePageView)).dy,
          lessThanOrEqualTo(800 - 48 - 16),
        );

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        final stubRecords = _StubRecordsService();
        await openSheet(
          tester,
          show: (ctx) => showRetainedPdfViewerSheet(
            ctx,
            report: _sampleReport,
            recordsService: stubRecords,
          ),
        );
        expect(
          tester.getTopLeft(find.byType(BottomSheet)).dy,
          greaterThanOrEqualTo(32),
        );
        final sheetPadding = tester
            .widgetList<Padding>(
              find.descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Padding),
              ),
            )
            .where(
              (w) => w.padding == const EdgeInsets.fromLTRB(16, 0, 16, 64),
            );
        expect(sheetPadding, isNotEmpty);
      },
    );

    testWidgets(
      'ResultExplanationSheet and MetricTrendDetailScreen inspect sheet respect top safe area',
      (tester) async {
        _setViewport(
          tester,
          size: const Size(400, 720),
          padding: const FakeViewPadding(top: 40, bottom: 48),
        );
        await openSheet(
          tester,
          overrides: [
            labTestKnowledgePortProvider.overrideWith(
              (ref) async => _StubLabTestKnowledge(),
            ),
          ],
          show: (ctx) => showResultExplanationSheet(ctx, _sampleIndexedObs),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byType(BottomSheet)).dy,
          greaterThanOrEqualTo(40),
        );

        final d1 = DateTime.utc(2026, 1, 10);
        final p1 = TrendDataPoint(
          observationId: 'o-1',
          date: d1,
          value: 108,
          unit: 'mg/dL',
          formattedValue: '108',
          reportedDisplay: '108 mg/dL',
          wasConverted: false,
          status: TrendPointStatus.high,
          sourceName: 'Lab A',
          sourceType: RecordSourceType.labPdf,
          reportId: 'r-1',
          reportTitle: 'Metabolic Panel',
        );
        final detail = MetricTrendDetail(
          canonicalCode: '2345-7',
          displayName: 'Glucose',
          panelName: 'Metabolic',
          kind: TrendMetricKind.numeric,
          activeUnit: 'mg/dL',
          availableUnits: const ['mg/dL'],
          timeRange: TrendTimeRange.all,
          allPoints: [p1],
          visiblePoints: [p1],
          bandSegments: const [],
          minX: p1.x,
          maxX: p1.x + 1,
          minY: 70,
          maxY: 130,
          yInterval: 10,
          distinctSourceCount: 1,
          qualitativeReadings: const [],
          unplottedReadings: const [],
          hasMixedUnitSources: false,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              metricTrendDetailProvider.overrideWith(
                (ref, args) async => detail,
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.light(),
              home: MetricTrendDetailScreen(
                profileId: 'p-1',
                canonicalCode: '2345-7',
                onOpenReport: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final readingRow = find.byKey(const ValueKey('trend_reading_row_o-1'));
        await tester.ensureVisible(readingRow);
        await tester.pumpAndSettle();
        await tester.tap(readingRow);
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(find.byType(BottomSheet)).dy,
          greaterThanOrEqualTo(40),
        );
        final sheetRoute = ModalRoute.of(
          tester.element(find.byType(BottomSheet)),
        );
        expect(sheetRoute, isA<ModalBottomSheetRoute<void>>());
        expect(
          (sheetRoute! as ModalBottomSheetRoute<void>).useSafeArea,
          isTrue,
        );
      },
    );
  });

  group('Landscape cutout and NavigationRail insets', () {
    testWidgets(
      'AppShell removes left inset from branch content so rail mode does not double-inset',
      (tester) async {
        _setViewport(
          tester,
          size: const Size(800, 600),
          padding: const FakeViewPadding(
            left: 56,
            top: 24,
            right: 48,
            bottom: 48,
          ),
        );
        EdgeInsets? branchPadding;
        final router = GoRouter(
          initialLocation: '/overview',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) => AppShell(navigationShell: shell),
              branches: [
                for (final path in [
                  '/overview',
                  '/records',
                  '/trends',
                  '/settings',
                ])
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: path,
                        builder: (context, _) {
                          branchPadding = MediaQuery.paddingOf(context);
                          return const Scaffold(body: Text('Branch'));
                        },
                      ),
                    ],
                  ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(find.byType(NavigationRail)).dx,
          greaterThanOrEqualTo(56),
        );
        expect(branchPadding, isNotNull);
        expect(branchPadding!.left, 0);
        expect(branchPadding!.right, 48);
        expect(branchPadding!.bottom, 48);
      },
    );

    testWidgets(
      'OverviewScreen, TrendsScreen, RecordsScreen, and ReadableWidthContainer apply horizontal and bottom insets',
      (tester) async {
        _setViewport(
          tester,
          size: const Size(760, 500),
          padding: const FakeViewPadding(
            left: 56,
            top: 24,
            right: 48,
            bottom: 48,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: OverviewScreen(
              activeProfile: _sampleProfile,
              metricsAsync: const AsyncValue.data([]),
              onSwitchProfile: () {},
              onExport: () {},
              onSeeAllRecords: () {},
              onSeeTrends: () {},
              onImportPdf: () {},
            ),
          ),
        );
        await tester.pump();
        final overviewList = tester.widget<ListView>(find.byType(ListView));
        expect(
          overviewList.padding,
          const EdgeInsets.fromLTRB(16 + 56, 8, 16 + 48, 96 + 48),
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: TrendsScreen(
              activeProfile: _sampleProfile,
              overviewAsync: AsyncValue.data(_sampleTrendOverview),
              filter: TrendFilterMode.all,
              onFilterChanged: (_) {},
              onOpenMetric: (_) {},
              onRefresh: () {},
            ),
          ),
        );
        await tester.pump();
        final trendScroll = tester
            .widgetList<SliverPadding>(find.byType(SliverPadding))
            .last;
        expect(
          trendScroll.padding,
          const EdgeInsets.fromLTRB(16 + 56, 0, 16 + 48, 24 + 48),
        );

        final entry = RecordTimelineEntry(
          report: _sampleReport,
          observations: const [],
          normalCount: 1,
          abnormalCount: 0,
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: RecordsScreen(
              activeProfile: _sampleProfile,
              allEntriesAsync: AsyncValue.data([entry]),
              filteredGroupsAsync: AsyncValue.data([
                RecordMonthGroup(
                  year: 2026,
                  month: 10,
                  label: 'October 2026',
                  entries: [entry],
                ),
              ]),
              filter: const RecordsSearchFilter(),
              onQueryChanged: (_) {},
              onToggleFlaggedOnly: () {},
              onSourceTypeChanged: (_) {},
              onDateRangeChanged: (_) {},
              onCustomDateRangeChanged: (_, _) {},
              onClearFilters: () {},
              onOpenReport: (_) {},
              onImportPdf: () {},
              onRefresh: () {},
            ),
          ),
        );
        await tester.pump();
        final recordsList = tester.widget<ListView>(find.byType(ListView));
        expect(
          recordsList.padding,
          const EdgeInsets.fromLTRB(16 + 56, 4, 16 + 48, 96 + 48),
        );
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('records_search_field')))
              .dx,
          16 + 56,
        );
        expect(
          tester
              .getTopRight(find.byKey(const ValueKey('records_search_field')))
              .dx,
          760 - (16 + 48),
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: const Scaffold(
              body: ReadableWidthContainer(
                child: SizedBox(
                  key: ValueKey('rw_child'),
                  width: double.infinity,
                  height: 40,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final rwRect = tester.getRect(find.byKey(const ValueKey('rw_child')));
        expect(rwRect.left, 56);
        expect(rwRect.right, 760 - 48);
      },
    );
  });

  group('Foldable postures', () {
    testWidgets(
      'ListDetailPane aligns split gap to vertical hinge beside NavigationRail and left cutout',
      (tester) async {
        const hinge = DisplayFeature(
          bounds: Rect.fromLTWH(390, 0, 20, 900),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureHalfOpened,
        );

        for (final leftPadding in [0.0, 48.0]) {
          _setViewport(
            tester,
            size: const Size(800, 900),
            padding: FakeViewPadding(left: leftPadding),
            displayFeatures: const [hinge],
          );

          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.light(),
              home: Scaffold(
                body: Row(
                  children: [
                    SafeArea(
                      right: false,
                      child: NavigationRail(
                        selectedIndex: 0,
                        onDestinationSelected: (_) {},
                        destinations: const [
                          NavigationRailDestination(
                            icon: Icon(Icons.home_outlined),
                            label: Text('Home'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.list_outlined),
                            label: Text('List'),
                          ),
                        ],
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    const Expanded(
                      child: ListDetailPane(
                        listPane: SizedBox.expand(key: ValueKey('split_list')),
                        detailPane: SizedBox.expand(
                          key: ValueKey('split_detail'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.getRect(find.byKey(const ValueKey('split_list'))).right,
            390.0,
            reason: 'leftPadding=$leftPadding',
          );
          expect(
            tester.getRect(find.byKey(const ValueKey('split_detail'))).left,
            410.0,
            reason: 'leftPadding=$leftPadding',
          );
        }
      },
    );

    testWidgets('OverviewScreen aligns two columns around a vertical hinge', (
      tester,
    ) async {
      const hinge = DisplayFeature(
        bounds: Rect.fromLTWH(390, 0, 20, 900),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureHalfOpened,
      );
      _setViewport(
        tester,
        size: const Size(800, 900),
        displayFeatures: const [hinge],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
          home: OverviewScreen(
            activeProfile: _sampleProfile,
            metricsAsync: const AsyncValue.data([]),
            onSwitchProfile: () {},
            onExport: () {},
            onSeeAllRecords: () {},
            onSeeTrends: () {},
            onImportPdf: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byType(ActiveProfileCard)).right,
        lessThanOrEqualTo(390.0),
      );
      expect(
        tester.getRect(find.byType(MetricsToWatchCard)).left,
        greaterThanOrEqualTo(410.0),
      );
    });

    testWidgets(
      'ObservationCheckPage supports tabletop horizontal fold and book vertical fold',
      (tester) async {
        const horizontalHinge = DisplayFeature(
          bounds: Rect.fromLTWH(0, 440, 800, 20),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureHalfOpened,
        );
        _setViewport(
          tester,
          size: const Size(800, 900),
          displayFeatures: const [horizontalHinge],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              pdfImportControllerProvider.overrideWith(
                () => _SeededPdfImportController(
                  const PdfImportState(
                    stage: PdfImportStage.reviewing,
                    document: _sampleDocument,
                    draft: _sampleDraft,
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.light(),
              home: Builder(
                builder: (context) => TextButton(
                  key: const ValueKey('open_check'),
                  onPressed: () => openObservationCheckPage(
                    context,
                    observationId: _sampleObsDraft.id,
                    document: _sampleDocument,
                  ),
                  child: const Text('Check'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('open_check')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          tester.getRect(find.byType(SourcePageView)).bottom,
          lessThanOrEqualTo(440.0),
        );
        expect(
          tester.getRect(find.byType(ObservationEditForm)).top,
          greaterThanOrEqualTo(460.0),
        );
        expect(
          tester.getRect(find.widgetWithText(FilledButton, 'Save')).top,
          greaterThanOrEqualTo(460.0),
        );

        const verticalHinge = DisplayFeature(
          bounds: Rect.fromLTWH(390, 0, 20, 900),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureHalfOpened,
        );
        tester.view.displayFeatures = const [verticalHinge];
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          tester.getRect(find.byType(SourcePageView)).right,
          lessThanOrEqualTo(390.0),
        );
        expect(
          tester.getRect(find.byType(ObservationEditForm)).left,
          greaterThanOrEqualTo(410.0),
        );
        expect(
          tester.getRect(find.widgetWithText(FilledButton, 'Save')).left,
          greaterThanOrEqualTo(410.0),
        );
      },
    );

    testWidgets(
      'AppLockScreen avoids vertical hinge via DisplayFeatureSubScreen',
      (tester) async {
        const hinge = DisplayFeature(
          bounds: Rect.fromLTWH(390, 0, 20, 900),
          type: DisplayFeatureType.hinge,
          state: DisplayFeatureState.postureHalfOpened,
        );
        _setViewport(
          tester,
          size: const Size(800, 900),
          displayFeatures: const [hinge],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLockControllerProvider.overrideWith(
                () => _FixedAppLockController(_lockedState),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AppTheme.light(),
              home: const AppLockScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getRect(find.byType(PinEntryView)).right,
          lessThanOrEqualTo(390.0),
        );
        for (final digit in ['1', '5', '9', '0']) {
          expect(
            tester.getRect(find.text(digit)).right,
            lessThanOrEqualTo(390.0),
            reason: 'digit $digit must stay left of hinge',
          );
        }
      },
    );
  });
}
