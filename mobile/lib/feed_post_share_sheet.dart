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
    if (widget.post['visibility'] != 'private') _loadRecent();
  }

  Future<void> _loadRecent() async {
    try {
      final items = objects(
        await widget.api.request('GET', '/api/conversations?limit=100'),
      );
      if (mounted) setState(() => recent = items.take(4).toList());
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
    if (react == null || busy) return;
    Navigator.of(context).pop();
    await react(emoji);
  }

  Future<void> _toggleSave() async {
    final save = widget.onToggleSave;
    if (save == null || busy) return;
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
    if (busy || !repostable) return;
    final text = quoteController.text.trim();
    if (kind == 'quote' && (text.isEmpty || text.runes.length > 5000)) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final updated = kind == 'undo'
          ? () async {
              await widget.api.request('DELETE', '/api/posts/$id/repost');
              return <String, dynamic>{
                ...widget.post,
                'myRepostId': null,
                'repostCount':
                    (((widget.post['repostCount'] as num?)?.toInt() ?? 1) - 1)
                        .clamp(0, 999999),
              };
            }()
          : widget.api.request('POST', '/api/posts/$id/repost', {
              'kind': kind,
              'content': kind == 'quote' ? text : '',
            });
      final result = object(await updated);
      await widget.onRepostChanged(result);
      if (!mounted) return;
      _notice(
        kind == 'undo'
            ? 'Đã bỏ đăng lại.'
            : kind == 'quote'
            ? 'Đã đăng bài trích dẫn.'
            : 'Đã đăng lại bài viết.',
      );
      Navigator.of(context).pop();
    } catch (cause) {
      if (mounted) {
        setState(() => error = 'Không thể cập nhật đăng lại: $cause');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: link.toString()));
    if (!mounted) return;
    _notice('Đã sao chép liên kết bài viết.');
    Navigator.of(context).pop();
  }

  Future<void> _nativeShare() async {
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
    } catch (cause) {
      if (mounted) setState(() => error = 'Không thể mở chia sẻ: $cause');
    }
  }

  Future<void> _openChatPicker() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final items = objects(
        await widget.api.request('GET', '/api/conversations?limit=100'),
      );
      if (!mounted) return;
      setState(() {
        conversations = items;
        view = 'chat';
      });
    } catch (cause) {
      if (mounted) setState(() => error = 'Không tải được hội thoại: $cause');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendChat(Json room) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await widget.api
          .request('POST', '/api/conversations/${room['id']}/messages', {
            'clientId': DateTime.now().microsecondsSinceEpoch.toString(),
            'text': link.toString(),
            if (room['type'] == 'group') 'channelId': 0,
          });
      if (!mounted) return;
      _notice('Đã gửi liên kết bài viết vào hội thoại.');
      Navigator.of(context).pop();
    } catch (cause) {
      if (mounted) setState(() => error = 'Chưa gửi được liên kết: $cause');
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
                    tooltip: 'Quay lại',
                    onPressed: busy
                        ? null
                        : () => setState(() => view = 'options'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                Expanded(
                  child: Text(
                    switch (view) {
                      'quote' => 'Đăng lại kèm lời',
                      'chat' => 'Gửi qua chat',
                      _ => tr(context, 'feed.shareSheet.title'),
                    },
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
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
                    tint: const Color(0xFFEEF4FF),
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
                    tint: const Color(0xFFF4F3FF),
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
                decoration: const InputDecoration(
                  labelText: 'Ý kiến của bạn',
                  hintText: 'Viết vài lời trước khi đăng lại...',
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '$count / 5.000 ký tự',
                  style: TextStyle(color: count > 5000 ? Colors.red : null),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('feed-repost-quote-send'),
                onPressed: busy || count == 0 || count > 5000
                    ? null
                    : () => _repost('quote'),
                child: const Text('Đăng bài trích dẫn'),
              ),
            ] else ...[
              TextField(
                key: const ValueKey('feed-share-chat-search'),
                controller: searchController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Tìm hội thoại hoặc nhóm',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 330),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Không có hội thoại phù hợp.'),
                      ),
                    for (final room in filtered)
                      ListTile(
                        key: ValueKey('feed-share-chat-${room['id']}'),
                        leading: Icon(
                          room['type'] == 'group'
                              ? Icons.groups_rounded
                              : Icons.person_rounded,
                        ),
                        title: Text(room['name']?.toString() ?? 'Hội thoại'),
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
                child: Text(error, style: const TextStyle(color: Colors.red)),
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

  Color _surface(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.surfaceContainer
      : const Color(0xFFF7FAFD);

  Widget _actionRow({
    required String key,
    required IconData icon,
    required Color tint,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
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
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: dark
                      ? Theme.of(context).colorScheme.surfaceContainerHigh
                      : tint,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
                ),
                child: AppIcon(icon, size: 16, color: socoBlue),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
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
            Semantics(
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
                              ? const Color(0xFFFFF1F4)
                              : Colors.transparent,
                        ),
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 20),
                        ),
                      ),
                      if (_reactionCount(emoji) > 0)
                        Text(
                          '${_reactionCount(emoji)}',
                          style: TextStyle(
                            fontSize: 10.5,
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
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('feed-share-to-chat'),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: socoBlue,
                textStyle: const TextStyle(
                  fontFamily: 'Be Vietnam Pro',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: busy ? null : _openChatPicker,
              child: Text(tr(context, 'feed.shareSheet.findChat')),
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
                    decoration: const BoxDecoration(
                      color: Color(0xFFEEF4FF),
                      shape: BoxShape.circle,
                    ),
                    child: const AppIcon(
                      LucideIcons.send,
                      size: 16,
                      color: socoBlue,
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
              style: const TextStyle(fontSize: 10.5),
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
                          fontSize: 11,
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
