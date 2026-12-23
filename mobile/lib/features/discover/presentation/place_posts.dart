import '../../../core/utils/post_extras.dart';
import 'package:flutter/material.dart';
import '../../../api.dart';
import '../../../localization.dart';
import '../../../core/widgets/app_icon.dart';

class PlacePosts extends StatefulWidget {
  const PlacePosts({super.key, required this.api, required this.id});
  final Api api;
  final String id;
  @override
  State<PlacePosts> createState() => _PlacePostsState();
}

class _PlacePostsState extends State<PlacePosts> {
  final feedback = TextEditingController();
  final sent = <int>{};
  String kind = '';
  List<Json> posts = [];
  bool busy = false, more = false, failed = false, sending = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    feedback.dispose();
    super.dispose();
  }

  String get path => '/api/feed/places/${Uri.encodeComponent(widget.id)}';
  Future<void> _load({bool append = false}) async {
    final ticket = ++revision;
    final account = widget.api.user['id'];
    setState(() {
      busy = true;
      failed = false;
      if (!append) {
        posts = [];
        more = false;
      }
    });
    final before = append && posts.isNotEmpty
        ? '&before=${posts.last['id']}'
        : '';
    try {
      final response = object(
        await widget.api.request('GET', '$path/posts?kind=$kind$before'),
      );
      if (!mounted || ticket != revision || widget.api.user['id'] != account) {
        return;
      }
      final seen = posts.map((p) => p['id']).toSet();
      final fresh = objects(
        response['items'],
      ).where((p) => seen.add(p['id'])).toList();
      setState(() {
        posts.addAll(fresh);
        more = fresh.isNotEmpty && response['hasMore'] == true;
      });
    } catch (_) {
      if (mounted && ticket == revision) setState(() => failed = true);
    } finally {
      if (mounted && ticket == revision) setState(() => busy = false);
    }
  }

  Future<void> _send(int id) async {
    if (sending) return;
    if (id != 0) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, 'discover.unrelated')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(ctx, 'ui.back')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(ctx, 'discover.unrelated')),
            ),
          ],
        ),
      );
      if (!mounted || yes != true) return;
    }
    setState(() => sending = true);
    try {
      if (id == 0) {
        await widget.api.request('PUT', '$path/feedback', {
          'note': feedback.text.trim(),
        });
      } else {
        await widget.api.request('POST', '/api/feed/reports', {
          'targetType': 'post',
          'targetId': id,
          'reason': 'Unrelated place: ${widget.id}',
        });
      }
      if (mounted) setState(() => sent.add(id));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'discover.placeFailure'))),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topics = posts
        .expand(
          (p) => p['topics'] is List
              ? (p['topics'] as List).whereType<String>()
              : const <String>[],
        )
        .toSet()
        .take(8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, 'discover.placePosts'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        DropdownButton<String>(
          value: kind,
          isExpanded: true,
          items: [
            DropdownMenuItem(value: '', child: Text(tr(context, 'ui.viewAll'))),
            for (final k in ['experience', 'food', 'stay', 'scenery', 'qa'])
              DropdownMenuItem(
                value: k,
                child: Text(tr(context, 'discover.$k')),
              ),
          ],
          onChanged: (v) {
            kind = v ?? '';
            _load();
          },
        ),
        if (topics.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final name in topics)
                ActionChip(
                  label: Text('# $name'),
                  onPressed: () => Navigator.pushNamed(
                    context,
                    '/discover?tab=topics&topic=${Uri.encodeQueryComponent(name)}',
                  ),
                ),
            ],
          ),
        for (final p in posts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${p['authorDisplayName'] ?? p['author']} · ${p['placeName']}',
            ),
            subtitle: Text(
              postPreviewText(p['content']),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: sent.contains(p['id'])
                ? const AppIcon(LucideIcons.check)
                : IconButton(
                    tooltip: tr(context, 'discover.unrelated'),
                    icon: const AppIcon(LucideIcons.flag),
                    onPressed: sending ? null : () => _send(p['id'] as int),
                  ),
            onTap: () => Navigator.of(context).pop(p['id']),
          ),
        if (busy)
          const LinearProgressIndicator()
        else if (failed || more)
          TextButton(
            onPressed: () => _load(append: posts.isNotEmpty),
            child: Text(
              tr(context, failed ? 'ui.retry' : 'discover.loadPosts'),
            ),
          )
        else if (posts.isEmpty)
          Text(tr(context, 'discover.noPlacePosts')),
        if (sent.contains(0))
          Text(tr(context, 'discover.placeSent'))
        else
          ExpansionTile(
            title: Text(tr(context, 'discover.placeFeedback')),
            children: [
              TextField(
                controller: feedback,
                enabled: !sending,
                maxLength: 500,
                decoration: InputDecoration(
                  hintText: tr(context, 'discover.placeNote'),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: feedback,
                builder: (context, value, _) {
                  final length = value.text.trim().runes.length;
                  return TextButton(
                    onPressed: sending || length < 5 || length > 500
                        ? null
                        : () => _send(0),
                    child: Text(tr(context, 'discover.sendPlace')),
                  );
                },
              ),
            ],
          ),
      ],
    );
  }
}
