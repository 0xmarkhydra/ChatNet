import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _SuggestionsRetryApi extends DemoApi {
  static const marker = 'fixture-suggestions-technical-detail';
  int suggestionReads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      suggestionReads++;
      if (suggestionReads == 1) throw const ApiError(marker, 503);
      return <Json>[];
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final compact in [false, true]) {
    testWidgets(
      'Explore suggestion failure needs explicit retry: compact=$compact',
      (tester) async {
        tester.view.physicalSize = compact
            ? const Size(320, 730)
            : const Size(900, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _SuggestionsRetryApi();
        addTearDown(api.dispose);
        await tester.pumpWidget(
          UiTranslations(
            locale: 'en',
            messages: const {},
            child: MaterialApp(
              home: Scaffold(
                body: ExploreScreen(api: api, query: ''),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        if (!compact) {
          final people = find.byKey(const ValueKey('explore-shortcut-people'));
          await tester.ensureVisible(people);
          await tester.tap(people);
          await tester.pumpAndSettle();
        }

        final error = find.text('Could not load connection suggestions.');
        final empty = find.text(
          // The compact empty state is localized; the wide one is not yet.
          compact
              ? 'No connection suggestions yet. Try scanning in Nearby.'
              : 'Chưa có gợi ý kết nối',
        );
        expect(api.suggestionReads, 1);
        expect(error, findsOneWidget);
        expect(empty, findsNothing);
        expect(find.textContaining(_SuggestionsRetryApi.marker), findsNothing);
        final retry = find.widgetWithText(OutlinedButton, 'Try again');
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();

        expect(api.suggestionReads, 2);
        expect(error, findsNothing);
        expect(retry, findsNothing);
        expect(empty, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
