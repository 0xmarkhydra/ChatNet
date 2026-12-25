import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/chat_mention_text.dart';
import 'package:soco/demo.dart';

import 'support/rendered_contrast.dart';
import 'package:soco/core/theme/dark_mode.dart';

class _ReactionApi extends DemoApi {
  final reactions = <(String, Json?)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path.endsWith('/reactions')) {
      reactions.add((path, body));
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, DemoApi api, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rail-room-2')));
  await tester.pumpAndSettle();
}

class _MutationApi extends DemoApi {
  final mutations = <(String, String, Json?)>[];
  bool reject = false;

  _MutationApi() {
    messages[2]!.add({
      ...messages[2]!.first,
      'id': 21,
      'senderId': user['id'],
      'sender': user['displayName'],
      'text': 'Tin của tôi',
    });
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if ((method == 'PATCH' || method == 'DELETE') &&
        path.startsWith('/api/messages/')) {
      mutations.add((method, path, body));
      if (reject) {
        return Future.error(const ApiError('Máy chủ từ chối.', 500));
      }
    }
    return super.request(method, path, body);
  }
}

final _menu = find.byKey(const ValueKey('message-context-menu'));

Finder _action(String action) =>
    find.byKey(ValueKey('message-context-$action'));

Future<void> _tapInMenu(WidgetTester tester, String action) async {
  await tester.ensureVisible(_action(action));
  await tester.pumpAndSettle();
  expect(_action(action).hitTestable(), findsOneWidget);
  await tester.tap(_action(action));
  await tester.pumpAndSettle();
}

Future<void> _chooseOwnAction(WidgetTester tester, String action) async {
  await tester.longPress(find.byKey(const ValueKey('chat-message-21')));
  await tester.pumpAndSettle();
  await _tapInMenu(tester, action);
}

void main() {
  for (final (locale, pin, forward, reply, copy, edit, recall) in [
    ('en', 'Pin', 'Forward', 'Reply', 'Copy', 'Edit', 'Recall'),
    ('zh', '置顶', '转发', '回复', '复制', '编辑', '撤回'),
    ('ja', 'ピン留め', '転送', '返信', 'コピー', '編集', '送信を取り消す'),
    ('ko', '고정', '전달', '답장', '복사', '수정', '회수'),
  ]) {
    testWidgets('CH-03a message action labels follow $locale and stay scoped', (
      tester,
    ) async {
      final api = _MutationApi()..preferences['appLocale'] = locale;
      await _open(tester, api, const Size(390, 720));
      await tester.longPress(find.byKey(const ValueKey('chat-message-20')));
      await tester.pumpAndSettle();
      void labelled(String action, String value) => expect(
        find.descendant(of: _action(action), matching: find.text(value)),
        findsOneWidget,
      );
      labelled('reply', reply);
      labelled('copy', copy);
      labelled('pin', pin);
      labelled('forward', forward);
      expect(_action('edit'), findsNothing);
      expect(_action('recall'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_menu, findsNothing);

      await tester.longPress(find.byKey(const ValueKey('chat-message-21')));
      await tester.pumpAndSettle();
      labelled('edit', edit);
      labelled('recall', recall);
      expect(api.mutations, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets(
    'CH-03a incoming message keeps six reactions and allowed actions',
    (tester) async {
      final api = _ReactionApi();
      await _open(tester, api, const Size(390, 844));
      await tester.longPress(find.byKey(const ValueKey('chat-message-20')));
      await tester.pumpAndSettle();
      for (final emoji in ['❤️', '😂', '😮', '😢', '😡', '👍']) {
        final target = _action('reaction-$emoji');
        expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(44));
      }
      expect(_action('reply'), findsOneWidget);
      expect(_action('copy'), findsOneWidget);
      for (final action in ['save', 'pin', 'forward']) {
        expect(_action(action), findsOneWidget);
      }
      expect(_action('recall'), findsNothing);
      expect(_action('edit'), findsNothing);

      await tester.ensureVisible(_action('reaction-👍'));
      await tester.tap(_action('reaction-👍'));
      await tester.pumpAndSettle();
      expect(_menu, findsNothing);
      expect(api.reactions.single.$1, '/api/messages/20/reactions');
      expect(api.reactions.single.$2, {'emoji': '👍'});
    },
  );

  testWidgets('CH-03a short viewport keeps own edit and recall scrollable', (
    tester,
  ) async {
    final api = DemoApi();
    api.messages[2]!.add({
      ...api.messages[2]!.first,
      'id': 21,
      'senderId': api.user['id'],
      'sender': api.user['displayName'],
      'text': 'Tin nhắn của tôi',
    });
    await _open(tester, api, const Size(320, 480));
    await tester.longPress(find.byKey(const ValueKey('chat-message-21')));
    await tester.pumpAndSettle();

    expect(_action('edit'), findsOneWidget);
    await tester.ensureVisible(_action('recall'));
    await tester.pumpAndSettle();
    expect(_action('recall').hitTestable(), findsOneWidget);
  });
  testWidgets(
    'CH-03b edit cancels, ignores no-op, and saves only the selected message',
    (tester) async {
      final api = _MutationApi();
      await _open(tester, api, const Size(390, 844));
      await _chooseOwnAction(tester, 'edit');
      final dialog = find.byType(AlertDialog);
      final field = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      expect(find.text('Sửa tin nhắn'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .controller
            .text,
        'Tin của tôi',
      );
      await tester.enterText(field, 'Không lưu');
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(api.mutations, isEmpty);
      expect(find.text('Tin của tôi'), findsOneWidget);

      await _chooseOwnAction(tester, 'edit');
      await tester.enterText(field, '  Tin của tôi  ');
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      expect(api.mutations, isEmpty);

      await _chooseOwnAction(tester, 'edit');
      await tester.enterText(field, '  Nội dung đã sửa  ');
      await tester.tap(find.text('Lưu'));
      await tester.pumpAndSettle();
      final sent = api.mutations.single;
      expect(sent.$1, 'PATCH');
      expect(sent.$2, '/api/messages/21');
      expect(sent.$3, {'text': 'Nội dung đã sửa'});
      final bubble = find.byKey(const ValueKey('chat-message-21'));
      expect(
        find.descendant(of: bubble, matching: find.text('Nội dung đã sửa')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('chat-message-20')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rejected edit and recall keep the original message', (
    tester,
  ) async {
    final api = _MutationApi()..reject = true;
    await _open(tester, api, const Size(390, 844));
    final original = find.descendant(
      of: find.byKey(const ValueKey('chat-message-21')),
      matching: find.text('Tin của tôi'),
    );

    await _chooseOwnAction(tester, 'edit');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Không được lưu',
    );
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(api.mutations.single.$1, 'PATCH');
    expect(api.mutations.single.$2, '/api/messages/21');
    expect(find.textContaining('Máy chủ từ chối.'), findsOneWidget);
    expect(original, findsOneWidget);
    expect(find.text('Không được lưu'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    await _chooseOwnAction(tester, 'recall');
    expect(api.mutations, hasLength(2));
    expect(api.mutations.last, ('DELETE', '/api/messages/21', null));
    expect(find.textContaining('Máy chủ từ chối.'), findsOneWidget);
    expect(original, findsOneWidget);
    expect(find.text('Tin nhắn đã được thu hồi'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'CH-03b recall replaces only the selected bubble in a compact viewport',
    (tester) async {
      final api = _MutationApi();
      final previous = api.messages[2]!.first['text'];
      await _open(tester, api, const Size(320, 480));
      await _chooseOwnAction(tester, 'recall');
      expect(api.mutations, [('DELETE', '/api/messages/21', null)]);
      expect(find.text('Tin của tôi'), findsNothing);
      expect(find.text('Tin nhắn đã được thu hồi'), findsOneWidget);
      expect(api.messages[2]!.first['text'], previous);
      expect(api.messages[2]!.first['deleted'], isNot(true));
      expect(tester.takeException(), isNull);
    },
  );
  for (final dark in [false, true]) {
    testWidgets(
      'CH-03f long-press menu is readable and reachable (dark=$dark)',
      (tester) async {
        final oldDark = darkModeNotifier.value;
        FlutterSecureStorage.setMockInitialValues({
          'soco.theme.dark': dark ? '1' : '0',
        });
        addTearDown(() {
          darkModeNotifier.value = oldDark;
          FlutterSecureStorage.setMockInitialValues({});
        });
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        await _open(tester, _MutationApi(), const Size(320, 480));
        await tester.longPress(find.byKey(const ValueKey('chat-message-21')));
        await tester.pumpAndSettle();

        final filters = find.ancestor(
          of: _menu,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ColorFiltered && widget.colorFilter == darkModeFilter,
          ),
        );
        expect(filters, findsNothing);
        final theme = Theme.of(tester.element(_menu));
        expect(theme.brightness, dark ? Brightness.dark : Brightness.light);
        for (final emoji in ['❤️', '😂', '😮', '😢', '😡', '👍']) {
          expect(
            tester.getSize(_action('reaction-$emoji')).shortestSide,
            greaterThanOrEqualTo(44),
          );
        }

        for (final (action, label) in [
          ('edit', 'Sửa'),
          ('recall', 'Thu hồi'),
        ]) {
          final tile = _action(action);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          expect(tile.hitTestable(), findsOneWidget);
          expect(tester.getSize(tile).height, greaterThanOrEqualTo(44));
          final text = find.descendant(of: tile, matching: find.text(label));
          final span = tester
              .widget<RichText>(
                find.descendant(of: text, matching: find.byType(RichText)),
              )
              .text;
          final foreground = span.style!.color!;
          expect(
            await tester.runAsync(
              () =>
                  renderedContrast(foreground, theme.colorScheme.surface, null),
            ),
            greaterThanOrEqualTo(4.5),
            reason: '$label on the visible menu (dark=$dark)',
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
  for (final dark in [false, true]) {
    testWidgets(
      'CH-02f chat text stays readable in a compact conversation (dark=$dark)',
      (tester) async {
        final previous = darkModeNotifier.value;
        FlutterSecureStorage.setMockInitialValues({
          'soco.theme.dark': dark ? '1' : '0',
        });
        addTearDown(() {
          darkModeNotifier.value = previous;
          FlutterSecureStorage.setMockInitialValues({});
        });
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        final api = _MutationApi()..stories.clear();
        api.preferences['autoTranslate'] = false;
        api.rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
        api.messages[2] = [
          api.message(20, 2, 2, 'Linh Nguyễn', 'Tin nhắn đến'),
          api.message(21, 2, api.user['id'] as int, 'Minh Anh', 'Tin của tôi'),
        ];
        await _open(tester, api, const Size(320, 844));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        final input = find.byKey(const ValueKey('composer-message-input'));
        final filters = find.ancestor(
          of: input,
          matching: find.byWidgetPredicate(
            (w) => w is ColorFiltered && w.colorFilter == darkModeFilter,
          ),
        );
        expect(filters, findsNothing);
        expect(
          Theme.of(tester.element(input)).brightness,
          dark ? Brightness.dark : Brightness.light,
        );

        Future<void> readable(
          Color foreground,
          Color background,
          String label,
        ) async {
          final ratio = await tester.runAsync(
            () => renderedContrast(foreground, background, null),
          );
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '$label (dark=$dark)',
          );
        }

        for (final text in ['Tin nhắn đến', 'Tin của tôi']) {
          final content = find.byWidgetPredicate(
            (w) => w is ChatMentionText && w.text == text,
          );
          expect(content, findsOneWidget, reason: text);
          final bubble = find
              .ancestor(
                of: content,
                matching: find.byWidgetPredicate(
                  (w) => w is Container && w.decoration is BoxDecoration,
                ),
              )
              .first;
          final bg =
              tester.widget<Container>(bubble).decoration! as BoxDecoration;
          for (final color in bg.gradient?.colors ?? [bg.color!]) {
            await readable(
              tester.widget<ChatMentionText>(content).style.color!,
              color,
              text,
            );
          }
        }

        final field = tester.widget<TextField>(input);
        final decoration = field.decoration!.applyDefaults(
          Theme.of(tester.element(input)).inputDecorationTheme,
        );
        expect(decoration.hintText, isNotEmpty);
        expect(field.controller!.text, isEmpty);
        await readable(
          field.style!.color!,
          decoration.fillColor!,
          'composer text',
        );
        await readable(
          decoration.hintStyle!.color!,
          decoration.fillColor!,
          'composer hint',
        );
        expect(tester.getSize(input).height, greaterThanOrEqualTo(44));
        expect(
          tester
              .getSize(find.byKey(const ValueKey('composer-voice-action')))
              .shortestSide,
          greaterThanOrEqualTo(44),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}
