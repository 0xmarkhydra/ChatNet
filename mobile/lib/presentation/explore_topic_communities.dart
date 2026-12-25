import '../core/utils/post_extras.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../localization.dart';
import '../core/widgets/app_icon.dart';

class ExploreTopicCommunities extends StatefulWidget {
  const ExploreTopicCommunities({
    super.key,
    required this.api,
    required this.query,
    this.initialTopic,
    this.preview = false,
    this.enabled = true,
    this.onOpenPost,
  });
  final Api api;
  final String query;
  final String? initialTopic;
  final bool preview;
  final bool enabled;
  final ValueChanged<int>? onOpenPost;
  @override
  State<ExploreTopicCommunities> createState() =>
      ExploreTopicCommunitiesState();
}

class ExploreTopicCommunitiesState extends State<ExploreTopicCommunities> {
  List<Json> topics = [], posts = [];
  Json? selected;
  bool loading = true, more = false, failed = false;
  int revision = 0;
  Object? accountId;
  int offset = 0;
  bool topicsMore = false;

  bool started = false;
  bool preferenceBusy = false;
  bool preferenceError = false;
  bool failedAppend = false;
  int metadataRevision = 0;
  List<Json> related = [];

  void _open(Json? topic) {
    metadataRevision++;
    selected = topic;
    preferenceError = false;
    related = [];
    if (widget.enabled) _load();
  }

  void _reset() {
    accountId = widget.api.user['id'];
    revision++;
    started = false;
    final name = widget.initialTopic;
    _open(name == null ? null : {'key': name, 'name': name});
  }

  Future<void> _metadata(String key) async {
    final ticket = ++metadataRevision;
    final account = widget.api.user['id'];
    bool active() =>
        mounted &&
        ticket == metadataRevision &&
        widget.api.user['id'] == account;
    try {
      final items = objects(
        await widget.api.request(
          'GET',
          '/api/feed/topics?exact=1&q=${Uri.encodeQueryComponent(key)}',
        ),
      );
      if (!active() || items.isEmpty) return;
      final item = items.first;
      setState(() => selected = item);
      final category = item['category'];
      if (category is! String || category.isEmpty) return;
      final others = objects(
        await widget.api.request(
          'GET',
          '/api/feed/topics?limit=6&category=${Uri.encodeQueryComponent(category)}',
        ),
      );
      if (!active()) return;
      setState(
        () => related = others
            .where((other) => other['key'] != item['key'])
            .take(5)
            .toList(),
      );
    } catch (_) {
      // Metadata is optional. The post list has its own retry action.
    }
  }

  Future<void> _changePreference(String preference) async {
    final topic = selected;
    if (topic == null || preferenceBusy) return;
    final key = topic['key'].toString();
    final account = widget.api.user['id'];
    final api = widget.api;
    final next = topic['preference'] == preference ? '' : preference;
    setState(() {
      preferenceBusy = true;
      preferenceError = false;
    });
    try {
      await widget.api.request(
        next.isEmpty ? 'DELETE' : 'PUT',
        '/api/feed/topics/preference?key=${Uri.encodeQueryComponent(key)}${next.isEmpty ? '' : '&preference=$next'}',
      );
      if (api.user['id'] != account) return;
      api.topicRevision.value++;
      if (!mounted || api != widget.api) return;
      setState(() {
        if (selected?['key'] == key) {
          selected = {...selected!, 'preference': next};
        }
        topics = topics
            .map(
              (item) =>
                  item['key'] == key ? {...item, 'preference': next} : item,
            )
            .toList();
      });
    } catch (_) {
      if (mounted &&
          widget.api.user['id'] == account &&
          selected?['key'] == key) {
        setState(() => preferenceError = true);
      }
    } finally {
      if (mounted) setState(() => preferenceBusy = false);
    }
  }

  Future<void> refresh() async {
    if (!loading && widget.enabled) await _load();
  }

  void loadNext() {
    if (widget.enabled &&
        !loading &&
        !failed &&
        (selected == null ? topicsMore && !widget.preview : more)) {
      _load(append: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant ExploreTopicCommunities oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query.trim() != widget.query.trim() ||
        oldWidget.initialTopic != widget.initialTopic ||
        oldWidget.api != widget.api ||
        oldWidget.preview != widget.preview ||
        accountId != widget.api.user['id']) {
      _reset();
    } else if (widget.enabled && !started) {
      _load();
    }
  }

  Future<void> _load({bool append = false}) async {
    if (!widget.enabled || (append && loading)) return;
    started = true;
    final current = ++revision;
    final account = widget.api.user['id'];
    bool active() =>
        mounted && current == revision && widget.api.user['id'] == account;
    final topic = selected;
    if (!append && topic != null) _metadata(topic['key'].toString());
    final requestedOffset = append ? offset : 0;
    final before = append && posts.isNotEmpty
        ? '&before=${posts.last['id']}'
        : '';
    setState(() {
      loading = true;
      failed = false;
      if (!append) {
        posts = [];
        more = false;
        if (topic == null) {
          topics = [];
          offset = 0;
          topicsMore = false;
        }
      }
    });
    try {
      final url = topic == null
          ? '/api/feed/topics?limit=10&paged=1&offset=$requestedOffset&q=${Uri.encodeQueryComponent(widget.query.trim())}'
          : '/api/posts?scope=public&comments=preview&limit=15&topic=${Uri.encodeQueryComponent(topic['key'].toString())}$before';
      final response = await widget.api.request('GET', url);
      final page = topic == null ? object(response) : null;
      final result = objects(page == null ? response : page['items']);
      if (!active()) return;
      final nextOffset = page?['nextOffset'];
      final hasMoreTopics = page?['hasMore'] == true;
      if (hasMoreTopics &&
          (nextOffset is! int ||
              nextOffset <= requestedOffset ||
              result.isEmpty)) {
        throw const FormatException('Invalid topics page offset');
      }
      setState(() {
        if (topic == null) {
          final ids = topics.map((p) => p['key']).toSet();
          topics = append
              ? [...topics, ...result.where((p) => ids.add(p['key']))]
              : result;
          offset = nextOffset is int
              ? nextOffset
              : requestedOffset + result.length;
          topicsMore = hasMoreTopics;
        } else {
          final ids = posts.map((p) => p['id']).toSet();
          final fresh = result.where((p) => ids.add(p['id'])).toList();
          posts = append ? [...posts, ...fresh] : fresh;
          more = result.length == 15 && fresh.isNotEmpty;
        }
      });
    } catch (_) {
      if (active()) {
        setState(() {
          failed = true;
          failedAppend = append;
        });
      }
    } finally {
      if (active()) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (selected == null) ...[
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            tooltip: tr(context, 'feed.topicRefresh'),
            icon: const AppIcon(LucideIcons.refreshCw),
            onPressed: loading ? null : refresh,
          ),
        ),
        for (final item in topics)
          ListTile(
            leading: const CircleAvatar(child: AppIcon(LucideIcons.hash)),
            title: Text(item['name']?.toString() ?? ''),
            subtitle: Text(
              tr(context, 'feed.topicStats')
                  .replaceAll('{posts}', item['postCount'].toString())
                  .replaceAll('{authors}', item['authorCount'].toString()),
            ),
            trailing: const AppIcon(LucideIcons.chevronRight),
            onTap: () => _open(item),
          ),
        if (topicsMore && !widget.preview && !failed)
          TextButton(
            onPressed: loading ? null : loadNext,
            child: Text(tr(context, 'feed.communityLoadMore')),
          ),
        if (!loading && !failed && topics.isEmpty)
          Text(tr(context, 'feed.topicEmpty')),
      ] else ...[
        ListTile(
          leading: widget.initialTopic != null
              ? null
              : IconButton(
                  icon: const AppIcon(LucideIcons.arrowLeft),
                  onPressed: () => _open(null),
                ),
          title: Text('# ${selected?['name']}'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: Text(
                  selected?['preference'] == 'follow'
                      ? tr(context, 'feed.topicUnfollow')
                      : tr(context, 'feed.topicFollow'),
                ),
                selected: selected?['preference'] == 'follow',
                onSelected: preferenceBusy || selected?['postCount'] == null
                    ? null
                    : (_) => _changePreference('follow'),
              ),
              FilterChip(
                label: Text(
                  selected?['preference'] == 'mute'
                      ? tr(context, 'feed.topicUnmute')
                      : tr(context, 'feed.topicMute'),
                ),
                selected: selected?['preference'] == 'mute',
                onSelected: preferenceBusy || selected?['postCount'] == null
                    ? null
                    : (_) => _changePreference('mute'),
              ),
              if (preferenceError) Text(tr(context, 'feed.topicError')),
              if (!loading && selected?['postCount'] == null)
                TextButton(
                  onPressed: refresh,
                  child: Text(tr(context, 'ui.retry')),
                ),
            ],
          ),
        ),
        if (related.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'feed.relatedTopics')),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final item in related)
                      ActionChip(
                        label: Text('# ${item['name']}'),
                        onPressed: () => _open(item),
                      ),
                  ],
                ),
              ],
            ),
          ),
        for (final post in posts)
          ListTile(
            title: Text(
              post['authorDisplayName']?.toString() ??
                  post['author']?.toString() ??
                  '',
            ),
            subtitle: Text(
              postPreviewText(post['content']),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const AppIcon(LucideIcons.chevronRight),
            onTap: post['id'] is num
                ? () => widget.onOpenPost?.call((post['id'] as num).toInt())
                : null,
          ),
        if (!loading && !failed && posts.isEmpty)
          Text(tr(context, 'feed.communityEmpty')),
        if (more && !failed)
          TextButton(
            onPressed: loading ? null : () => _load(append: true),
            child: Text(tr(context, 'feed.communityLoadMore')),
          ),
      ],
      if (loading) const LinearProgressIndicator(),
      if (failed)
        TextButton(
          onPressed: () => _load(append: failedAppend),
          child: Text(tr(context, 'topic.loadRetry')),
        ),
    ],
  );
}
