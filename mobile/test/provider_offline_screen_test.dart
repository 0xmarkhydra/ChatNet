import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/profile_screen.dart';

class _OfflineReadsApi extends DemoApi {
  _OfflineReadsApi(this.offlinePaths);

  final Set<String> offlinePaths;
  bool offline = false;
  final failedReads = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final route = Uri.parse(path).path;
    if (offline && method == 'GET' && offlinePaths.contains(route)) {
      failedReads.add(route);
      throw const ApiError('offline');
    }
    return super.request(method, path, body);
  }
}

Future<void> _openOffline(
  WidgetTester tester,
  _OfflineReadsApi api,
  String tab,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  api.offline = true;
  await tester.tap(find.byKey(ValueKey('nav-$tab')));
  // Bound the time explicitly so an endless spinner cannot pass the test.
  for (var step = 0; step < 10; step++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets('profile reports both failed reads and recovers on retry', (
    tester,
  ) async {
    final api = _OfflineReadsApi({'/api/profile', '/api/preferences'});
    await _openOffline(tester, api, 'profile');
    final profile = find.byType(ProfileScreen);
    final context = tester.element(profile);
    expect(find.text(tr(context, 'ui.couldNotLoadTheProfile')), findsOneWidget);
    expect(api.failedReads, containsAll(['/api/profile', '/api/preferences']));
    expect(tester.takeException(), isNull);

    api.offline = false;
    await tester.tap(find.text(tr(context, 'ui.retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-cover')), findsOneWidget);
    // Let the demo's delayed optional contacts reads settle as well.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('feed reports failed posts and recovers on explicit retry', (
    tester,
  ) async {
    final api = _OfflineReadsApi({'/api/posts'});
    await _openOffline(tester, api, 'feed');
    final feed = find.byType(FeedScreen);
    final context = tester.element(feed);
    expect(find.text(tr(context, 'feedx.loadFailed')), findsOneWidget);
    expect(api.failedReads, contains('/api/posts'));
    expect(tester.takeException(), isNull);

    api.offline = false;
    await tester.tap(find.text(tr(context, 'ui.retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-post-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
