import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/dark_mode.dart';

/// The app starts dark; call this to assert the light palette.
void useLightTheme() {
  final previous = darkModeNotifier.value;
  FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '0'});
  addTearDown(() {
    darkModeNotifier.value = previous;
    FlutterSecureStorage.setMockInitialValues({});
  });
  darkModeNotifier.value = false;
}
