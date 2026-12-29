import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/storage/compressed_payload_codec.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/storage/database/sqlcipher_loader.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/parsing/data/drift_layout_template_repository.dart';
import 'package:phr/features/parsing/domain/layout_template_models.dart';
import 'package:phr/features/parsing/presentation/learned_templates_controller.dart';
import 'package:phr/features/parsing/presentation/learned_templates_screen.dart';
import 'package:path/path.dart' as p;

import '../../support/host_sqlcipher.dart';
import '../../support/host_zstd_codec.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftLayoutTemplateRepository repository;

  setUpAll(verifyHostSqlCipher);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phr_tpl_ui_');
    db = AppDatabase(
      await openEncryptedExecutor(
        file: File(p.join(tempDir.path, 'templates_ui.db')),
        passphrase: 'template-ui-test-key',
        runInBackground: false,
      ),
    );
    repository = DriftLayoutTemplateRepository(
      db: db,
      payloadCodec: CompressedPayloadCodec(HostZstdCompressionCodec()),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildTestApp() {
    return PhrProviderScope(
      overrides: [
        layoutTemplateRepositoryPortProvider.overrideWithValue(repository),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: LearnedTemplatesScreen(),
      ),
    );
  }

  testWidgets(
    'shows the load failure with a Retry button as soon as a stored template cannot be decoded',
    (tester) async {
      await db
          .into(db.layoutTemplates)
          .insert(
            LayoutTemplatesCompanion.insert(
              id: 'corrupt-vendor',
              vendorName: 'Corrupt Labs',
              layoutHash: 'corrupt-vendor-key',
              templatePayload: Uint8List.fromList([1, 2, 3, 4]),
              updatedAt: 0,
            ),
          );

      await tester.pumpWidget(buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.byType(LoadingIndicator), findsNothing);
      expect(find.text('Corrupt Labs'), findsNothing);
    },
  );

  testWidgets(
    'displays vendor cards with nested page layouts, removes individual page layouts, resets vendors, and resets all',
    (tester) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('No learned lab templates yet'), findsOneWidget);
      expect(find.text('Reset All'), findsNothing);

      final questChem = LearnedPageTemplate(
        pageLayoutHash: '11112222333344445555666677778888',
        delimiter: TemplateDelimiter.pipe,
        expectedColumnCount: 4,
        headerColumns: const ['test', 'result', 'unit', 'reference'],
        columnBuckets: const [1, 4, 6, 8],
        columnMapping: const TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          unitColumn: 2,
          referenceColumn: 3,
        ),
        confirmedCount: 1,
        updatedAt: DateTime.utc(2026, 4, 1),
      );
      final questUrine = LearnedPageTemplate(
        pageLayoutHash: '99990000aaaabbbbccccddddeeeeffff',
        delimiter: TemplateDelimiter.pipe,
        expectedColumnCount: 2,
        headerColumns: const ['parameter', 'result'],
        columnBuckets: const [1, 7],
        columnMapping: const TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
        ),
        confirmedCount: 1,
        updatedAt: DateTime.utc(2026, 4, 1),
      );
      final labCorpPage = LearnedPageTemplate(
        pageLayoutHash: 'aaaabbbbccccddddeeeeffff00001111',
        delimiter: TemplateDelimiter.multiSpace,
        expectedColumnCount: 3,
        headerColumns: const ['analyte', 'value', 'units'],
        columnBuckets: const [1, 5, 8],
        columnMapping: const TemplateColumnMapping(
          labelColumn: 0,
          valueColumn: 1,
          unitColumn: 2,
        ),
        confirmedCount: 1,
        updatedAt: DateTime.utc(2026, 4, 2),
      );

      await repository.upsertVendorPageTemplates(
        vendorSignature: 'quest diagnostics',
        vendorName: 'Quest Diagnostics',
        pageTemplates: [questChem],
        updatedAt: DateTime.utc(2026, 4, 1),
      );
      await repository.upsertVendorPageTemplates(
        vendorSignature: 'quest diagnostics',
        vendorName: 'Quest Diagnostics',
        pageTemplates: [questUrine],
        updatedAt: DateTime.utc(2026, 4, 1, 12),
      );
      await repository.upsertVendorPageTemplates(
        vendorSignature: 'labcorp',
        vendorName: 'LabCorp',
        pageTemplates: [labCorpPage],
        updatedAt: DateTime.utc(2026, 4, 2),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Quest Diagnostics'), findsOneWidget);
      expect(find.text('LabCorp'), findsOneWidget);
      expect(find.textContaining('2 page layouts'), findsOneWidget);
      expect(find.textContaining('1 page layout'), findsOneWidget);
      expect(find.text('test | result | unit | reference'), findsOneWidget);
      expect(find.text('parameter | result'), findsOneWidget);
      expect(find.text('analyte | value | units'), findsOneWidget);
      expect(find.text('Reset All'), findsOneWidget);

      // Remove 1 page layout ('parameter | result') from Quest Diagnostics.
      await tester.tap(find.byTooltip('Remove page layout').last);
      await tester.pumpAndSettle();
      expect(find.text('Remove Page Layout'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();

      expect(find.text('parameter | result'), findsNothing);
      expect(find.text('Quest Diagnostics'), findsOneWidget);
      expect(find.text('test | result | unit | reference'), findsOneWidget);
      expect(find.textContaining('2 page layouts'), findsNothing);

      // Reset LabCorp vendor via its Reset vendor button.
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'LabCorp'),
          matching: find.byTooltip('Reset vendor'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reset Vendor Templates'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
      await tester.pumpAndSettle();

      expect(find.text('LabCorp'), findsNothing);
      expect(find.text('Quest Diagnostics'), findsOneWidget);
      final afterVendorReset =
          (await repository.listAllVendors()
                  as Success<List<VendorLayoutTemplates>>)
              .value;
      expect(afterVendorReset, hasLength(1));
      expect(afterVendorReset.single.vendorName, equals('Quest Diagnostics'));
      expect(afterVendorReset.single.pageTemplates, hasLength(1));

      // Reset All via confirmation dialog.
      await tester.tap(find.text('Reset All'));
      await tester.pumpAndSettle();
      expect(find.text('Reset All Templates'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reset All'));
      await tester.pumpAndSettle();

      expect(find.text('No learned lab templates yet'), findsOneWidget);
      final afterResetAll =
          (await repository.listAllVendors()
                  as Success<List<VendorLayoutTemplates>>)
              .value;
      expect(afterResetAll, isEmpty);
    },
  );
}
