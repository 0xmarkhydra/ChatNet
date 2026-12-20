part of '../../../../feed_screen.dart';

/// The story tray and opening a story group.
mixin _FeedStories on _FeedScreenBase {
  List<List<Json>> _storyGroups(Set<int> seen) {
    final byAuthor = <String, List<Json>>{};
    int time(Json story) =>
        DateTime.tryParse(
          story['createdAt']?.toString() ?? '',
        )?.millisecondsSinceEpoch ??
        0;
    for (final story in stories) {
      (byAuthor[story['author']?.toString() ?? ''] ??= []).add(story);
    }
    final groups = byAuthor.values.toList();
    for (final group in groups) {
      group.sort((a, b) => time(a).compareTo(time(b)));
    }
    bool own(List<Json> group) =>
        group.first['author'] == widget.api.user['username'];
    bool unseen(List<Json> group) =>
        group.any((story) => !seen.contains(story['id']));
    groups.sort((a, b) {
      if (own(a) != own(b)) return own(a) ? -1 : 1;
      if (unseen(a) != unseen(b)) return unseen(a) ? -1 : 1;
      return time(b.last).compareTo(time(a.last));
    });
    return groups;
  }

  Widget _storyTray() {
    final seen = ref.watch(seenStoriesProvider).value ?? const <int>{};
    final groups = _storyGroups(seen);
    final user = widget.api.user;
    final labelHeight =
        (MediaQuery.textScalerOf(context).scale(feedStoryLabelSize) *
                feedStoryLabelLineHeight)
            .ceilToDouble();
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        height: feedStoryFrameSize + feedStoryLabelGap + labelHeight + 10,
        child: ListView(
          key: const PageStorageKey('feed-story-tray'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 5, 8, 5),
          children: [
            FeedStoryCard(
              key: const ValueKey('story-create-card'),
              label: tr(context, 'feed.createStory'),
              onTap: uploading ? null : _createStory,
              create: true,
              busy: uploading,
              author: user['username']?.toString() ?? '',
              displayName: user['displayName']?.toString() ?? '',
              demo: widget.api.isDemo,
            ),
            for (final group in groups)
              FeedStoryCard(
                key: ValueKey('story-group-${group.first['author']}'),
                label: group.first['author'] == user['username']
                    ? tr(context, 'feed.yourStory')
                    : (group.first['authorDisplayName']?.toString() ??
                          group.first['author']?.toString() ??
                          ''),
                author: group.first['author']?.toString() ?? '',
                displayName:
                    group.first['authorDisplayName']?.toString() ??
                    group.first['author']?.toString() ??
                    '',
                demo: widget.api.isDemo,
                unseen: group.any((story) => !seen.contains(story['id'])),
                onTap: () => _showStory(
                  group.firstWhere(
                    (story) => !seen.contains(story['id']),
                    orElse: () => group.first,
                  ),
                ),
                attachment: group.last['attachment'] is Map
                    ? object(group.last['attachment'])
                    : null,
                text: group.last['text']?.toString(),
                background: group.last['background']?.toString(),
              ),
          ],
        ),
      ),
    );
  }

  void _showStory(Json story) {
    final seen = ref.read(seenStoriesProvider).value ?? const <int>{};
    final snapshot = _storyGroups(seen).expand((group) => group).toList();
    final index = snapshot.indexWhere((item) => item['id'] == story['id']);
    if (index < 0) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: snapshot,
        initialIndex: index,
        onSeen: (id) {
          if (mounted) {
            unawaited(ref.read(seenStoriesProvider.notifier).markSeen(id));
          }
        },
        onDelete: (story) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _deleteStory(story);
          });
        },
        onProfile: (author) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openVisitor(author);
          });
        },
        onConversation: (room) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onOpenConversation?.call(room);
          });
        },
      ),
    );
  }
}
