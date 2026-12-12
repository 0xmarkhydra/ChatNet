import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../feed_story_viewer.dart';
import '../models/feed_models.dart';
import '../models/json_readers.dart';
import '../widgets.dart';
import '../state/app_providers.dart';

/// Matches React's ConversationAvatar: a real group picture takes priority;
/// otherwise show up to three participant avatars overlapping in a triangle.
class ConversationAvatarView extends ConsumerWidget {
  const ConversationAvatarView({
    super.key,
    required this.room,
    required this.size,
    this.fetchProfileImage = true,
    this.api,
    this.showStoryRing = true,
  });

  final JsonMap room;
  final double size;
  final bool fetchProfileImage;

  /// When set, tapping an avatar that has a story opens that story instead of
  /// the surrounding tap target.
  final Api? api;
  final bool showStoryRing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGroup = room['type'] == 'group';
    final imageUrl = resolveAvatarImageUrl(room['avatarUrl']?.toString());
    final members = <String>[
      if (isGroup && (imageUrl == null || imageUrl.isEmpty))
        for (final value
            in room['avatarMembers'] is List
                ? room['avatarMembers'] as List
                : const <dynamic>[])
          if (value is String && value.trim().isNotEmpty) value,
    ].take(3).toList();

    if (members.isEmpty) {
      final author =
          room['otherUsername']?.toString() ?? room['name']?.toString();
      final status = isGroup || !showStoryRing
          ? AvatarStoryStatus.none
          : ref.watch(
              avatarStoryStatusesProvider.select(
                (statuses) => statuses[author] ?? AvatarStoryStatus.none,
              ),
            );
      final avatar = UserAvatar(
        name: room['name']?.toString() ?? '',
        username: isGroup ? null : room['otherUsername']?.toString(),
        group: isGroup,
        storyStatus: status,
        imageUrl: isGroup ? imageUrl : null,
        online: !isGroup && room['online'] == true,
        fetchProfileImage: fetchProfileImage,
        size: size,
      );
      final viewerApi = api;
      if (viewerApi == null ||
          author == null ||
          status == AvatarStoryStatus.none) {
        return avatar;
      }
      return GestureDetector(
        key: ValueKey('conversation-avatar-story-$author'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _openStories(context, ref, viewerApi, author),
        child: avatar,
      );
    }

    if (members.length == 1) {
      return UserAvatar(
        name: members.first,
        username: members.first,
        size: size,
        circular: true,
        fetchProfileImage: fetchProfileImage,
      );
    }

    final diameter = size * (members.length == 2 ? .76 : .65);
    return Semantics(
      image: true,
      label: 'Ảnh đại diện nhóm ${room['name'] ?? ''}',
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < members.length; i++)
              Positioned(
                top: i == 2 || (i == 1 && members.length == 2) ? null : 0,
                bottom: i == 2 || (i == 1 && members.length == 2) ? 0 : null,
                left: i == 1
                    ? null
                    : i == 2
                    ? size * .18
                    : 0,
                right: i == 1 ? 0 : null,
                child: Container(
                  width: diameter,
                  height: diameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x292A315C),
                        blurRadius: 4,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                  child: UserAvatar(
                    name: members[i],
                    username: members[i],
                    size: diameter - 3,
                    circular: true,
                    fetchProfileImage: fetchProfileImage,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void _openStories(BuildContext context, WidgetRef ref, Api api, String author) {
  final stories = [
    for (final story in ref.read(storiesProvider).value ?? const <Story>[])
      if (story.author == author) story.toJson(),
  ];
  if (stories.isEmpty) return;
  final seen = ref.read(seenStoriesProvider).value ?? const <int>{};
  final first = stories.indexWhere((item) => !seen.contains(item['id']));
  showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (_) => FeedStoryViewer(
      api: api,
      stories: stories,
      initialIndex: first < 0 ? 0 : first,
      onSeen: (id) => ref.read(seenStoriesProvider.notifier).markSeen(id),
      onDelete: (_) {},
      onProfile: (_) {},
    ),
  );
}
