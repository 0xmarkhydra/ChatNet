import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/sky_app_bar.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/market/market.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

/// Demo data on the screen that real accounts see.
class _AccountApi extends DemoApi {
  @override
  bool get isDemo => false;
}

/// Adds a product that is no longer listed.
class _RemovedApi extends _AccountApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final data = await super.request(method, path, body);
    if (path == '/api/marketplace/products/mine') {
      (data['products'] as List).add({
        'id': 3,
        'title': 'Đèn bàn cũ',
        'priceAmount': 90000,
        'priceUnit': 'VND',
        'stock': 4,
        'status': 'archived',
      });
    }
    return data;
  }
}

void main() {
  Finder key(String value) => find.byKey(ValueKey(value));

  testWidgets('market header follows the section and goes back to Explore', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(key('nav-discover').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(key('explore-market'));
    await tester.pumpAndSettle();

    SkyAppBar header() => tester.widget(find.byType(SkyAppBar));
    expect(header().title, 'Chợ');
    await tester.tap(key('market-tab-orders'));
    await tester.pumpAndSettle();
    expect((header().title, header().subtitle), ('Đơn hàng', ''));
    expect(key('market-header-sell'), findsNothing);
    await tester.tap(key('market-tab-sell'));
    await tester.pumpAndSettle();
    expect((header().title, header().subtitle), ('Bán hàng', '2 sản phẩm'));

    final form = find.text('Đăng sản phẩm mới');
    final before = tester.getTopLeft(form).dy;
    await tester.tap(key('market-header-new'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(form).dy, lessThan(before));
    expect(form.hitTestable(), findsOneWidget);

    // Scrolling down hid the header, like on every tab.
    await tester.drag(key('market-sell-view'), const Offset(0, 1600));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quay lại').hitTestable());
    await tester.pumpAndSettle();
    expect(key('explore-market').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('own products show price, stock and state, and drafts publish', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UiTranslations(
        locale: 'vi',
        messages: const {},
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: Scaffold(
            body: MarketScreen(
              api: _RemovedApi(),
              initialSection: MarketSection.sell,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('18.500.000đ · Còn 1'), findsOneWidget);
    expect(find.text('2.450.000đ · Còn 2'), findsOneWidget);
    expect(find.text('Đang bán'), findsOneWidget);
    expect(find.text('Bản nháp'), findsOneWidget);
    final removed = tester.widget<Text>(find.text('Đã gỡ'));
    expect(removed.style!.color, tester.element(find.text('Đã gỡ')).sovo.text2);
    // Only the draft can be published.
    expect(find.text('Đăng bán'), findsOneWidget);
    await tester.tap(find.text('Đăng bán'));
    await tester.pumpAndSettle();
    expect(find.text('Đang bán'), findsNWidgets(2));
    expect(find.text('Bản nháp'), findsNothing);
    expect(find.text('Đã gỡ'), findsOneWidget);
    expect(find.text('Đăng bán'), findsNothing);
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    for (final dark in [false, true]) {
      testWidgets('sell view fits 320 px $locale dark=$dark', (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!,
              ),
              home: Scaffold(
                body: MarketScreen(
                  api: _RemovedApi(),
                  initialSection: MarketSection.sell,
                  headerBuilder: (header) => header,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('market.'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
