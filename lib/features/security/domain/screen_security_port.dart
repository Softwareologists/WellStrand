import 'package:phr/core/utils/result.dart';

abstract class ScreenSecurityPort {
  Future<Result<void>> setBlockScreenshots(bool enabled);
}
