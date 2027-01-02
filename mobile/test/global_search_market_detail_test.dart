import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/search/presentation/global_search_screen.dart';

class _DelayedSearchApi extends DemoApi {
  final responses = <String, Completer<dynamic>>{};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (uri.path == '/api/chat/search') {
      return (responses[uri.queryParameters['q']!] = Completer()).future;
    }
    if (uri.path == '/api/marketplace/products') return {'products': []};
    if (uri.path == '/api/users/search' || uri.path == '/api/posts') return [];
    throw StateError('Unexpected request: $path');
  }
}

class _MarketSearchApi extends DemoApi {
  final calls = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    final route = Uri.parse(path).path;
    if (method == 'GET') {
      if (route.endsWith('/marketplace/products')) {
        return {
          'products': [
            {
              'id': 42,
              'title': 'Fixture folding lamp',
              'description': 'A read-only product description',
              'priceAmount': 40000,
              'priceUnit': 'VND',
              'sellerName': 'Fixture shop',
              'sellerId': 7,
            },
          ],
        };
      }
      if (route.endsWith('/chat/search')) return <String, dynamic>{};
      if (route.endsWith('/users/search') || route.endsWith('/posts')) {
        return <Json>[];
      }
    }
    throw StateError('Unexpected request from product search fixture');
  }
}

void main() {
  testWidgets('old results cannot appear during the next debounce', (
    tester,
  ) async {
    final api = _DelayedSearchApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: GlobalSearchScreen(
          api: api,
          initialQuery: 'old',
          onOpenConversation: (_) {},
          onOpenFeedPost: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('global-search-input')),
      'new',
    );
    api.responses['old']!.complete({
      'contacts': [
        {'id': 1, 'name': 'Old result'},
      ],
    });
    await tester.pump();
    expect(find.byKey(const ValueKey('search-contact-1')), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    api.responses['new']!.complete({
      'contacts': [
        {'id': 2, 'name': 'New result'},
      ],
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-contact-2')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('global-search-input')),
      '',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('search-contact-2')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'IA-004 Market search opens a read-only product and keeps query',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _MarketSearchApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: GlobalSearchScreen(
            api: api,
            initialQuery: 'lamp',
            onOpenConversation: (_) => fail('Do not open a conversation'),
            onOpenFeedPost: (_) => fail('Do not open an unrelated post'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      const result = ValueKey('search-product-42');
      expect(find.byKey(result), findsOneWidget);
      final searchCalls = [...api.calls];
      expect(searchCalls, hasLength(4));
      expect(searchCalls.every((call) => call.$1 == 'GET'), isTrue);
      await tester.tap(find.byKey(result));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('market-detail-canvas')),
        findsOneWidget,
      );
      expect(find.text('Fixture folding lamp'), findsOneWidget);
      final detail = find.byKey(const ValueKey('market-detail-canvas'));
      await tester.scrollUntilVisible(
        find.text('A read-only product description'),
        100,
        scrollable: find
            .descendant(of: detail, matching: find.byType(Scrollable))
            .first,
      );
      expect(
        find.byKey(const ValueKey('market-detail-actions-surface')),
        findsNothing,
      );
      expect(find.text('Xem trang'), findsNothing);
      expect(find.text('Nhắn shop'), findsNothing);
      expect(find.text('Đặt mua ngay'), findsNothing);
      expect(api.calls, searchCalls);
      Navigator.of(tester.element(detail)).pop();
      await tester.pumpAndSettle();
      expect(find.byKey(result), findsOneWidget);
      final input = find.byKey(const ValueKey('global-search-input'));
      expect(tester.widget<TextField>(input).controller!.text, 'lamp');
      expect(api.calls, searchCalls);
      expect(tester.takeException(), isNull);
    },
  );
}
