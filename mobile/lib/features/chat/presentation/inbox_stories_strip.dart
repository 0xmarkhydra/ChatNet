import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';

import '../../../state/app_providers.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

/// 01 Inbox stories strip: "Đăng tin" plus one avatar per author with a story.
class InboxStoriesStrip extends ConsumerWidget {
  const InboxStoriesStrip({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = dark ? SocoDarkColors.ink : socoText;
    final accent = dark ? SocoDarkColors.accentText : socoBlue;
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
    // Grow with the system text size so names never clip at 200%.
    // Avatars with a story ring are a little taller, so leave headroom.
    final labelHeight = MediaQuery.textScalerOf(context).scale(10) * 1.5;
    return SizedBox(
      key: const ValueKey('inbox-stories-strip'),
      height: (12 + 56 + 4 + labelHeight).clamp(92.0, 144.0).ceilToDouble(),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          _tile(
            key: const ValueKey('inbox-story-add'),
            label: 'Đăng tin',
            foreground: foreground,
            child: Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark ? SocoDarkColors.surfaceSoft : socoSoftBlue,
                border: Border.all(color: accent.withValues(alpha: .4)),
              ),
              child: AppIcon(LucideIcons.plus, color: accent, size: 22),
            ),
          ),
          for (final entry in authors.entries)
            _tile(
              key: ValueKey('inbox-story-${entry.key}'),
              label: entry.value,
              foreground: foreground,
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
    required Color foreground,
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
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    ),
  );
}
