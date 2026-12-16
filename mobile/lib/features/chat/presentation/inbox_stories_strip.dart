import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/app_providers.dart';
import '../../../theme.dart';
import '../../../widgets.dart';
import '../../../core/widgets/app_icon.dart';

/// 01 Inbox stories strip: "Đăng tin" plus one avatar per author with a story.
class InboxStoriesStrip extends ConsumerWidget {
  const InboxStoriesStrip({
    super.key,
    required this.onOpen,
    required this.onCreate,
  });

  final ValueChanged<String> onOpen;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stories = ref.watch(storiesProvider).value ?? const [];
    final statuses = ref.watch(avatarStoryStatusesProvider);
    final authors = <String, String>{};
    final now = DateTime.now();
    for (final story in stories) {
      if (DateTime.tryParse(story.expiresAt)?.isAfter(now) != true) continue;
      authors.putIfAbsent(
        story.author,
        () => story.authorDisplayName ?? story.author,
      );
    }
    return SizedBox(
      key: const ValueKey('inbox-stories-strip'),
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          _tile(
            key: const ValueKey('inbox-story-add'),
            onTap: onCreate,
            label: 'Đăng tin',
            child: Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: socoSoftBlue,
                border: Border.all(color: socoBlue.withValues(alpha: .4)),
              ),
              child: const AppIcon(LucideIcons.plus, color: socoBlue, size: 22),
            ),
          ),
          for (final entry in authors.entries)
            _tile(
              key: ValueKey('inbox-story-${entry.key}'),
              onTap: () => onOpen(entry.key),
              label: entry.value,
              child: UserAvatar(
                name: entry.value,
                username: entry.key,
                size: 52,
                circular: true,
                storyStatus: statuses[entry.key] ?? AvatarStoryStatus.none,
                fetchProfileImage: false,
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile({
    required Key key,
    required String label,
    required Widget child,
    VoidCallback? onTap,
  }) => InkWell(
    key: key,
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: 74,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: socoText,
            ),
          ),
        ],
      ),
    ),
  );
}
