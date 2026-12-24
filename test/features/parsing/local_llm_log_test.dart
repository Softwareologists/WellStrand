import 'package:flutter_test/flutter_test.dart';
import 'package:phr/core/logging/phr_log.dart';

void main() {
  test('a local LLM event reaches the console with its logger name outside '
      'debug builds', () {
    final lines = <String>[];
    consoleLogSink = lines.add;
    logToConsole = true;
    addTearDown(() {
      consoleLogSink = null;
      logToConsole = false;
    });

    logLocalLlm('model_load', {'model': 'm1', 'durationMs': 12});

    expect(lines, ['phr.local_llm: model_load model=m1 durationMs=12']);
  });
}
