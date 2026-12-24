import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:soco/api.dart';
import 'package:soco/profile_qr.dart';

const _open = ValueKey('open-profile-qr');
const _card = ValueKey('profile-qr-mine-card');
const _copy = ValueKey('profile-qr-copy');
const _username = 'travel.friend';
const _name = 'Người dùng Sovo đang đi du lịch';

Future<void> _openQr(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: _open,
            onPressed: () => showProfileQr(
              context,
              username: _username,
              displayName: _name,
              onConnect: (_) => fail('Displaying my QR must not connect'),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(_open));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders the live account QR and copies the unchanged link', (
    tester,
  ) async {
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await _openQr(tester, size: const Size(390, 844));
    expect(find.byKey(_card), findsOneWidget);
    expect(find.text(_name), findsOneWidget);
    expect(find.text('@$_username'), findsOneWidget);
    final uri = '${Api.siteUrl}/?connect=$_username';
    final qr = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(
      find.descendant(
        of: find.byType(QrImageView),
        matching: find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter is QrPainter,
        ),
      ),
      findsOneWidget,
    );
    expect(qr.backgroundColor, Colors.white);
    expect(qr.padding, const EdgeInsets.all(12));

    await tester.ensureVisible(find.byKey(_copy));
    await tester.tap(find.byKey(_copy));
    await tester.pumpAndSettle();
    expect(copied, uri);
    final dialog = tester.element(
      find.byKey(const ValueKey('profile-qr-page')),
    );
    Navigator.of(dialog).pop();
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark compact layout scrolls with large text without overflow', (
    tester,
  ) async {
    await _openQr(
      tester,
      size: const Size(320, 568),
      textScale: 1.6,
      brightness: Brightness.dark,
    );
    final card = tester.widget<Container>(find.byKey(_card));
    // White in both themes, so every camera can read the code.
    expect((card.decoration as BoxDecoration).color, Colors.white);
    await tester.ensureVisible(find.byKey(_copy));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(_copy)).height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  test('profile links still validate account and origin', () {
    expect(
      profileFromQr('${Api.siteUrl}/?connect=$_username', 'someone.else'),
      _username,
    );
    expect(
      () => profileFromQr('${Api.siteUrl}/?connect=$_username', _username),
      throwsFormatException,
    );
    expect(
      () => profileFromQr(
        'https://example.invalid/?connect=$_username',
        'someone.else',
      ),
      throwsFormatException,
    );
  });
}
