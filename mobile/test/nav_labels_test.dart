import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

/// Index just past the parenthesis that closes the call opened at [open].
int _callEnd(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) return i;
    }
    if (c == "'" || c == '"') {
      for (i++; i < text.length && text[i] != c; i++) {
        if (text[i] == r'\') i++;
      }
    }
  }
  return text.length;
}

void main() {
  for (final size in [const Size(390, 844), const Size(320, 568)]) {
    testWidgets('bottom navigation names every tab at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pump(const Duration(seconds: 1));

      final dock = find.byKey(const ValueKey('bottom-navigation'));
      for (final label in [
        'Tin nhắn',
        'Khám phá',
        'Hành trình',
        'Bảng tin',
        'Cá nhân',
      ]) {
        final text = find.descendant(of: dock, matching: find.text(label));
        expect(text, findsOneWidget, reason: label);
        // Each label fits inside the 64px capsule.
        final capsule = tester.getRect(
          find.byKey(const ValueKey('nav-capsule')),
        );
        final rect = tester.getRect(text);
        expect(rect.bottom, lessThanOrEqualTo(capsule.bottom), reason: label);
        expect(rect.top, greaterThanOrEqualTo(capsule.top), reason: label);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  test('every IconButton in lib has a tooltip', () {
    final start = RegExp(
      r'\bIconButton(?:\.(?:filled|filledTonal|outlined))?\(',
    );
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final text = file.readAsStringSync();
      for (final match in start.allMatches(text)) {
        final body = text.substring(match.end, _callEnd(text, match.end - 1));
        if (body.contains('tooltip:')) continue;
        final line = '\n'.allMatches(text.substring(0, match.start)).length + 1;
        missing.add('${file.path}:$line');
      }
    }
    expect(missing, isEmpty, reason: 'icon-only buttons need a tooltip');
  });
}
