import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/app_providers.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

/// Shows one avatar per author with a story.
class InboxStoriesStrip extends ConsumerWidget {
  const InboxStoriesStrip({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stories = ref.watch(storiesProvider).value ?? const [];
    if (stories.isEmpty) return const SizedBox.shrink();
    final statuses = ref.watch(avatarStoryStatusesProvider);
    final authors = <String, String>{};
    for (final story in stories) {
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
          Builder(
            builder: (context) => Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: context.sovo.text2,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
