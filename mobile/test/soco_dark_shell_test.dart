import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/sky_scene.dart';
import 'package:soco/demo.dart';
import 'package:soco/home_shell.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _ForegroundApi extends DemoApi {
  @override
  bool get isDemo => false;

  int notificationRequests = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/feed/mentions') notificationRequests++;
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('shell stops polling in background and refreshes on resume', (
    tester,
  ) async {
    final api = _ForegroundApi();
    final shell = GlobalKey<HomeShellState>();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: HomeShell(
            key: shell,
            api: api,
            onLogout: () async {},
            onLocaleChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(shell.currentState!.notificationPoll?.isActive, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final before = api.notificationRequests;
    await tester.pump(const Duration(seconds: 31));
    expect(shell.currentState!.notificationPoll, isNull);
    expect(shell.currentState!.outgoingPoll, isNull);
    expect(api.notificationRequests, before);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 200));
    expect(shell.currentState!.notificationPoll?.isActive, isTrue);
    expect(api.notificationRequests, greaterThan(before));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
  for (final dark in [false, true]) {
    testWidgets('DS-007 actual inbox shell colors, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
            home: HomeShell(
              api: api,
              onLogout: () async {},
              onLocaleChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('web-appbar'));
      expect(
        find.descendant(of: header, matching: find.byType(SkyBackdrop)),
        findsOneWidget,
      );
      final title = tester.widget<Text>(
        find.descendant(of: header, matching: find.text('Tin nhắn')),
      );
      expect(title.style?.color, SkyColors.ink);
      final search = find.byKey(const ValueKey('header-search-open'));
      final box = tester.widget<Container>(
        find.descendant(of: search, matching: find.byType(Container)).first,
      );
      expect(
        (box.decoration! as BoxDecoration).color,
        dark ? SovoDark.surface : Colors.white,
      );
      await tester.tap(search);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
