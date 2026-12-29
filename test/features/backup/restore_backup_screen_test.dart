import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/backup/domain/auto_backup_files.dart';
import 'package:phr/features/backup/domain/auto_backup_service.dart';
import 'package:phr/features/backup/domain/backup_models.dart';
import 'package:phr/features/backup/presentation/auto_backup_controller.dart';
import 'package:phr/features/backup/presentation/restore_backup_screen.dart';

class _GatedService extends Fake implements AutoBackupService {
  final gate = Completer<void>();

  @override
  Future<AutoBackupStatus> status() async => const AutoBackupStatus(
    passphraseSet: false,
    overAndroidLimit: false,
    current: null,
    earlier: [],
  );

  @override
  Future<Result<BackupRestoreSummary>> restoreCurrent(String passphrase) async {
    await gate.future;
    return const Failure(StorageFailure('disk error'));
  }
}

void main() {
  testWidgets('both buttons wait while a restore runs, and an unexpected '
      'failure shows the generic message', (tester) async {
    final service = _GatedService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          autoBackupServiceProvider.overrideWithValue(service),
          initialPendingRestoreProvider.overrideWithValue(
            const AutoBackupEntry(path: '/b/x', createdAt: null, sizeBytes: 1),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RestoreBackupScreen(),
        ),
      ),
    );
    expect(
      find.text('Restore your records from an earlier backup?'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('restore_backup_passphrase')),
      'some passphrase',
    );
    await tester.tap(find.byKey(const ValueKey('restore_backup_restore')));
    await tester.pump();

    FilledButton restore() =>
        tester.widget(find.byKey(const ValueKey('restore_backup_restore')));
    TextButton fresh() =>
        tester.widget(find.byKey(const ValueKey('restore_backup_start_fresh')));
    expect(restore().onPressed, isNull);
    expect(fresh().onPressed, isNull);

    service.gate.complete();
    await tester.pumpAndSettle();

    expect(
      find.text('Could not restore the backup. Try again.'),
      findsOneWidget,
    );
    expect(restore().onPressed, isNotNull);
    expect(fresh().onPressed, isNotNull);
  });
}
