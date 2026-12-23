import 'package:flutter/material.dart';

import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../api.dart';
import '../../../../localization.dart';
import '../../../../presentation/explore_nearby_posts.dart';
import '../../../../presentation/explore_topic_communities.dart';

class TopicLinks extends StatelessWidget {
  const TopicLinks({super.key, required this.post, required this.onOpen});
  final Json post;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final names = (post['topics'] is List ? post['topics'] as List : const [])
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    final legacy = post['topic'];
    if (names.isEmpty && legacy is String && legacy.trim().isNotEmpty) {
      names.add(legacy.trim());
    }
    if (names.isEmpty) return const SizedBox.shrink();
    return Wrap(
      children: [
        for (final name in names)
          TextButton(onPressed: () => onOpen(name), child: Text('# $name')),
      ],
    );
  }
}

class FeedDiscoveryPage extends StatelessWidget {
  const FeedDiscoveryPage({
    super.key,
    required this.api,
    this.topic,
    required this.onOpenPost,
  });
  final Api api;
  final String? topic;
  final ValueChanged<int> onOpenPost;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SkyAppBar(
      scene: SkyScene.feed,
      title: tr(
        context,
        topic == null ? 'feed.nearbyPosts' : 'feed.topicDestination',
      ),
    ),
    body: SafeArea(
      child: ListView(
        children: [
          if (topic != null)
            ExploreTopicCommunities(
              api: api,
              query: '',
              initialTopic: topic,
              onOpenPost: onOpenPost,
            )
          else
            ExploreNearbyPosts(
              api: api,
              preview: false,
              onViewAll: () {},
              onOpenPost: onOpenPost,
            ),
        ],
      ),
    ),
  );
}
