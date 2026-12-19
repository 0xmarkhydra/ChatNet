import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';

/// Story rings animate forever; tests that call pumpAndSettle need motion off.
/// Tests that want motion wrap their widget in their own MediaQuery.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    DemoApi.latency = Duration.zero;
    binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  });
  await testMain();
}
