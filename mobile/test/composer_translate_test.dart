import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/chat/presentation/widgets/composer_translate_sheet.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

import 'support/chat_gesture_harness.dart';

const _input = ValueKey('composer-message-input');
const _translate = ValueKey('composer-translate-action');

class _TranslateApi extends RecordingApi {
  final translations = <Json>[];
  final sends = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/translate') translations.add({...?body});
    if (method == 'POST' && path.contains('/messages')) sends.add(path);
    return super.request(method, path, body);
  }
}

bool _enabled(WidgetTester tester, Key key) => tester
    .widget<TextButton>(
      find.descendant(of: find.byKey(key), matching: find.byType(TextButton)),
    )
    .enabled;

void main() {
  testWidgets('the sheet retries a failed translation and returns it', (
    tester,
  ) async {
    var attempts = 0;
    String? returned;
    await tester.pumpWidget(
      UiTranslations(
        locale: 'vi',
        messages: const {},
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  returned = await showComposerTranslateSheet(
                    context,
                    text: 'Hẹn gặp ở Hội An nhé',
                    initialTarget: 'en',
                    translate: (text, target) async {
                      attempts++;
                      if (attempts == 1) throw StateError('offline');
                      return 'See you in Hoi An ($target)';
                    },
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Dịch trước khi gửi'), findsOneWidget);
    expect(find.text('Hẹn gặp ở Hội An nhé'), findsOneWidget);
    expect(find.byKey(const ValueKey('composer-translate-failed')),
        findsOneWidget);
    expect(_enabled(tester, const ValueKey('composer-translate-use')), isFalse);

    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('See you in Hoi An (en)'), findsOneWidget);
    expect(_enabled(tester, const ValueKey('composer-translate-use')), isTrue);

    await tester.tap(find.byKey(const ValueKey('composer-translate-use')));
    await tester.pumpAndSettle();
    expect(returned, 'See you in Hoi An (en)');
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('composer translates the draft without sending it', (
    tester,
  ) async {
    final api = _TranslateApi();
    await openChat(tester, api);
    expect(find.byKey(_translate), findsNothing);

    await tester.enterText(find.byKey(_input), 'Mai mình gặp nhau nhé');
    await tester.pump();
    expect(find.byKey(_translate), findsOneWidget);
    expect(find.byTooltip('Dịch trước khi gửi'), findsOneWidget);

    await tester.tap(find.byKey(_translate));
    await tester.pumpAndSettle();
    final result = find.byKey(const ValueKey('composer-translate-result'));
    expect(result, findsOneWidget);
    expect(api.translations.single, {
      'text': 'Mai mình gặp nhau nhé',
      'target': 'en',
    });

    await tester.tap(find.byKey(const ValueKey('composer-translate-use')));
    await tester.pumpAndSettle();
    final draft = tester.widget<TextField>(find.byKey(_input)).controller!.text;
    expect(draft, contains('Mai mình gặp nhau nhé'));
    expect(draft, startsWith('Bản dịch minh họa'));
    expect(api.sends, isEmpty);

    // Keeping the original leaves the draft exactly as typed.
    await tester.enterText(find.byKey(_input), 'Cảm ơn bạn');
    await tester.pump();
    await tester.tap(find.byKey(_translate));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('composer-translate-keep')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byKey(_input)).controller!.text,
      'Cảm ơn bạn',
    );
    expect(api.sends, isEmpty);
    await closeChat(tester);
  });
}
