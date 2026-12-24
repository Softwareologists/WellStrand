import 'package:flutter/widgets.dart';
import 'package:phr/app/app.dart';
import 'package:phr/app/app_dependencies.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/core/logging/phr_log.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  assert(() {
    consoleLogSink = debugPrint;
    logToConsole = true;
    return true;
  }());
  final overrides = await createAppOverrides();
  runApp(PhrProviderScope(overrides: overrides, child: const PhrApp()));
}
