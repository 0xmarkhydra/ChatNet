import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/data/chat_local_state.dart';
import 'package:soco/demo.dart';

class _DraftApi extends DemoApi {
  final writes = <String>[];
  final discarded = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/media/discard') {
      discarded.addAll(List<String>.from(body!['storageRefs'] as List));
      return Future.value();
    }
    if (method != 'GET' &&
        (path.contains('/messages') || path.contains('upload'))) {
      writes.add('$method $path');
    }
    return super.request(method, path, body);
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  testWidgets(
    'CH-02a discard only the selected attachment and keep the restored draft',
    (tester) async {
      tester.view.physicalSize = const Size(320, 650);
      tester.view.devicePixelRatio = 1;
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = _DraftApi()..stories.clear();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();

      const longName =
          'Kế hoạch cực dài cần xem trước khi gửi cho cả nhóm cuối tuần.pdf';
      const otherName = 'Bản thứ hai.txt';
      const draft = 'Giữ nguyên bản nháp của tôi';
      final own = ChatLocalState.shared(api);
      final scope = ChatLocalState.scope(2, 0);
      own.drafts[scope] = {
        'text': draft,
        'attachments': <Json>[
          {'kind': 'file', 'name': longName, 'storageRef': 'first-fixture'},
          {
            'kind': 'file',
            'fileName': otherName,
            'storageRef': 'second-fixture',
          },
        ],
      };

      Future<void> openChat() async {
        await tester.tap(_key('rail-room-2').hitTestable());
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
      }

      await openChat();
      final input = _key('composer-message-input');
      expect(tester.widget<TextField>(input).controller!.text, draft);
      final list = _key('composer-pending-attachments');
      expect(list, findsOneWidget);
      final title = tester.widget<Text>(find.text(longName));
      expect(title.maxLines, 2);
      expect(title.overflow, TextOverflow.ellipsis);
      final firstRemove = find.byTooltip('Bỏ tệp $longName');
      expect(
        tester.getSize(firstRemove).shortestSide,
        greaterThanOrEqualTo(44),
      );

      final secondRemove = find.byTooltip('Bỏ tệp $otherName');
      await tester.scrollUntilVisible(
        secondRemove,
        150,
        scrollable: find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(secondRemove).shortestSide,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(secondRemove.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text(otherName), findsNothing);
      expect(tester.widget<TextField>(input).controller!.text, draft);
      expect(
        objects(own.drafts[scope]!['attachments']).single['storageRef'],
        'first-fixture',
      );
      expect(api.writes, isEmpty);
      expect(api.discarded, ['second-fixture']);

      await tester.tap(find.byTooltip('Quay lại').hitTestable());
      await tester.pumpAndSettle();
      await openChat();
      expect(find.text(longName), findsOneWidget);
      expect(find.text(otherName), findsNothing);
      expect(tester.widget<TextField>(input).controller!.text, draft);
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}
