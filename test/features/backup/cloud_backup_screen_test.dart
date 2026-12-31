import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/backup/presentation/cloud_backup_screen.dart';
import 'package:phr/features/backup/presentation/restore_backup_screen.dart';

import '../../support/fake_auto_backup_service.dart';

const _summary = BackupRestoreSummary(
  profilesImported: 0,
  profilesSkipped: 0,
  reportsImported: 1,
  reportsSkipped: 0,
  observationsImported: 1,
  observationsSkipped: 0,
  attachmentsRestored: 0,
  attachmentsSkipped: 0,
);

final _earlier = AutoBackupEntry(
  path: '/b/${Brand.fileSlug}-earlier-1.phrbackup',
  createdAt: DateTime(2026, 12, 18, 12),
  sizeBytes: 100,
);

Future<void> _pump(
  WidgetTester tester,
  FakeAutoBackupService? service, {
  VoidCallback? onDataImported,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [autoBackupServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CloudBackupScreen(onDataImported: onDataImported),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mismatched passphrases show an error and store nothing', (
    tester,
  ) async {
    final service = FakeAutoBackupService();
    await _pump(tester, service);

    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_passphrase')),
      'correct horse',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_confirm')),
      'different one',
    );
    await tester.tap(find.byKey(const ValueKey('auto_backup_save')));
    await tester.pumpAndSettle();

    expect(find.text('The passphrases do not match.'), findsOneWidget);
    expect(service.storedPassphrase, isNull);
  });

  testWidgets('saving without a service shows the failure message', (
    tester,
  ) async {
    await _pump(tester, null);

    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_passphrase')),
      'correct horse',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_confirm')),
      'correct horse',
    );
    await tester.tap(find.byKey(const ValueKey('auto_backup_save')));
    await tester.pumpAndSettle();

    expect(find.text('Automatic backup is not available.'), findsOneWidget);
  });

  testWidgets('Delete backup confirms then removes the current file', (
    tester,
  ) async {
    final service = FakeAutoBackupService(
      passphraseSet: true,
      current: const AutoBackupEntry(
        path: '/b/${Brand.fileSlug}.phrbackup',
        createdAt: null,
        sizeBytes: 10,
      ),
    );
    await _pump(tester, service);

    await tester.tap(find.byKey(const ValueKey('auto_backup_delete')));
    await tester.pumpAndSettle();
    expect(service.current, isNotNull);

    await tester.tap(find.byKey(const ValueKey('auto_backup_delete_confirm')));
    await tester.pumpAndSettle();

    expect(service.current, isNull);
    expect(find.byKey(const ValueKey('auto_backup_delete')), findsNothing);
  });

  testWidgets('earlier backup Delete asks first and Cancel keeps the row', (
    tester,
  ) async {
    final service = FakeAutoBackupService(
      passphraseSet: true,
      earlier: [_earlier],
    );
    await _pump(tester, service);

    await tester.tap(
      find.byKey(const ValueKey('auto_backup_earlier_0_delete')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete this backup?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Backup from 18 Dec 2026'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('auto_backup_earlier_0_delete')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('auto_backup_earlier_delete_confirm')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backup from 18 Dec 2026'), findsNothing);
  });

  testWidgets('earlier backup restores with Merge by default', (tester) async {
    var imported = 0;
    final service = FakeAutoBackupService(
      passphraseSet: true,
      earlier: [_earlier],
      restoreResult: const Success(_summary),
    );
    await _pump(tester, service, onDataImported: () => imported++);

    expect(find.text('Backup from 18 Dec 2026'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('auto_backup_earlier_0_restore')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('auto_backup_restore_passphrase')),
      'old passphrase',
    );
    await tester.tap(find.byKey(const ValueKey('auto_backup_restore_confirm')));
    await tester.pumpAndSettle();

    expect(service.restoredMode, BackupRestoreMode.mergeKeepExisting);
    expect(service.restoredPassphrase, 'old passphrase');
    expect(imported, 1);
    expect(find.text('Earlier backups'), findsNothing);
  });

  testWidgets('wrong earlier passphrase shows the passphrase message', (
    tester,
  ) async {
    final service = FakeAutoBackupService(
      passphraseSet: true,
      earlier: [_earlier],
      restoreResult: const Failure(AuthFailure('bad')),
    );
    await _pump(tester, service);

    await tester.tap(
      find.byKey(const ValueKey('auto_backup_earlier_0_restore')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('auto_backup_restore_confirm')));
    await tester.pumpAndSettle();

    expect(
      find.text("That passphrase doesn't open this backup"),
      findsOneWidget,
    );
  });

  testWidgets('earlier row buttons are disabled while a restore runs', (
    tester,
  ) async {
    final gate = Completer<void>();
    final service = FakeAutoBackupService(
      passphraseSet: true,
      earlier: [_earlier],
      restoreResult: const Success(_summary),
    )..restoreGate = gate;
    await _pump(tester, service);

    await tester.tap(
      find.byKey(const ValueKey('auto_backup_earlier_0_restore')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('auto_backup_restore_confirm')));
    await tester.pump();

    TextButton button(String key) =>
        tester.widget<TextButton>(find.byKey(ValueKey(key)));
    expect(button('auto_backup_earlier_0_restore').onPressed, isNull);
    expect(button('auto_backup_earlier_0_delete').onPressed, isNull);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Earlier backups'), findsNothing);
  });

  testWidgets('size warning shows when overAndroidLimit', (tester) async {
    await _pump(tester, FakeAutoBackupService(overAndroidLimit: true));

    expect(
      find.byKey(const ValueKey('auto_backup_size_warning')),
      findsOneWidget,
    );
    expect(
      find.text(
        "Backup is larger than Android's 25 MB limit, so Android won't upload it.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('open backup settings button hidden on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pump(tester, FakeAutoBackupService());

    expect(
      find.byKey(const ValueKey('auto_backup_open_settings')),
      findsNothing,
    );
    expect(
      find.text('Settings › your name › iCloud › iCloud Backup'),
      findsOneWidget,
    );
  });

  testWidgets(
    'RestoreBackupScreen disables actions during restore and shows generic error on failure',
    (tester) async {
      final gate = Completer<void>();
      final service = _GatedRestoreService(gate);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            autoBackupServiceProvider.overrideWithValue(service),
            initialPendingRestoreProvider.overrideWithValue(
              const AutoBackupEntry(
                path: '/b/x',
                createdAt: null,
                sizeBytes: 1,
              ),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RestoreBackupScreen(),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey('restore_backup_passphrase')),
        'some passphrase',
      );
      await tester.tap(find.byKey(const ValueKey('restore_backup_restore')));
      await tester.pump();

      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('restore_backup_restore')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const ValueKey('restore_backup_start_fresh')),
            )
            .onPressed,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.text('Could not restore the backup. Try again.'),
        findsOneWidget,
      );
    },
  );
}

class _GatedRestoreService extends FakeAutoBackupService {
  _GatedRestoreService(this._gate);

  final Completer<void> _gate;

  @override
  Future<Result<BackupRestoreSummary>> restoreCurrent(String passphrase) async {
    await _gate.future;
    return const Failure(StorageFailure('disk error'));
  }
}
