import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../demo.dart';

/// Local preview with a signed-in DemoApi, no backend. Run:
/// flutter run -d web-server --web-port 8124 -t lib/demo/preview_main.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Demo data only: never let a release or profile build start from here.
  if (!kDebugMode) {
    throw StateError('Demo preview requires a debug build.');
  }
  final url = Uri.base;
  final oledPreview =
      kIsWeb &&
      url.host == '127.0.0.1' &&
      url.queryParameters['theme'] == 'oled';
  runApp(SocoApp(api: DemoApi(), oledPreview: oledPreview));
}
