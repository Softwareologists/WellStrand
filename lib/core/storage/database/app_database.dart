import 'package:drift/drift.dart';
import 'package:phr/core/storage/database/tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Profiles,
    Attachments,
    Reports,
    ObservationsIndex,
    LayoutTemplates,
    SyncState,
    MetricMatchRules,
    VisitPreps,
    PendingImports,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_reports_profile_date '
        'ON reports (profile_id, report_date DESC);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_obs_profile_code_date '
        'ON observations_index (profile_id, canonical_code, effective_date DESC);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_obs_profile_source '
        'ON observations_index (profile_id, source_type);',
      );
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(observationsIndex, observationsIndex.originalValue);
        await m.addColumn(observationsIndex, observationsIndex.originalUnit);
        await m.addColumn(
          observationsIndex,
          observationsIndex.normalizationStatus,
        );
        await into(syncState).insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: 'observations_index_backfill_v2_pending',
            value: 'true',
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
      if (from < 3) {
        await m.addColumn(observationsIndex, observationsIndex.specimen);
        await m.addColumn(observationsIndex, observationsIndex.panelName);
      }
      if (from < 4) {
        await m.createTable(metricMatchRules);
      } else if (from < 5) {
        await m.addColumn(metricMatchRules, metricMatchRules.printedLabel);
      }
      if (from < 6) {
        await m.createTable(visitPreps);
      }
      if (from < 7) {
        await m.createTable(pendingImports);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
    },
  );
}
