import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../localization.dart';
import '../../../state/app_providers.dart';
import '../../../widgets.dart';
import '../../../core/theme/sovo_hues.dart';

/// Inbox stories as stops on a flight path: "Đăng tin", one stop per author,
/// then the people the user writes to most. Sits on the chat scene, so its colours do not follow dark mode.
class InboxStoriesStrip extends ConsumerStatefulWidget {
  const InboxStoriesStrip({
    super.key,
    required this.onOpen,
    required this.onOpenChat,
  });

  final VoidCallback onOpen;

  /// Opens the direct chat of a person who has no story.
  final ValueChanged<Json> onOpenChat;

  static const height = 92.0;

  /// Vertical offset of the path at [x] on a strip [width] wide.
  static double arc(double x, double width) {
    final t = ((x + 10) / (width + 20)).clamp(0.0, 1.0);
    return 36 - 44 * t * (1 - t);
  }

  @override
  ConsumerState<InboxStoriesStrip> createState() => _InboxStoriesStripState();
}

class _InboxStoriesStripState extends ConsumerState<InboxStoriesStrip> {
  static const _ring = 48.0;
  static const _step = 76.0;
  static const _lead = 6.0;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
    int rank(String author) =>
        statuses[author] == AvatarStoryStatus.unseen ? 0 : 1;
    final stops = [
      // Stories always come first, and the unseen ones lead.
      for (final wanted in const [0, 1])
        for (final MapEntry(:key, :value) in authors.entries)
          if (rank(key) == wanted) (username: key, name: value, room: null),
      for (final room
          in ref.watch(frequentContactsProvider).value ?? const <Json>[])
        if (_account(room) case final username
            when username.isNotEmpty && !authors.containsKey(username))
          (
            username: username,
            name: room['name']?.toString() ?? username,
            room: room,
          ),
    ];
    final fetchPhotos = !ref.watch(apiProvider).isDemo;
    return SizedBox(
      key: const ValueKey('inbox-stories-strip'),
      height: InboxStoriesStrip.height,
      child: LayoutBuilder(
        builder: (context, box) => CustomPaint(
          painter: FlightPathPainter(
            (size) => Path()
              ..moveTo(-10, 36)
              ..quadraticBezierTo(size.width / 2, 14, size.width + 10, 36),
            color: SovoHues.whiteAB3,
          ),
          child: ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _lead),
            itemExtent: _step,
            itemCount: stops.length + 1,
            itemBuilder: (context, index) {
              final entry = index == 0 ? null : stops[index - 1];
              final room = entry?.room;
              final stop = _stop(
                key: entry == null
                    ? const ValueKey('inbox-story-add')
                    : ValueKey(
                        room == null
                            ? 'inbox-story-${entry.username}'
                            : 'inbox-contact-${entry.username}',
                      ),
                onTap: room == null
                    ? widget.onOpen
                    : () => widget.onOpenChat(room),
                label: entry?.name ?? tr(context, 'feed.createStory'),
                child: entry == null
                    ? const _AddStop(size: _ring)
                    : UserAvatar(
                        name: entry.name,
                        username: entry.username,
                        size: _ring - 6,
                        circular: true,
                        showShadow: false,
                        storyStatus:
                            statuses[entry.username] ?? AvatarStoryStatus.none,
                        fetchProfileImage: fetchPhotos,
                      ),
              );
              return AnimatedBuilder(
                animation: _scroll,
                child: stop,
                builder: (context, child) {
                  final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                  final x = _lead + _step * (index + .5) - offset;
                  return Padding(
                    padding: EdgeInsets.only(
                      top: (InboxStoriesStrip.arc(x, box.maxWidth) - _ring / 2)
                          .clamp(0.0, _ring),
                    ),
                    child: child,
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  static String _account(Json room) =>
      (room['otherUsername'] ?? room['name'] ?? '').toString();

  Widget _stop({
    required Key key,
    required VoidCallback onTap,
    required String label,
    required Widget child,
  }) => Align(
    alignment: Alignment.topCenter,
    child: InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      child: SizedBox(
        width: 74,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: _ring,
              child: Center(child: child),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: SocoTokens.caption,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: SkyColors.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AddStop extends StatelessWidget {
  const _AddStop({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: FlightPathPainter(
      (size) => Path()..addOval((Offset.zero & size).deflate(1)),
    ),
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: SkyColors.glassStrong,
      ),
      child: const AppIcon(LucideIcons.plus, color: SkyColors.ink, size: 24),
    ),
  );
}
