import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';
import 'profile_timeline_parity_test.dart' show openProfile;

class _SettingsSyncApi extends DemoApi {
  final reads = <String, int>{};
  bool failNextPreferencesRead = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET') {
      reads.update(path, (count) => count + 1, ifAbsent: () => 1);
      if (path == '/api/preferences' && failNextPreferencesRead) {
        failNextPreferencesRead = false;
        throw const ApiError('offline');
      }
    }
    return super.request(method, path, body);
  }
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: .5);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder key(String value) => find.byKey(ValueKey(value));

void main() {
  testWidgets('settings lists blocked users and confirms unblock', (
    tester,
  ) async {
    final api = DemoApi();
    api.friends.first['blockedByMe'] = true;
    await openProfile(tester, api);
    await tapVisible(tester, key('profile-settings-open'));
    await tapVisible(tester, key('profile-settings-blocked'));
    expect(find.text('Linh Nguyễn'), findsWidgets);
    await tapVisible(tester, find.text('Bỏ chặn'));
    await tester.tap(find.widgetWithText(FilledButton, 'Bỏ chặn'));
    await tester.pumpAndSettle();
    expect(api.friends.first['blockedByMe'], isFalse);
    expect(find.text('Chưa chặn người dùng nào.'), findsOneWidget);
  });

  testWidgets('who can message is chosen and sent with every privacy value', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    await tapVisible(tester, key('profile-settings-open'));
    await tapVisible(tester, key('profile-settings-privacy'));
    expect(find.text('Bạn bè'), findsWidgets);
    await tapVisible(tester, key('privacy-whoCanMessage'));
    await tester.tap(key('who-can-message-everyone'));
    await tester.pumpAndSettle();
    expect(api.privacy['whoCanMessage'], 'everyone');
    expect(api.privacy['searchableByUsername'], isTrue);
    expect(find.text('Mọi người'), findsOneWidget);
  });

  for (final failRefresh in [false, true]) {
    testWidgets(
      'Profile preserves settings after Security (refresh failure=$failRefresh)',
      (tester) async {
        final api = _SettingsSyncApi();
        api.privacy['showOnlineStatus'] = true;
        api.preferences['autoTranslate'] = true;
        bool on(String row) => tester
            .widget<Switch>(
              find.descendant(of: key(row), matching: find.byType(Switch)),
            )
            .value;
        int reads(String path) => api.reads[path] ?? 0;

        await openProfile(tester, api);
        await tapVisible(tester, key('profile-settings-open'));
        expect(on('profile-settings-online'), isTrue);
        await tapVisible(tester, key('profile-settings-security'));
        await tapVisible(tester, key('security-online'));
        await tapVisible(tester, key('security-autotranslate'));
        expect(api.privacy['showOnlineStatus'], isFalse);
        expect(api.preferences['autoTranslate'], isFalse);

        final profileReads = reads('/api/profile');
        final privacyReads = reads('/api/privacy');
        final preferencesReads = reads('/api/preferences');
        api.preferences['targetLanguage'] = 'ja';
        api.failNextPreferencesRead = failRefresh;
        Navigator.of(tester.element(key('security-sessions-screen'))).pop();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(on('profile-settings-online'), isFalse);
        expect(reads('/api/profile'), profileReads);
        expect(reads('/api/privacy'), privacyReads + 1);
        expect(reads('/api/preferences'), preferencesReads + 1);

        if (failRefresh) {
          await tapVisible(tester, key('profile-settings-auto-translate'));
          expect(reads('/api/preferences'), preferencesReads + 2);
          expect(api.preferences['targetLanguage'], 'ja');
        } else {
          expect(on('profile-settings-auto-translate'), isFalse);
        }

        await tapVisible(tester, key('profile-settings-privacy'));
        await tapVisible(tester, key('privacy-whoCanMessage'));
        await tester.tap(key('who-can-message-everyone'));
        await tester.pumpAndSettle();
        expect(api.privacy['whoCanMessage'], 'everyone');
        expect(api.privacy['showOnlineStatus'], isFalse);
      },
    );
  }

  testWidgets('settings say that stories are visible to everyone', (
    tester,
  ) async {
    await openProfile(tester, DemoApi());
    await tapVisible(tester, key('profile-settings-open'));
    final row = key('profile-settings-story-audience');
    expect(
      find.descendant(of: row, matching: find.text('Mọi người')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Bạn bè')),
      findsNothing,
    );
  });

  testWidgets('saved posts can be opened from profile settings', (
    tester,
  ) async {
    final api = DemoApi();
    api.posts.first['saved'] = true;
    final id = api.posts.first['id'];
    await openProfile(tester, api);
    await tapVisible(tester, key('profile-settings-open'));
    await tapVisible(tester, key('profile-settings-saved'));
    expect(key('profile-post-$id'), findsOneWidget);
    expect(key('profile-tab-image'), findsNothing);
  });

  testWidgets('profile note publishes and deletes with confirmation', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    await tapVisible(tester, key('profile-note'));
    await tester.enterText(key('profile-note-input'), 'Chào ChatNet');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Đăng'));
    await tester.pumpAndSettle();
    expect(api.profileNote?['content'], 'Chào ChatNet');
    expect(api.profileNote?['visibility'], 'friends');
    // The demo answers after a short delay without scheduling a frame.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tapVisible(tester, key('profile-note'));
    await tester.tap(find.widgetWithText(FilledButton, 'Xóa ghi chú'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận xóa'));
    await tester.pumpAndSettle();
    expect(api.profileNote, isNull);
    expect(find.text('Chia sẻ suy nghĩ...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('owner can remove a highlight without deleting its story', (
    tester,
  ) async {
    final api = DemoApi();
    final story = <String, dynamic>{
      'id': 501,
      'author': 'minhanh',
      'title': 'Kỷ niệm',
      'text': 'Một ngày đáng nhớ',
      'background': 'berry',
      'createdAt': DateTime.now().toIso8601String(),
      'expiresAt': DateTime.now()
          .add(const Duration(hours: 24))
          .toIso8601String(),
    };
    api.stories.add(story);
    await openProfile(tester, api);
    await tapVisible(tester, key('profile-tab-posts'));
    expect(key('profile-highlight-501'), findsOneWidget);
    await tapVisible(tester, key('profile-highlights-manage'));
    await tapVisible(tester, key('profile-highlight-remove-501'));
    await tester.tap(find.widgetWithText(FilledButton, 'Gỡ'));
    await tester.pumpAndSettle();
    expect(key('profile-highlight-501'), findsNothing);
    expect(api.stories.any((item) => item['id'] == 501), isTrue);
    expect(story['title'], isNull);
  });
}
