import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/interpretation/data/interpretation_preview.dart';

void main() {
  testWidgets(
    'coalesces speech, reuses exact final draft, and ignores stale completion',
    (tester) async {
      final calls = <String>[];
      final jobs = <Completer<String>>[];
      final drafts = <TranslationDraft?>[];
      final preview = InterpretationPreview(
        translate: (text, target) {
          calls.add('$text:$target');
          final job = Completer<String>();
          jobs.add(job);
          return job.future;
        },
        onChanged: drafts.add,
        canRequest: () => true,
      );
      preview.offer('Hel', 'vi');
      preview.offer('Hello', 'vi');
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, ['Hello:vi']);
      preview.offer('Hello world', 'vi');
      await tester.pump(const Duration(seconds: 1));
      expect(calls.length, 1);
      jobs[0].complete('Xin chào');
      await tester.pump();
      expect(drafts.last?.translation, 'Xin chào');
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['Hello:vi', 'Hello world:vi']);
      final reuse = preview.take('Hello world', 'vi');
      expect(reuse, isNotNull);
      jobs[1].complete('Xin chào thế giới');
      await tester.pump();
      expect(await reuse, 'Xin chào thế giới');
      expect(drafts.last, isNull);
      preview.offer('Goodbye', 'vi');
      await tester.pump(const Duration(seconds: 1));
      expect(calls.last, 'Goodbye:vi');
      preview.reset();
      jobs[2].complete('Tạm biệt');
      await tester.pump();
      expect(drafts.last, isNull);
      expect(preview.busy, isFalse);
    },
  );
  testWidgets('never reuses a different target or revised transcript', (
    tester,
  ) async {
    final job = Completer<String>();
    final preview = InterpretationPreview(
      translate: (_, _) => job.future,
      onChanged: (_) {},
      canRequest: () => true,
    );
    preview.offer('Hello', 'vi');
    await tester.pump(const Duration(milliseconds: 300));
    expect(preview.take('Hello', 'ja'), isNull);
    job.complete('Xin chào');
    await tester.pump();
    expect(preview.busy, isFalse);
    preview.reset();
  });
}
