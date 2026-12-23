import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../theme.dart';
import '../../../widgets.dart';
import 'widgets/feed_thread_parts.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';

/// TH-05: writes a self-thread. The first box becomes an ordinary post and
/// each further box is added to it with `POST /api/posts/{id}/thread-parts`.
/// Parts are sent one at a time with their position, so a retry after a
/// network failure never duplicates a part.
class FeedThreadComposer extends StatefulWidget {
  const FeedThreadComposer({
    super.key,
    required this.api,
    required this.onPosted,
  });

  final Api api;

  /// Receives the root post, with its parts, once everything is saved.
  final ValueChanged<Json> onPosted;

  static const maxParts = 10;
  static const maxLength = 5000;

  @override
  State<FeedThreadComposer> createState() => _FeedThreadComposerState();
}

class _FeedThreadComposerState extends State<FeedThreadComposer> {
  final _controllers = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];
  String _visibility = 'public';
  bool _posting = false;
  String? _error;

  /// The saved root once it exists, so a retry only sends missing parts.
  Json? _root;
  int _savedParts = 0;

  List<String> get _texts => [
    for (final controller in _controllers)
      if (controller.text.trim().isNotEmpty) controller.text.trim(),
  ];

  bool get _valid =>
      _texts.isNotEmpty &&
      _texts.every((text) => text.runes.length <= FeedThreadComposer.maxLength);

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _addPart() {
    if (_controllers.length >= FeedThreadComposer.maxParts || _root != null) {
      return;
    }
    setState(() => _controllers.add(TextEditingController()));
  }

  void _removePart(int index) {
    if (index == 0 || _root != null) return;
    setState(() => _controllers.removeAt(index).dispose());
  }

  Future<void> _post() async {
    if (_posting || !_valid) return;
    final texts = _texts;
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      var root = _root ??= object(
        await widget.api.request('POST', '/api/posts', {
          'content': texts.first,
          'attachments': <Json>[],
          'visibility': _visibility,
          'background': '',
        }),
      );
      final id = (root['id'] as num).toInt();
      for (var i = _savedParts + 1; i < texts.length; i++) {
        root = object(
          await widget.api.request('POST', '/api/posts/$id/thread-parts', {
            'position': i + 1,
            'content': texts[i],
          }),
        );
        _root = root;
        _savedParts = i;
      }
      if (!mounted) return;
      widget.onPosted(root);
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = tr(
            context,
            _root == null ? 'feed.thread.postFailed' : 'feed.thread.partFailed',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = context.sovo.text2;
    final line = context.sovo.line;
    final user = widget.api.user;
    final name =
        user['displayName']?.toString() ?? user['username']?.toString() ?? '';
    final count = _texts.length;
    final locked = _posting || _root != null;
    return Scaffold(
      key: const ValueKey('feed-thread-composer'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        title: tr(context, 'feed.thread.title'),
        subtitle: '${_controllers.length} / ${FeedThreadComposer.maxParts}',
        scene: SkyScene.feed,
        backKey: const ValueKey('feed-thread-cancel'),
        onBack: _posting ? () {} : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          for (var i = 0; i < _controllers.length; i++)
            IntrinsicHeight(
              child: Row(
                key: ValueKey('feed-thread-item-$i'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 38,
                    child: Column(
                      children: [
                        UserAvatar(
                          name: name,
                          username: user['username']?.toString(),
                          size: 36,
                          circular: true,
                          showShadow: false,
                          fetchProfileImage: !widget.api.isDemo,
                        ),
                        if (i < _controllers.length - 1)
                          Expanded(
                            child: Container(
                              width: 2,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: line,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              FeedThreadBadge(
                                position: i + 1,
                                total: _controllers.length,
                              ),
                              if (i > 0)
                                IconButton(
                                  key: ValueKey('feed-thread-remove-$i'),
                                  tooltip: tr(context, 'feed.thread.remove'),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                  ),
                                  onPressed: locked
                                      ? null
                                      : () => _removePart(i),
                                  icon: AppIcon(
                                    LucideIcons.x,
                                    size: 16,
                                    color: muted,
                                  ),
                                ),
                            ],
                          ),
                          TextField(
                            key: ValueKey('feed-thread-input-$i'),
                            controller: _controllers[i],
                            enabled: !locked,
                            autofocus: i == 0,
                            minLines: 2,
                            maxLines: null,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: tr(
                                context,
                                i == 0
                                    ? 'feed.thread.firstHint'
                                    : 'feed.thread.nextHint',
                              ),
                              counterText:
                                  _controllers[i].text.runes.length >
                                      FeedThreadComposer.maxLength
                                  ? '${_controllers[i].text.runes.length}/${FeedThreadComposer.maxLength}'
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (_controllers.length < FeedThreadComposer.maxParts)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('feed-thread-add'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: muted,
                ),
                onPressed: locked ? null : _addPart,
                icon: const AppIcon(LucideIcons.plus, size: 16),
                label: Text(tr(context, 'feed.thread.add')),
              ),
            ),
          const SizedBox(height: SocoTokens.space2),
          DropdownButtonFormField<String>(
            key: const ValueKey('feed-thread-visibility'),
            initialValue: _visibility,
            decoration: InputDecoration(
              labelText: tr(context, 'feed.thread.audience'),
            ),
            items: [
              for (final value in ['public', 'friends', 'private'])
                DropdownMenuItem(
                  value: value,
                  child: Text(
                    tr(context, switch (value) {
                      'friends' => 'feed.postCompose.friends',
                      'private' => 'feed.postCompose.private',
                      _ => 'feed.postCompose.public',
                    }),
                  ),
                ),
            ],
            onChanged: locked
                ? null
                : (value) => setState(() => _visibility = value ?? 'public'),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: SocoTokens.space3),
              child: Text(
                error,
                key: const ValueKey('feed-thread-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SovoBottomBar(
        child: Padding(
          padding: EdgeInsets.zero,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr(context, 'feed.thread.replyPolicy'),
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ),
              const SizedBox(width: SocoTokens.space2),
              FilledButton(
                key: const ValueKey('feed-thread-post'),
                style: FilledButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: _posting || !_valid ? null : _post,
                child: Text(
                  _root != null
                      ? tr(context, 'feed.thread.retry')
                      : tr(
                          context,
                          'feed.thread.post',
                        ).replaceAll('{count}', '$count'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
