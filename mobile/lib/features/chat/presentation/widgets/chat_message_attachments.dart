import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../media_viewer.dart';
import '../../../../presentation/chat_rich_media.dart';

/// Attachments under a chat message: playable audio, image previews and a
/// chip for every other file. Tapping an image or chip opens the file.
class ChatMessageAttachments extends StatelessWidget {
  const ChatMessageAttachments({super.key, required this.items});
  final List<Json> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final item in items)
          if (item['kind'] == 'audio' && item['url'] is String)
            ChatAudioAttachment(
              key: ValueKey(item['storageRef'] ?? item['url']),
              url: item['url'],
              name: item['name']?.toString(),
            )
          else if (item['kind'] == 'image' && item['url'] is String)
            InkWell(
              onTap: () => openAttachment(context, item),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.network(
                  item['url'],
                  width: 210,
                  height: 150,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(
                    width: 210,
                    height: 150,
                    child: Center(child: AppIcon(LucideIcons.imageOff)),
                  ),
                ),
              ),
            )
          else
            ActionChip(
              onPressed: () => openAttachment(context, item),
              avatar: AppIcon(
                item['kind'] == 'video'
                    ? LucideIcons.video
                    : item['kind'] == 'audio'
                    ? LucideIcons.audioLines
                    : LucideIcons.fileText,
                size: 18,
              ),
              label: Text(
                item['name']?.toString() ?? tr(context, 'chat.shared.files'),
              ),
            ),
      ],
    ),
  );
}
