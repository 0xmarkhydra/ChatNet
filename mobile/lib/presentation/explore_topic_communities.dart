import 'package:flutter/material.dart';
import '../api.dart';
import '../localization.dart';

class ExploreTopicCommunities extends StatefulWidget {
  const ExploreTopicCommunities({
    super.key,
    required this.api,
    required this.query,
    this.preview = false,
    this.enabled = true,
    this.onOpenPost,
  });
  final Api api;
  final String query;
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
  int offset = 0;
  bool topicsMore = false;
  bool _retryAppend = false;

  bool started = false;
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
    if (widget.enabled) _load();
  }

  @override
  void didUpdateWidget(covariant ExploreTopicCommunities oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query.trim() != widget.query.trim() ||
        oldWidget.preview != widget.preview ||
        oldWidget.api.user['id'] != widget.api.user['id']) {
      selected = null;
      started = false;
      revision++;
      if (widget.enabled) _load();
    } else if (widget.enabled && !started) {
      _load();
    }
  }

  Future<void> _load({bool append = false}) async {
    if (!widget.enabled || (append && loading)) return;
    started = true;
    final current = ++revision;
    final topic = selected;
    final requestedOffset = append ? offset : 0;
    final before = append && posts.isNotEmpty
        ? '&before=${posts.last['id']}'
        : '';
    setState(() {
      loading = true;
      failed = false;
      _retryAppend = false;
      // Keep the loaded topic list visible while it refreshes; it is replaced
      // on success and stays (with Retry) if the refresh fails.
      if (!append && topic != null) {
        posts = [];
        more = false;
      }
    });
    try {
      final url = topic == null
          ? '/api/feed/topics?limit=10&paged=1&offset=$requestedOffset&q=${Uri.encodeQueryComponent(widget.query.trim())}'
          : '/api/posts?scope=public&comments=preview&limit=15&topic=${Uri.encodeQueryComponent(topic['key'].toString())}$before';
      final response = await widget.api.request('GET', url);
      final page = topic == null ? object(response) : null;
      final result = objects(page == null ? response : page['items']);
      if (!mounted || current != revision) return;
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
      if (mounted && current == revision) {
        setState(() {
          failed = true;
          _retryAppend = append;
        });
      }
    } finally {
      if (mounted && current == revision) setState(() => loading = false);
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
            tooltip: 'Làm mới chủ đề',
            icon: const Icon(Icons.refresh),
            onPressed: loading ? null : refresh,
          ),
        ),
        for (final item in topics)
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.tag)),
            title: Text(item['name']?.toString() ?? ''),
            subtitle: Text(
              '${item['postCount']} bài viết · ${item['authorCount']} người đăng',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              setState(() => selected = item);
              _load();
            },
          ),
        if (topicsMore && !widget.preview && !failed)
          TextButton(
            onPressed: loading ? null : loadNext,
            child: const Text('Tải thêm'),
          ),
        if (!loading && !failed && topics.isEmpty)
          const Text('Chưa có cộng đồng chủ đề phù hợp.'),
      ] else ...[
        ListTile(
          leading: IconButton(
            tooltip: tr(context, 'common.back'),
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              setState(() => selected = null);
              _load();
            },
          ),
          title: Text('# ${selected?['name']}'),
        ),
        for (final post in posts)
          ListTile(
            title: Text(
              post['authorDisplayName']?.toString() ??
                  post['author']?.toString() ??
                  '',
            ),
            subtitle: Text(
              post['content']?.toString() ?? '',
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: post['id'] is num
                ? () => widget.onOpenPost?.call((post['id'] as num).toInt())
                : null,
          ),
        if (!loading && !failed && posts.isEmpty)
          const Text('Chưa có bài viết.'),
        if (more && !failed)
          TextButton(
            onPressed: loading ? null : () => _load(append: true),
            child: const Text('Tải thêm'),
          ),
      ],
      if (loading) const LinearProgressIndicator(),
      if (failed)
        TextButton(
          onPressed: () => _load(append: _retryAppend),
          child: const Text('Không tải được chủ đề. Thử lại'),
        ),
    ],
  );
}
