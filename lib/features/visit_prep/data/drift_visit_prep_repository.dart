import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/storage/database/app_database.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';

class DriftVisitPrepRepository implements VisitPrepRepository {
  DriftVisitPrepRepository(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  @override
  Future<Result<void>> save(VisitPrep visit) async {
    try {
      final stamp = _now().millisecondsSinceEpoch;
      final existing = await (_db.select(
        _db.visitPreps,
      )..where((t) => t.id.equals(visit.id))).getSingleOrNull();
      await _db
          .into(_db.visitPreps)
          .insertOnConflictUpdate(
            VisitPrepsCompanion.insert(
              id: visit.id,
              profileId: visit.profileId,
              visitDate: _toStored(visit.visitDate),
              periodStart: _toStored(visit.periodStart),
              periodEnd: _toStored(visit.periodEnd),
              questionsJson: jsonEncode(questionsToJson(visit.questions)),
              notes: visit.notes,
              createdAt: existing?.createdAt ?? stamp,
              updatedAt: stamp,
            ),
          );
      return const Success(null);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to save the visit.',
          cause: error,
          code: AppFailureCode.visitSaveFailed,
        ),
      );
    }
  }

  @override
  Future<Result<List<VisitPrep>>> listForProfile(String profileId) async {
    try {
      final rows =
          await (_db.select(_db.visitPreps)
                ..where((t) => t.profileId.equals(profileId))
                ..orderBy([
                  (t) => OrderingTerm.desc(t.visitDate),
                  (t) => OrderingTerm.desc(t.createdAt),
                ]))
              .get();
      return Success([for (final row in rows) _toVisit(row)]);
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read saved visits.',
          cause: error,
          code: AppFailureCode.visitListFailed,
        ),
      );
    }
  }

  @override
  Future<Result<VisitPrep?>> lastPrepared(
    String profileId, {
    required DateTime today,
  }) async {
    try {
      final row =
          await (_db.select(_db.visitPreps)
                ..where(
                  (t) =>
                      t.profileId.equals(profileId) &
                      t.visitDate.isSmallerOrEqualValue(_toStored(today)),
                )
                ..orderBy([
                  (t) => OrderingTerm.desc(t.visitDate),
                  (t) => OrderingTerm.desc(t.createdAt),
                ])
                ..limit(1))
              .getSingleOrNull();
      return Success(row == null ? null : _toVisit(row));
    } catch (error) {
      return Failure(
        StorageFailure(
          'Failed to read the last visit.',
          cause: error,
          code: AppFailureCode.visitLoadLastFailed,
        ),
      );
    }
  }

  /// A calendar day is stored as that date at UTC midnight, so it reads back
  /// as the same date in any time zone.
  static int _toStored(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch;

  static DateTime _fromStored(int ms) {
    final utc = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    return DateTime(utc.year, utc.month, utc.day);
  }

  static VisitPrep _toVisit(VisitPrepRow row) => VisitPrep(
    id: row.id,
    profileId: row.profileId,
    visitDate: _fromStored(row.visitDate),
    periodStart: _fromStored(row.periodStart),
    periodEnd: _fromStored(row.periodEnd),
    questions: questionsFromJson(jsonDecode(row.questionsJson)) ?? const [],
    notes: row.notes,
  );
}
