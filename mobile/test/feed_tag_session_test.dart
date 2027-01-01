import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _TagApi extends DemoApi {
  final pending = Completer<List<Json>>();
  var reads = 0;

  _TagApi() {
    stories.clear();
    for (final post in posts) {
      post['attachments'] = <Json>[];
    }
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/friends') {
      reads++;
      return pending.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  const friend = <String, dynamic>{
    'id': 2,
    'username': 'fixture-friend',
    'displayName': 'Fixture Friend',
    'status': 'accepted',
  };
  final sheetTitle = find.text('Gắn thẻ bạn bè');
  final composer = find.byKey(const ValueKey('feed-compose-canvas'));
  final tile = find.widgetWithText(CheckboxListTile, 'Fixture Friend');

  Future<void> openAndRead(WidgetTester tester, _TagApi api) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: buildSocoTheme(),
          builder: (_, child) => ShadTheme(
            data: socoShadTheme,
            child: ShadAppBuilder(child: child),
          ),
          home: Scaffold(
            body: FeedScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final launcher = find.byKey(const ValueKey('feed-composer-open'));
    await tester.ensureVisible(launcher);
    await tester.pumpAndSettle();
    await tester.tap(launcher.hitTestable());
    await tester.pumpAndSettle();
    final tag = find.text('Gắn thẻ');
    await tester.ensureVisible(tag);
    await tester.pumpAndSettle();
    expect(tag.hitTestable(), findsOneWidget);
    await tester.tap(tag);
    await tester.pump();
    expect(api.reads, 1);
  }

  testWidgets('current composer can select a friend', (tester) async {
    final api = _TagApi();
    await openAndRead(tester, api);
    api.pending.complete([friend]);
    await tester.pumpAndSettle();
    expect(sheetTitle, findsOneWidget);
    expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(tile).value, isTrue);
    expect(api.reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old friend response cannot open tag picker in changed session', (
    tester,
  ) async {
    final api = _TagApi();
    await openAndRead(tester, api);
    api.generation++;
    api.pending.complete([friend]);
    await tester.pumpAndSettle();
    expect(sheetTitle, findsNothing);
    expect(tile, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'closing composer while friends are loading cannot reopen a sheet',
    (tester) async {
      final api = _TagApi();
      await openAndRead(tester, api);
      Navigator.of(tester.element(composer)).pop();
      await tester.pumpAndSettle();
      expect(composer, findsNothing);
      api.pending.complete([friend]);
      await tester.pumpAndSettle();
      expect(sheetTitle, findsNothing);
      expect(tile, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'already open tag picker cannot mutate selection after session change',
    (tester) async {
      final api = _TagApi();
      await openAndRead(tester, api);
      api.pending.complete([friend]);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
      api.generation++;
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('old friend load failure does not show current error feedback', (
    tester,
  ) async {
    final api = _TagApi();
    await openAndRead(tester, api);
    api.generation++;
    api.pending.completeError(StateError('fixture'));
    await tester.pumpAndSettle();
    expect(sheetTitle, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
