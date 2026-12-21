import 'package:flutter/material.dart';

import 'api.dart';
import 'app.dart';
import 'core/diagnostics/error_reporting.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installErrorReporting();
  final api = Api();
  await api.restore();
  runApp(SocoApp(api: api));
}
