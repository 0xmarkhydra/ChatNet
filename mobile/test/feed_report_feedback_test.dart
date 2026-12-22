import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _ReportFeedbackFixture extends DemoApi {
  final reports = <Json>[];
  bool reject = true;
  Completer<void>? pendingReport;
  int rejectionStatus = 503;
  static const marker = 'fixture-report-internal';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/feed/reports') {
      reports.add(Map<String, dynamic>.of(body ?? {}));
      await pendingReport?.future;
      if (reject) throw ApiError(marker, rejectionStatus);
      return {'ok': true};
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('SOC-015 a pending report cannot be submitted twice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pending = Completer<void>();
    final api = _ReportFeedbackFixture()
      ..reject = false
      ..pendingReport = pending;
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final id = api.posts.first['id'];
    final options = find.byKey(ValueKey('feed-post-options-$id'));
    final spam = find.widgetWithText(SimpleDialogOption, 'Nội dung spam');

    Future<void> chooseReport() async {
      await Scrollable.ensureVisible(tester.element(options), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(options.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Báo cáo bài viết'));
      await tester.pumpAndSettle();
    }

    await chooseReport();
    await tester.tap(spam);
    await tester.pumpAndSettle();
    expect(api.reports, hasLength(1));
    expect(find.text('Đã gửi báo cáo.'), findsNothing);

    await chooseReport();
    if (spam.evaluate().isNotEmpty) {
      await tester.tap(spam);
      await tester.pumpAndSettle();
    }
    expect(api.reports, hasLength(1));

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Đã gửi báo cáo.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets(
    'FD-12 post report errors stay readable and retry stays explicit',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ReportFeedbackFixture();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final post = api.posts.firstWhere(
        (item) => item['author'] != api.user['username'],
      );
      final id = post['id'];
      final options = find.byKey(ValueKey('feed-post-options-$id'));

      Future<void> openReport() async {
        await Scrollable.ensureVisible(tester.element(options), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(options.hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Báo cáo bài viết'));
        await tester.pumpAndSettle();
      }

      await openReport();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(api.reports, isEmpty);

      await openReport();
      await tester.tap(
        find.widgetWithText(SimpleDialogOption, 'Nội dung spam'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(_ReportFeedbackFixture.marker), findsNothing);
      expect(
        find.text('Không gửi được báo cáo. Vui lòng thử lại.'),
        findsOneWidget,
      );
      expect(find.text('Đã gửi báo cáo.'), findsNothing);
      expect(api.reports, [
        {'targetType': 'post', 'targetId': id, 'reason': 'Nội dung spam'},
      ]);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(api.reports, hasLength(1));
      api.reject = false;
      await openReport();
      await tester.tap(
        find.widgetWithText(SimpleDialogOption, 'Nội dung spam'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã gửi báo cáo.'), findsOneWidget);
      expect(api.reports, hasLength(2));
      expect(api.reports.last, api.reports.first);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    },
  );

  for (final (status, expected) in [
    (503, 'Không gửi được báo cáo. Vui lòng thử lại.'),
    (401, 'Vui lòng đăng nhập lại để gửi báo cáo.'),
    (404, 'Nội dung này không còn khả dụng để báo cáo.'),
    (429, 'Bạn đã gửi quá nhiều báo cáo. Vui lòng chờ trước khi gửi lại.'),
  ]) {
    testWidgets('FD-12 comment report feedback: $status', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ReportFeedbackFixture()..rejectionStatus = status;
      final post = api.posts.first;
      ((post['comments'] as List).first as Map)['id'] = 981;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final comments = find.byKey(ValueKey('feed-post-comment-${post['id']}'));
      await Scrollable.ensureVisible(tester.element(comments), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(comments.hitTestable());
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('post-comment-981'));
      final menu = find.descendant(
        of: row,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu.hitTestable());
      await tester.pumpAndSettle();
      final report = find.byWidgetPredicate(
        (w) => w is PopupMenuItem<String> && w.value == 'report',
      );
      await tester.tap(report.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(SimpleDialogOption, 'Nội dung spam'),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(_ReportFeedbackFixture.marker), findsNothing);
      expect(find.text(expected), findsOneWidget);
      expect(find.text('Đã gửi báo cáo.'), findsNothing);
      if (status != 503) {
        expect(
          find.text('Không gửi được báo cáo. Vui lòng thử lại.'),
          findsNothing,
        );
      }
      expect(api.reports, [
        {'targetType': 'comment', 'targetId': 981, 'reason': 'Nội dung spam'},
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}
