import 'package:flutter/services.dart';
import 'package:phr/core/health_sync/health_platform.dart';
import 'package:phr/core/health_sync/health_platform_adapter.dart';
import 'package:phr/core/health_sync/health_record.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/health_sync/data/method_channel_health_bridge.dart';

class HealthConnectClinicalHook implements HealthClinicalHook {
  HealthConnectClinicalHook({required this._bridge});

  final MethodChannelHealthBridge _bridge;

  @override
  String get id => 'health_connect.medical_records';

  @override
  Future<Result<HealthClinicalBatch>> fetch({
    required String profileId,
    String? checkpoint,
  }) {
    return _bridge.readClinical(
      hookId: id,
      profileId: profileId,
      checkpoint: checkpoint,
    );
  }
}

class HealthConnectAdapter implements HealthPlatformAdapter {
  HealthConnectAdapter({
    MethodChannel? channel,
    this._additionalClinicalHooks = const [],
  }) : _bridge = MethodChannelHealthBridge(
         channel ??
             const MethodChannel('tech.softwareologists.phr/health_connect'),
       );

  final MethodChannelHealthBridge _bridge;
  final List<HealthClinicalHook> _additionalClinicalHooks;

  @override
  HealthPlatform get platform => HealthPlatform.healthConnect;

  @override
  List<HealthClinicalHook> get clinicalHooks =>
      List.unmodifiable(_additionalClinicalHooks);

  @override
  Future<Result<HealthPlatformAvailability>> checkAvailability() =>
      _bridge.checkAvailability();

  @override
  Future<Result<HealthPermissionSet>> grantedPermissions(
    HealthPermissionSet requested,
  ) => _bridge.grantedPermissions(requested);

  @override
  Future<Result<HealthPermissionSet>> requestPermissions(
    HealthPermissionSet requested,
  ) => _bridge.requestPermissions(requested);

  @override
  Future<Result<HealthReadBatch>> read(HealthReadRequest request) =>
      _bridge.read(request);

  @override
  Future<Result<HealthWriteResult>> write(HealthWriteRequest request) =>
      _bridge.write(request);

  @override
  Future<Result<HealthDeleteResult>> delete(HealthDeleteRequest request) =>
      _bridge.delete(request);
}
