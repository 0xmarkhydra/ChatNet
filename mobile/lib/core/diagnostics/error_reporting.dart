import 'package:flutter/foundation.dart';

/// ARC-017: one place for uncaught framework and async errors.
///
/// Release builds log only the error type and the library that reported it,
/// because messages can contain chat text, names or tokens. Debug builds keep
/// Flutter's full report. No crash SDK is involved; [sink] lets a reporter be
/// added later without touching call sites.
void installErrorReporting({void Function(String line)? sink}) {
  final log = sink ?? debugPrint;
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (kDebugMode) {
      (previous ?? FlutterError.presentError)(details);
      return;
    }
    log(redactedErrorLine(details.exception, details.library));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    log(redactedErrorLine(error, 'async'));
    return !kDebugMode;
  };
}

/// A log line that never includes the error message or stack.
String redactedErrorLine(Object error, String? source) =>
    'Uncaught ${error.runtimeType} (${source ?? 'unknown'})';
