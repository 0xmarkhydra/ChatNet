import 'package:flutter/material.dart';

import '../app.dart';
import '../demo.dart';

/// Local preview with a signed-in DemoApi, no backend. Run:
/// flutter run -d web-server --web-port 8124 -t lib/demo/preview_main.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(SocoApp(api: DemoApi()));
}
