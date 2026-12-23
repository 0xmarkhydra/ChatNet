import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/data/chat_lock_store.dart';
import 'package:soco/features/chat/presentation/chat_lock_screens.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('CH-01h/i ChatLockStore locks out after 5 wrong PIN attempts', () async {
    final store = ChatLockStore(DemoApi());
    addTearDown(store.dispose);
    await store.setPin('123456');
    await store.toggleRoomLock(7, true);
    store.lockNow();
    expect(store.state.value.isRoomHidden(7), isTrue);

    final base = DateTime(2026, 12, 22, 10, 0);
    for (var i = 0; i < 4; i++) {
      expect(await store.unlock('000000', now: base), PinCheckResult.wrong);
    }
    expect(await store.unlock('000000', now: base), PinCheckResult.lockedOut);
    expect(store.state.value.isTemporarilyLocked(base), isTrue);

    final afterCooldown = base.add(const Duration(minutes: 2));
    expect(await store.unlock('123456', now: afterCooldown), PinCheckResult.ok);
    expect(store.state.value.isRoomHidden(7), isFalse);
  });

  testWidgets('CH-01h PIN screen sets up and confirms a 6-digit PIN', (
    tester,
  ) async {
    final store = ChatLockStore(DemoApi());
    addTearDown(store.dispose);
    bool? result;
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        ChatLockPinScreen(store: store, setupMode: true),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    Future<void> enter(String digits) async {
      for (final ch in digits.split('')) {
        await tester.tap(find.byKey(ValueKey('pin-key-$ch')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    await enter('123456');
    await enter('123456');
    expect(result, isTrue);
    expect(store.state.value.hasPin, isTrue);
  });
}
