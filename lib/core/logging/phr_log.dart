import 'dart:developer' as developer;

/// Replaces the `dart:developer` output for ML pipeline events; tests use it
/// to observe events.
void Function(String event, Map<String, Object?> fields)? mlLogSink;

/// Receives the console line of every log event when [logToConsole] is true.
void Function(String line)? consoleLogSink;

/// Whether log events also go to [consoleLogSink]. Disabled by default so
/// release builds stay silent; debug builds opt in from `main.dart`.
bool logToConsole = false;

/// Writes one `phr.*` log event to `dart:developer` and optionally to
/// [consoleLogSink].
void writePhrLog(String name, String event, Map<String, Object?> fields) {
  final details = fields.entries.map((e) => '${e.key}=${e.value}').join(' ');
  final message = details.isEmpty ? event : '$event $details';
  developer.log(message, name: name);
  if (logToConsole) {
    consoleLogSink?.call('$name: $message');
  }
}

/// Logs an ML pipeline event. Fields carry counts, durations, thresholds, and
/// booleans only; callers must never pass patient data, labels, or values.
void logMl(String event, Map<String, Object?> fields) {
  final sink = mlLogSink;
  if (sink != null) {
    sink(event, fields);
    return;
  }
  writePhrLog('phr.ml', event, fields);
}
