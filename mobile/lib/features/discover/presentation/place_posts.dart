import '../../../core/utils/post_extras.dart';
import 'package:flutter/material.dart';
import '../../../api.dart';
import '../../../localization.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sovo_card.dart';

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
        SovoSectionTitle(tr(context, 'discover.placePosts')),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: SocoTokens.space2,
            children: [
              for (final k in const [
                '',
                'experience',
                'food',
                'stay',
                'scenery',
                'qa',
              ])
                ChoiceChip(
                  label: Text(
                    tr(context, k.isEmpty ? 'ui.viewAll' : 'discover.$k'),
                  ),
                  selected: kind == k,
                  onSelected: (_) {
                    kind = k;
                    _load();
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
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
          Padding(
            padding: const EdgeInsets.only(top: SocoTokens.space2),
            child: SovoCard(
              child: InkWell(
                onTap: () => Navigator.of(context).pop(p['id']),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 6, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${p['authorDisplayName'] ?? p['author']} · ${p['placeName']}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: context.sovo.text,
                              ),
                            ),
                          ),
                          if (sent.contains(p['id']))
                            SizedBox.square(
                              dimension: SocoTokens.touch,
                              child: Center(
                                child: AppIcon(
                                  LucideIcons.check,
                                  color: context.sovo.accent,
                                ),
                              ),
                            )
                          else
                            IconButton(
                              tooltip: tr(context, 'discover.unrelated'),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: context.sovo.text2,
                              ),
                              icon: const AppIcon(LucideIcons.flag, size: 18),
                              onPressed: sending
                                  ? null
                                  : () => _send(p['id'] as int),
                            ),
                        ],
                      ),
                      Text(
                        postPreviewText(p['content']),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          height: 1.45,
                          color: context.sovo.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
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
