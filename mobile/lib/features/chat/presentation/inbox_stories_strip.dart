import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/app_providers.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

/// 01 Inbox stories strip: "Đăng tin" plus one avatar per author with a story.
class InboxStoriesStrip extends ConsumerWidget {
  const InboxStoriesStrip({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stories = ref.watch(storiesProvider).value ?? const [];
    final statuses = ref.watch(avatarStoryStatusesProvider);
    final authors = <String, String>{};
    final now = DateTime.now();
    for (final story in stories) {
      // Hide authors whose only stories have expired since the list loaded.
      final expiry = DateTime.tryParse(story.expiresAt);
      if (expiry != null && !expiry.isAfter(now)) continue;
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
              child: const Icon(Icons.add, color: socoBlue, size: 22),
            ),
          ),
          for (final entry in authors.entries)
            _tile(
              key: ValueKey('inbox-story-${entry.key}'),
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
  }) => InkWell(
    key: key,
    onTap: onOpen,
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
