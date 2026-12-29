import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/utils/result.dart';

abstract class HealthSyncStateStore {
  Future<Result<String?>> read(String key);

  Future<Result<void>> write(String key, String value);

  Future<Result<void>> delete(String key);
}

abstract final class HealthSyncKeys {
  static String _scope(String profileId, HealthPlatform platform) =>
      'health_sync.$profileId.${platform.wireValue}';

  static String preferences(String profileId, HealthPlatform platform) =>
      '${_scope(profileId, platform)}.preferences';

  static String checkpoint(
    String profileId,
    HealthPlatform platform,
    String platformKey,
  ) => '${_scope(profileId, platform)}.checkpoint.$platformKey';

  static String exportLedger(
    String profileId,
    HealthPlatform platform,
    String platformKey,
  ) => '${_scope(profileId, platform)}.exported.$platformKey';

  static String pendingDeletes(
    String profileId,
    HealthPlatform platform,
    String platformKey,
  ) => '${_scope(profileId, platform)}.pending_delete.$platformKey';

  static String clinicalCheckpoint(
    String profileId,
    HealthPlatform platform,
    String hookId,
  ) => '${_scope(profileId, platform)}.clinical.$hookId';

  static String lastReport(String profileId, HealthPlatform platform) =>
      '${_scope(profileId, platform)}.last_report';

  static String backfill(String profileId, HealthPlatform platform) =>
      '${_scope(profileId, platform)}.backfill';

  static String backfillSince(
    String profileId,
    HealthPlatform platform,
    String platformKey,
  ) => '${_scope(profileId, platform)}.backfill_since.$platformKey';
}
