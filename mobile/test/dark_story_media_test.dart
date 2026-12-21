import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/dark_mode.dart';

void main() {
  testWidgets(
    'Story preserves decoded media colors without filtering loading',
    (tester) async {
      final previous = darkModeNotifier.value;
      addTearDown(() => darkModeNotifier.value = previous);
      const decoded = ValueKey('decoded-frame');
      const cached = ValueKey('cached-frame');
      const loading = ValueKey('loading-frame');

      for (final (dark, legacy) in [
        (false, true),
        (true, true),
        (true, false),
      ]) {
        darkModeNotifier.value = dark;
        await tester.pumpWidget(
          MaterialApp(
            home: DarkModeScope(
              legacyFilter: legacy,
              child: Builder(
                builder: (context) => Column(
                  children: [
                    DarkImageGuard.frame(
                      context,
                      const SizedBox(key: decoded),
                      0,
                      false,
                    ),
                    DarkImageGuard.frame(
                      context,
                      const SizedBox(key: cached),
                      null,
                      true,
                    ),
                    DarkImageGuard.frame(
                      context,
                      const SizedBox(key: loading),
                      null,
                      false,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        int countFor(Key key) => tester
            .widgetList(
              find.ancestor(
                of: find.byKey(key),
                matching: find.byType(ColorFiltered),
              ),
            )
            .length;
        final filtered = dark && legacy;
        expect(countFor(decoded), filtered ? 2 : 0);
        expect(countFor(cached), filtered ? 2 : 0);
        expect(countFor(loading), filtered ? 1 : 0);
      }
    },
  );
}
