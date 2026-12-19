import 'package:flutter/material.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'localization.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shared participant list for chat message reactions and Newsfeed reactions.
/// The API enforces the viewer's permission to access the parent resource.
Future<void> showReactionParticipants(
  BuildContext context, {
  required Api api,
  required int id,
  required bool isPost,
  int? commentPostId,
  String initialEmoji = '',
  List<Json> reactions = const [],
  ValueChanged<String>? onOpenProfile,
  ValueChanged<String>? onMessage,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    shape: !isPost && commentPostId == null
        ? const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          )
        : null,
    isScrollControlled: true,
    builder: (ctx) => ReactionParticipantsSheet(
      api: api,
      id: id,
      isPost: isPost,
      commentPostId: commentPostId,
      initialEmoji: initialEmoji,
      reactions: reactions,
      onOpenProfile: onOpenProfile,
      onMessage: onMessage,
    ),
  );
}

class ReactionParticipantsSheet extends StatefulWidget {
  const ReactionParticipantsSheet({
    super.key,
    required this.api,
    required this.id,
    required this.isPost,
    this.commentPostId,
    this.initialEmoji = '',
    this.reactions = const [],
    this.onOpenProfile,
    this.onMessage,
  });

  final Api api;
  final int id;
  final bool isPost;
  final int? commentPostId;
  final String initialEmoji;
  final List<Json> reactions;

  /// Optional row actions; the buttons only appear when a callback is given.
  final ValueChanged<String>? onOpenProfile;
  final ValueChanged<String>? onMessage;

  @override
  State<ReactionParticipantsSheet> createState() =>
      _ReactionParticipantsSheetState();
}

class _ReactionParticipantsSheetState extends State<ReactionParticipantsSheet> {
  late String selectedEmoji = widget.initialEmoji;
  List<Json> users = [];
  bool hasMore = false;
  bool loading = false;
  String error = '';
  int revision = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (loading && !reset) return;
    final requestId = ++revision;
    final offset = reset ? 0 : users.length;
    setState(() {
      loading = true;
      error = '';
      if (reset) {
        users = [];
        hasMore = false;
      }
    });
    final path = widget.commentPostId != null
        ? 'posts/${widget.commentPostId}/comments'
        : widget.isPost
        ? 'posts'
        : 'messages';
    final query =
        'offset=$offset'
        '${selectedEmoji.isNotEmpty ? '&emoji=${Uri.encodeQueryComponent(selectedEmoji)}' : ''}';
    try {
      final response = object(
        await widget.api.request(
          'GET',
          '/api/$path/${widget.id}/reactions?$query',
        ),
      );
      final items = objects(response['items']);
      if (!mounted || requestId != revision) return;
      setState(() {
        users = reset ? items : [...users, ...items];
        hasMore = response['hasMore'] == true;
      });
    } catch (_) {
      if (!mounted || requestId != revision) return;
      setState(() => error = 'reactions.sheet.loadFailed');
    } finally {
      if (mounted && requestId == revision) {
        setState(() => loading = false);
      }
    }
  }

  void _setEmoji(String emoji) {
    if (emoji == selectedEmoji) return;
    selectedEmoji = emoji;
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final chat = !widget.isPost && widget.commentPostId == null;
    final colors = Theme.of(context).colorScheme;
    final total = widget.reactions.fold<int>(
      0,
      (sum, reaction) => sum + ((reaction['count'] as num?)?.toInt() ?? 0),
    );
    return SizedBox(
      key: chat ? const ValueKey('chat-reaction-sheet') : null,
      height: MediaQuery.sizeOf(context).height * (chat ? 550 / 844 : .72),
      child: Column(
        children: [
          Padding(
            padding: chat
                ? const EdgeInsets.fromLTRB(17, 2, 10, 8)
                : const EdgeInsets.fromLTRB(16, 2, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.commentPostId != null
                        ? tr(context, 'feed.viewActivity')
                        : widget.isPost
                        ? tr(context, 'reactions.sheet.postTitle')
                        : tr(context, 'reactions.sheet.messageTitle'),
                    style: TextStyle(
                      color: chat ? colors.onSurface : socoNavy,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (chat && total > 0)
                  ExcludeSemantics(
                    child: Text(
                      total.toString(),
                      key: const ValueKey('chat-reaction-total'),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: tr(context, 'common.close'),
                  onPressed: () => Navigator.pop(context),
                  icon: const AppIcon(LucideIcons.x),
                ),
              ],
            ),
          ),
          if (widget.reactions.isNotEmpty)
            SizedBox(
              height: chat ? SocoTokens.touch : 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: chat ? 17 : 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        tr(
                          context,
                          'reactions.sheet.all',
                        ).replaceFirst('{count}', '$total'),
                      ),
                      selected: selectedEmoji.isEmpty,
                      showCheckmark: chat ? false : null,
                      shape: chat ? const StadiumBorder() : null,
                      onSelected: (_) => _setEmoji(''),
                    ),
                  ),
                  for (final reaction in widget.reactions)
                    if (((reaction['count'] as num?)?.toInt() ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            '${reaction['emoji']} ${reaction['count']}',
                          ),
                          selected: reaction['emoji'] == selectedEmoji,
                          showCheckmark: chat ? false : null,
                          shape: chat ? const StadiumBorder() : null,
                          onSelected: (_) =>
                              _setEmoji(reaction['emoji'].toString()),
                        ),
                      ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              children: [
                for (final user in users)
                  ListTile(
                    minTileHeight: chat ? 58 : null,
                    minVerticalPadding: chat ? 8 : null,
                    leading: UserAvatar(
                      name: user['displayName']?.toString().isNotEmpty == true
                          ? user['displayName'].toString()
                          : user['username']?.toString() ??
                                tr(context, 'reactions.sheet.unknown'),
                      username: user['username']?.toString(),
                      size: chat ? 40 : 42,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                    title: Text(
                      user['displayName']?.toString().isNotEmpty == true
                          ? user['displayName'].toString()
                          : user['username']?.toString() ??
                                tr(context, 'reactions.sheet.unknown'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text('@${user['username'] ?? ''}'),
                    onTap: widget.onOpenProfile == null
                        ? null
                        : () => widget.onOpenProfile!(
                            user['username']?.toString() ?? '',
                          ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.onMessage != null)
                          TextButton(
                            key: ValueKey(
                              'reaction-message-${user['username']}',
                            ),
                            onPressed: () => widget.onMessage!(
                              user['username']?.toString() ?? '',
                            ),
                            child: Text(tr(context, 'reactions.sheet.message')),
                          ),
                        Text(
                          user['emoji']?.toString() ?? '',
                          style: const TextStyle(fontSize: 24),
                        ),
                      ],
                    ),
                  ),
                if (!loading && users.isEmpty && error.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Text(tr(context, 'reactions.sheet.empty')),
                    ),
                  ),
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      tr(context, error),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (!loading && (hasMore || error.isNotEmpty))
                  Center(
                    child: TextButton(
                      onPressed: () => _load(reset: error.isNotEmpty),
                      child: Text(
                        tr(
                          context,
                          error.isNotEmpty
                              ? 'reactions.sheet.retry'
                              : 'reactions.sheet.more',
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
