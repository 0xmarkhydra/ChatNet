import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/search/presentation/global_search_screen.dart';
import 'package:soco/home_shell.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';

/// One hit of every kind that leaves the search page for the app shell.
class _SearchApi extends DemoApi {
  static const _room = {'id': 2, 'type': 'direct', 'name': 'Linh Nguyen'};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (uri.queryParameters['q'] != 'fixture') {
      return super.request(method, path, body);
    }
    return switch (uri.path) {
      '/api/chat/search' => {
        'contacts': [
          {'id': 2, 'name': 'Linh Nguyen', 'conversation': _room},
        ],
        'messages': [
          {'id': 900, 'conversation': _room, 'sender': 'Linh', 'text': 'Hi'},
        ],
      },
      '/api/users/search' => [
        {'id': 2, 'username': 'linhnguyen', 'displayName': 'Linh Nguyen'},
      ],
      '/api/posts' => [
        {
          'id': 1,
          'author': 'linhnguyen',
          'content': 'Fixture post',
          'likes': 0,
          'liked': false,
          'comments': <Json>[],
          'createdAt': '2026-12-30T00:00:00Z',
        },
      ],
      _ => super.request(method, path, body),
    };
  }
}

void main() {
  for (final (kind, rowKey, tab) in const [
    ('conversation', 'search-contact-2', SocoTab.chat),
    ('message', 'search-message-900-0', SocoTab.chat),
    ('person', 'search-person-2', SocoTab.chat),
    ('post', 'search-post-1', SocoTab.feed),
  ]) {
    testWidgets('opening a $kind result closes only the search page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: _SearchApi()));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeShell)),
      );

      await tester.tap(find.byKey(const ValueKey('header-search-open')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shell-global-search')),
        'fixture',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.byType(GlobalSearchScreen), findsOneWidget);

      final row = find.byKey(ValueKey(rowKey));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(
        kind == 'person'
            ? find.descendant(
                of: row,
                matching: find.text(tr(tester.element(row), 'search.message')),
              )
            : row,
      );
      await tester.pumpAndSettle();
      // Let the opened page finish the demo API's delayed reads.
      for (var step = 0; step < 5; step++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(find.byType(GlobalSearchScreen), findsNothing);
      expect(find.byType(HomeShell), findsOneWidget);
      final shell = container.read(mobileShellProvider);
      expect(shell.tab, tab);
      expect(shell.conversationOpen, tab == SocoTab.chat);
      expect(tester.takeException(), isNull);
    });
  }
}
