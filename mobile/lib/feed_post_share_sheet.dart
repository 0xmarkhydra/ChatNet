import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'feed_post_links.dart';
import 'localization.dart';
import 'theme.dart';
import 'widgets.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sovo_card.dart';

/// Native counterpart to the PWA share/repost dialog. Only server-confirmed
/// writes update the feed; failed writes preserve the quote draft.
class FeedPostShareSheet extends StatefulWidget {
  const FeedPostShareSheet({
    super.key,
    required this.api,
    required this.post,
    required this.onRepostChanged,
    this.onReact,
    this.onToggleSave,
  });

  final Api api;
  final Json post;
  final Future<void> Function(Json updated) onRepostChanged;

  /// TH-06: the six-emoji tray reacts through the feed's own reaction flow.
  final Future<void> Function(String emoji)? onReact;

  /// TH-06: the Save tile uses the feed's save action.
  final Future<void> Function()? onToggleSave;

  @override
  State<FeedPostShareSheet> createState() => _FeedPostShareSheetState();
}

class _FeedPostShareSheetState extends State<FeedPostShareSheet> {
  final quoteController = TextEditingController();
  final searchController = TextEditingController();
  String view = 'options';
  String error = '';
  bool busy = false;
  List<Json> conversations = [];
  late final Api _api;
  late final int _epoch;
  late final String? _scope;
  Future<List<Json>>? _conversationRead;
  bool get _current =>
      mounted &&
      identical(widget.api, _api) &&
      _api.generation == _epoch &&
      _api.chatStateStorageKey == _scope;

  int get id => (widget.post['id'] as num).toInt();
  bool get repostable =>
      widget.post['originalPost'] == null &&
      widget.post['visibility'] != 'private';
  int? get myRepostId {
    final value = (widget.post['myRepostId'] as num?)?.toInt();
    return value == null || value <= 0 ? null : value;
  }

  Uri get link {
    final original = widget.post['originalPost'];
    final target = widget.post['repostKind'] == 'quick' && original is Map
        ? (original['id'] as num).toInt()
        : id;
    final author = widget.post['repostKind'] == 'quick' && original is Map
        ? original['author']
        : widget.post['author'];
    return postShareUri(target, username: author is String ? author : null);
  }

  static const reactionEmojis = ['❤️', '👍', '😂', '😮', '😢', '😡'];

  /// Recent rooms for the one-tap "send via Sovo Chat" strip.
  List<Json> recent = [];

  @override
  void initState() {
    super.initState();
    _api = widget.api;
    _epoch = _api.generation;
    _scope = _api.chatStateStorageKey;
    if (widget.post['visibility'] != 'private') _loadRecent();
  }

  // Share only in-flight reads; a later explicit open must fetch fresh data.
  Future<List<Json>> _readConversations() {
    final pending = _conversationRead;
    if (pending != null) return pending;
    late final Future<List<Json>> flight;
    flight = Future<dynamic>.sync(
      () => _api.request('GET', '/api/conversations?limit=100'),
    ).then<List<Json>>(objects).whenComplete(() {
      if (identical(_conversationRead, flight)) _conversationRead = null;
    });
    _conversationRead = flight;
    return flight;
  }

  Future<void> _loadRecent() async {
    if (!_current) return;
    try {
      final items = await _readConversations();
      if (_current) setState(() => recent = items.take(4).toList());
    } catch (_) {
      /* The strip stays empty; "Find a conversation" still works. */
    }
  }

  int _reactionCount(String emoji) {
    for (final item in objects(widget.post['reactions'])) {
      if (item['emoji'] == emoji) return (item['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  Future<void> _react(String emoji) async {
    final react = widget.onReact;
    if (!_current || react == null || busy) return;
    Navigator.of(context).pop();
    await react(emoji);
  }

  Future<void> _toggleSave() async {
    final save = widget.onToggleSave;
    if (!_current || save == null || busy) return;
    Navigator.of(context).pop();
    await save();
  }

  @override
  void dispose() {
    quoteController.dispose();
    searchController.dispose();
    super.dispose();
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _repost(String kind) async {
    if (!_current || busy || !repostable) return;
    final text = quoteController.text.trim();
    if (kind == 'quote' && (text.isEmpty || text.runes.length > 5000)) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final updated = kind == 'undo'
          ? () async {
              await _api.request('DELETE', '/api/posts/$id/repost');
              return <String, dynamic>{
                ...widget.post,
                'myRepostId': null,
                'repostCount':
                    (((widget.post['repostCount'] as num?)?.toInt() ?? 1) - 1)
                        .clamp(0, 999999),
              };
            }()
          : _api.request('POST', '/api/posts/$id/repost', {
              'kind': kind,
              'content': kind == 'quote' ? text : '',
            });
      final result = object(await updated);
      if (!_current) return;
      await widget.onRepostChanged(result);
      if (!mounted || !_current) return;
      _notice(
        kind == 'undo'
            ? tr(context, 'feedx.repostRemoved')
            : kind == 'quote'
            ? tr(context, 'feedx.quotePosted')
            : tr(context, 'feedx.repostedNow'),
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted && _current) {
        setState(() => error = tr(context, 'feedx.repostFailed'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _copyLink() async {
    if (!_current) return;
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (!mounted || !_current) return;
    _notice(tr(context, 'feedx.linkCopied'));
    Navigator.of(context).pop();
  }

  Future<void> _nativeShare() async {
    if (!_current) return;
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          text: link.toString(),
          sharePositionOrigin: box == null
              ? const Rect.fromLTWH(0, 0, 1, 1)
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted && _current) setState(() => error = tr(context, 'feedx.shareFailed'));
    }
  }

  Future<void> _openChatPicker() async {
    if (!_current || busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final items = await _readConversations();
      if (!_current) return;
      setState(() {
        conversations = items;
        view = 'chat';
      });
    } catch (_) {
      if (mounted && _current) setState(() => error = tr(context, 'feedx.chatsFailed'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendChat(Json room) async {
    if (!_current || busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await _api
          .request('POST', '/api/conversations/${room['id']}/messages', {
            'clientId': DateTime.now().microsecondsSinceEpoch.toString(),
            'text': link.toString(),
            if (room['type'] == 'group') 'channelId': 0,
          });
      if (!mounted || !_current) return;
      _notice(tr(context, 'feedx.linkSent'));
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted && _current) setState(() => error = tr(context, 'feedx.linkSendFailed'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = quoteController.text.trim();
    final count = text.runes.length;
    final matches = searchController.text.trim().toLowerCase();
    final filtered = conversations
        .where(
          (room) =>
              (room['name']?.toString() ?? '').toLowerCase().contains(matches),
        )
        .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (view != 'options')
                  IconButton(
                    tooltip: tr(context, 'common.back'),
                    onPressed: busy
                        ? null
                        : () => setState(() => view = 'options'),
                    icon: const AppIcon(LucideIcons.arrowLeft),
                  ),
                Expanded(
                  child: Text(
                    switch (view) {
                      'quote' => tr(context, 'feedx.quoteTitle'),
                      'chat' => tr(context, 'feedx.sendInChat'),
                      _ => tr(context, 'feed.shareSheet.title'),
                    },
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'common.close'),
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                  icon: const AppIcon(LucideIcons.x),
                ),
              ],
            ),
            if (view == 'options') ...[
              if (widget.onReact != null &&
                  widget.post['repostKind'] != 'quick') ...[
                _reactionTray(context),
                const SizedBox(height: 10),
              ],
              if (repostable)
                _card([
                  _actionRow(
                    key: 'feed-repost-quick',
                    icon: LucideIcons.repeat2,
                    tint: SovoTileColors.teal,
                    title: tr(
                      context,
                      myRepostId == null
                          ? 'feed.shareSheet.quickRepost'
                          : 'feed.shareSheet.undoRepost',
                    ),
                    subtitle: tr(context, 'feed.shareSheet.quickRepostHint'),
                    onTap: () => _repost(myRepostId == null ? 'quick' : 'undo'),
                  ),
                  _actionRow(
                    key: 'feed-repost-quote',
                    icon: LucideIcons.quote,
                    tint: SovoTileColors.violet,
                    title: tr(context, 'feed.shareSheet.quote'),
                    subtitle: tr(context, 'feed.shareSheet.quoteHint'),
                    onTap: () => setState(() => view = 'quote'),
                  ),
                ]),
              if (widget.post['visibility'] != 'private') ...[
                const SizedBox(height: 10),
                _chatCard(context),
              ],
              const SizedBox(height: 10),
              _utilityTiles(context),
            ] else if (view == 'quote') ...[
              TextField(
                key: const ValueKey('feed-repost-quote-input'),
                controller: quoteController,
                onChanged: (_) => setState(() {}),
                maxLines: 4,
                minLines: 3,
                decoration: InputDecoration(
                  labelText: tr(context, 'feedx.quoteLabel'),
                  hintText: tr(context, 'feedx.quoteHint'),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  tr(context, 'feedx.charCount').replaceFirst('{n}', '$count'),
                  style: TextStyle(color: count > 5000 ? Colors.red : null),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('feed-repost-quote-send'),
                onPressed: busy || count == 0 || count > 5000
                    ? null
                    : () => _repost('quote'),
                child: Text(tr(context, 'feedx.quoteSend')),
              ),
            ] else ...[
              TextField(
                key: const ValueKey('feed-share-chat-search'),
                controller: searchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr(context, 'feedx.findChatHint'),
                  prefixIcon: AppIcon(LucideIcons.search),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 330),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (filtered.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(tr(context, 'feedx.noChat')),
                      ),
                    for (final room in filtered)
                      ListTile(
                        key: ValueKey('feed-share-chat-${room['id']}'),
                        leading: AppIcon(
                          room['type'] == 'group'
                              ? LucideIcons.users
                              : LucideIcons.user,
                        ),
                        title: Text(
                          room['name']?.toString() ??
                              tr(context, 'calls.ambientConversation'),
                        ),
                        onTap: busy ? null : () => _sendChat(room),
                      ),
                  ],
                ),
              ),
            ],
            if (busy)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: _surface(context),
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
    ),
    child: Column(children: children),
  );

  Color _surface(BuildContext context) => context.sovo.bg;

  Widget _actionRow({
    required String key,
    required IconData icon,
    required Color tint,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: ValueKey(key),
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              SovoIconTile(icon, color: tint),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AppIcon(
                LucideIcons.chevronRight,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reactionTray(BuildContext context) {
    final mine = widget.post['myReaction']?.toString();
    return Container(
      key: const ValueKey('feed-share-reactions'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final emoji in reactionEmojis)
            Expanded(
              child: Semantics(
                button: true,
                selected: mine == emoji,
                label: '${tr(context, 'feed.like')} $emoji',
                child: InkResponse(
                  key: ValueKey('feed-share-react-$emoji'),
                  onTap: busy ? null : () => _react(emoji),
                  radius: 26,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 46,
                      minHeight: 56,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: mine == emoji
                                ? context.sovo.primarySoft
                                : context.sovo.surface,
                          ),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: SocoTokens.page),
                          ),
                        ),
                        if (_reactionCount(emoji) > 0)
                          Text(
                            '${_reactionCount(emoji)}',
                            style: TextStyle(
                              fontSize: SocoTokens.caption,
                              fontWeight: mine == emoji
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: mine == emoji
                                  ? SocoTokens.reactionLike
                                  : Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chatCard(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(15, 4, 8, 10),
    decoration: BoxDecoration(
      color: _surface(context),
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr(context, 'feed.shareSheet.chatTitle'),
                style: const TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Flexible(
              child: TextButton(
                key: const ValueKey('feed-share-to-chat'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: context.sovo.accent,
                  textStyle: const TextStyle(
                    fontFamily: 'Be Vietnam Pro',
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: busy ? null : _openChatPicker,
                child: Text(tr(context, 'feed.shareSheet.findChat')),
              ),
            ),
          ],
        ),
        if (recent.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final room in recent) _recentRoom(room),
                _recentTile(
                  key: 'feed-share-recent-more',
                  label: tr(context, 'feed.shareSheet.more'),
                  avatar: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: context.sovo.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    child: AppIcon(
                      LucideIcons.send,
                      size: 16,
                      color: context.sovo.accent,
                    ),
                  ),
                  onTap: _openChatPicker,
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _recentRoom(Json room) {
    final name = room['name']?.toString() ?? '';
    return _recentTile(
      key: 'feed-share-recent-${room['id']}',
      label: name,
      avatar: UserAvatar(
        name: name,
        size: 44,
        group: room['type'] == 'group',
        showShadow: false,
        fetchProfileImage: !widget.api.isDemo,
      ),
      onTap: () => _sendChat(room),
    );
  }

  Widget _recentTile({
    required String key,
    required String label,
    required Widget avatar,
    required VoidCallback onTap,
  }) => InkWell(
    key: ValueKey(key),
    onTap: busy ? null : onTap,
    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
    child: SizedBox(
      width: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            avatar,
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: SocoTokens.caption),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _utilityTiles(BuildContext context) {
    final saved = widget.post['saved'] == true;
    Widget tile(String key, IconData icon, String label, VoidCallback onTap) =>
        Expanded(
          child: Material(
            color: _surface(context),
            borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
            child: InkWell(
              key: ValueKey(key),
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              onTap: busy ? null : onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppIcon(
                        icon,
                        size: 16,
                        selected: icon == LucideIcons.bookmark && saved,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: SocoTokens.caption,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        if (widget.onToggleSave != null) ...[
          tile(
            'feed-share-save',
            LucideIcons.bookmark,
            tr(context, saved ? 'feed.unsavePost' : 'feed.savePost'),
            _toggleSave,
          ),
          const SizedBox(width: 8),
        ],
        tile(
          'feed-share-copy-link',
          LucideIcons.link,
          tr(context, 'feed.shareSheet.copyLink'),
          _copyLink,
        ),
        const SizedBox(width: 8),
        tile(
          'feed-share-native',
          LucideIcons.share2,
          tr(context, 'feed.shareSheet.shareOther'),
          _nativeShare,
        ),
      ],
    );
  }
}
