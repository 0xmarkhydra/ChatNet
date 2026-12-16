import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';

class SearchDemoApi extends DemoApi {
  final queries = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' &&
        path.startsWith('/api/posts') &&
        Uri.parse(path).queryParameters.containsKey('q')) {
      queries.add(Uri.parse(path).queryParameters['q']!);
    }
    return super.request(method, path, body);
  }
}

Finder key(String value) => find.byKey(ValueKey(value));

Future<void> tap(WidgetTester tester, String value) async {
  final finder = key(value);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> search(WidgetTester tester, String value) async {
  await tap(tester, 'header-search-open');
  await tester.enterText(key('shell-global-search'), value);
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('header and community searches both filter the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = SearchDemoApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tap(tester, 'nav-feed');
    await tap(tester, 'feed-communities-toggle');
    await tester.enterText(key('feed-communities-search'), 'design');
    await tester.pumpAndSettle();
    expect(key('feed-community-1'), findsOneWidget);
    await search(tester, 'missing');
    expect(key('feed-community-1'), findsNothing);
    await tester.enterText(key('shell-global-search'), 'sovo');
    await tester.pumpAndSettle();
    expect(key('feed-community-1'), findsOneWidget);
    await tester.enterText(key('feed-communities-search'), 'missing');
    await tester.pumpAndSettle();
    expect(key('feed-community-1'), findsNothing);
    expect(api.queries, isEmpty);
  });

  testWidgets(
    'community search does not send post searches and clears on back',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = SearchDemoApi();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tap(tester, 'nav-feed');
      await tap(tester, 'feed-communities-toggle');
      expect(key('feed-community-1'), findsOneWidget);
      expect(key('feed-communities-search'), findsOneWidget);
      await search(tester, 'not a community');
      expect(key('feed-community-1'), findsNothing);
      expect(api.queries, isEmpty);
      await tap(tester, 'feed-communities-back');
      expect(key('shell-global-search'), findsNothing);
      expect(key('feed-composer-open'), findsOneWidget);
      await search(tester, 'demo');
      expect(api.queries, contains('demo'));
      await tap(tester, 'nav-contacts');
      expect(key('shell-global-search'), findsNothing);
      await tap(tester, 'header-search-open');
      expect(
        tester.widget<TextField>(key('shell-global-search')).controller!.text,
        isEmpty,
      );
    },
  );
}
