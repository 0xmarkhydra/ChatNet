import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/features/chat/presentation/widgets/chat_message_attachments.dart';

/// SOCCO-240: message attachments render outside chat_screen.dart.
void main() {
  testWidgets('files show as chips with a kind icon and a fallback name', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ChatMessageAttachments(
            items: [
              {
                'kind': 'file',
                'name': 'bao-gia.pdf',
                'url': 'https://x.invalid/a',
              },
              {
                'kind': 'video',
                'name': 'clip.mp4',
                'url': 'https://x.invalid/b',
              },
              {'kind': 'file', 'url': 'https://x.invalid/c'},
            ],
          ),
        ),
      ),
    );
    expect(find.byType(ActionChip), findsNWidgets(3));
    expect(find.text('bao-gia.pdf'), findsOneWidget);
    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('Tệp'), findsOneWidget);
    final icons = tester
        .widgetList<AppIcon>(find.byType(AppIcon))
        .map((icon) => icon.icon)
        .toList();
    expect(icons, [
      LucideIcons.fileText,
      LucideIcons.video,
      LucideIcons.fileText,
    ]);
  });

  testWidgets('an image without a URL falls back to a file chip', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ChatMessageAttachments(
            items: [
              {'kind': 'image', 'name': 'anh.jpg'},
            ],
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.widgetWithText(ActionChip, 'anh.jpg'), findsOneWidget);
  });
}
