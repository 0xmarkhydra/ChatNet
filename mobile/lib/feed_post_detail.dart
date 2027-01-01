import 'features/feed/presentation/widgets/post_extras_view.dart';
import 'core/utils/post_extras.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'state/app_providers.dart';
import 'features/feed/presentation/widgets/feed_post_media.dart';
import 'features/feed/models/post_reaction.dart';
import 'features/feed/models/comment_relationships.dart';
import 'features/feed/presentation/widgets/feed_post_author_line.dart';
import 'features/feed/presentation/widgets/post_background.dart';
import 'features/feed/presentation/widgets/post_snap_badge.dart';
import 'features/feed/presentation/widgets/topic_links.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/soco_skeleton.dart';
import 'features/feed/presentation/widgets/feed_thread_parts.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';
import 'package:flutter/services.dart';
import 'presentation/chat_rich_media.dart'
    show showStickerPicker, createStickerPng;

import 'api.dart';
import 'data/feed_create_queue.dart';
import 'features/feed/data/feed_recovery_policy.dart';
import 'public_post_location.dart';
import 'reaction_participants_sheet.dart';
import 'theme.dart';
import 'localization.dart';
import 'widgets.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';

part 'features/feed/presentation/feed_post_detail/feed_post_detail_data.dart';
part 'features/feed/presentation/feed_post_detail/feed_post_detail_comments.dart';
part 'features/feed/presentation/feed_post_detail/feed_post_detail_article.dart';

/// Rounded branch from a parent avatar's vertical thread line.
class _CommentConnectorPainter extends CustomPainter {
  const _CommentConnectorPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(1, 0)
      ..lineTo(1, size.height - 14)
      ..quadraticBezierTo(1, size.height - 1, 14, size.height - 1)
      ..lineTo(size.width, size.height - 1);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _CommentConnectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Native Dart equivalent of the PWA PostCommentsPage.
/// A single post and its discussion live together, with the composer anchored
/// while the post body and comments can scroll.
class FeedPostDetail extends ConsumerStatefulWidget {
  const FeedPostDetail({
    super.key,
    required this.api,
    required this.initialPost,
    required this.onUpdate,
    this.onReaction,
    required this.onShare,
    required this.onPostAction,
    required this.onCommentAction,
  });

  final Api api;
  final Json initialPost;
  final ValueChanged<Json> onUpdate;
  final Future<void> Function(String emoji, ValueChanged<Json> onPatch)?
  onReaction;
  final Future<void> Function(Json post) onShare;
  final Future<void> Function(Json post, String action) onPostAction;
  final Future<Json?> Function(Json post, Json comment, String action)
  onCommentAction;

  @override
  ConsumerState<FeedPostDetail> createState() => _FeedPostDetailState();
}

class _FeedPostDetailState extends ConsumerState<FeedPostDetail> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  final commentController = TextEditingController();
  final commentFocus = FocusNode();
  late Json post;
  final _translations = <(String, String), Future<String>>{};

  /// SOC-008: comment translations are fetched on request only, so reading a
  /// long thread never spends translation quota by itself.
  final _commentTranslations = <Object, ({String source, String value})>{};
  final _commentTranslating = <(Object, String)>{};

  bool submitting = false;
  late final _draftApi = widget.api;
  late final _draftEpoch = widget.api.generation;
  late final _draftScope = widget.api.chatStateStorageKey;
  FeedCreateIntent? _pendingComment;
  String? _boundDraftKey;
  int? _boundParent;
  bool _pendingLoading = false;
  bool _pendingReadError = false;
  Timer? _commentRecoveryClock;

  bool uploadingCommentMedia = false;
  final _commentAttachments = <int?, List<Json>>{};

  bool liking = false;
  bool saving = false;
  final _pendingCommentLikes = <int, bool>{};
  final _expandedThreads = <Object?>{};
  final _drafts = <Object?, TextEditingValue>{};
  final _commentHistory = <LocalHistoryEntry>[];
  String commentSort = 'newest';

  int? _focusedCommentId;

  @override
  void initState() {
    super.initState();
    post = {...widget.initialPost};
    // Capture identity before the first async storage read.
    final durable = _durableComments;
    final current = _draftCurrent;
    if (durable && current) unawaited(_readPendingComment());
  }

  @override
  void dispose() {
    _commentRecoveryClock?.cancel();
    commentController.dispose();
    commentFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surface = context.sovo.bg;
    final isCommentDetail = _focusedCommentId != null;
    final reply = replyingTo;
    final mention = _replyMention(reply);
    final canCompose =
        !submitting && !_draftBlocked && (!isCommentDetail || reply != null);
    return Dialog.fullscreen(
      backgroundColor: surface,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            SkyAppBar(
              title: tr(
                context,
                isCommentDetail ? 'feed.comment' : 'feed.postTitle',
              ),
              scene: SkyScene.feed,
              backKey: const ValueKey('close-post-detail'),
              backTooltip: isCommentDetail
                  ? MaterialLocalizations.of(context).backButtonTooltip
                  : tr(context, 'feed.closeDetail'),
              onBack: () => Navigator.pop(context),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                key: PageStorageKey(
                  _focusedCommentId == null
                      ? 'post-detail-content'
                      : 'post-detail-comment-$_focusedCommentId',
                ),
                children: [
                  if (isCommentDetail)
                    Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _postArticle(ancestor: true),
                            Padding(
                              padding: const EdgeInsets.only(left: 55),
                              child: _actions(),
                            ),
                          ],
                        ),
                        Positioned(
                          left: 37,
                          top: 64,
                          bottom: 0,
                          width: 2,
                          child: IgnorePointer(
                            child: ColoredBox(
                              color: Theme.of(context).dividerColor,
                            ),
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _postArticle(),
                    _actions(),
                  ],
                  if (post['repostKind'] != 'quick') _thread(),
                  const SizedBox(height: 18),
                ],
              ),
            ),
            if (post['repostKind'] != 'quick')
              Container(
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(
                    top: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                padding: EdgeInsets.fromLTRB(
                  12,
                  8,
                  12,
                  MediaQuery.viewInsetsOf(context).bottom > 0 ? 7 : 13,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_durableComments) _commentRecoveryNotice(),
                    if (_attachments.isNotEmpty)
                      SizedBox(
                        height: 76,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _attachments.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, index) => Stack(
                            children: [
                              SizedBox(
                                width: 72,
                                height: 68,
                                child: FeedPostMedia(
                                  items: [_attachments[index]],
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: IconButton(
                                  tooltip: tr(context, 'feedx.removePhoto'),
                                  onPressed:
                                      !canCompose || uploadingCommentMedia
                                      ? null
                                      : () => setState(() {
                                          _commentAttachments[_focusedCommentId] =
                                              [..._attachments]
                                                ..removeAt(index);
                                        }),
                                  icon: const AppIcon(LucideIcons.x, size: 16),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (uploadingCommentMedia) const LinearProgressIndicator(),
                    Container(
                      key: const ValueKey('post-detail-composer-pill'),
                      constraints: const BoxConstraints(minHeight: 52),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHighest
                            : context.sovo.bg,
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(
                          color: Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Row(
                        children: [
                          UserAvatar(
                            name:
                                widget.api.user['displayName']?.toString() ??
                                '',
                            username: widget.api.user['username']?.toString(),
                            size: 32,
                            circular: true,
                            showShadow: false,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              key: const ValueKey('post-detail-comment-input'),
                              controller: commentController,
                              focusNode: commentFocus,
                              enabled: canCompose,
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(1000),
                              ],
                              minLines: 1,
                              maxLines: 3,
                              decoration: InputDecoration(
                                hintText: isCommentDetail
                                    ? [tr(context, 'feed.reply'), mention]
                                          .where((part) => part.isNotEmpty)
                                          .join(' ')
                                    : tr(context, 'feed.commentPlaceholder'),
                                isDense: true,
                                filled: false,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                              ),
                              style: const TextStyle(fontSize: SocoTokens.body),
                            ),
                          ),
                          _composerTool(
                            LucideIcons.smile,
                            'Emoji',
                            canCompose ? _insertEmoji : null,
                          ),
                          _composerTool(
                            LucideIcons.sticker,
                            'Sticker',
                            canCompose && !uploadingCommentMedia
                                ? () => _attachCommentMedia(sticker: true)
                                : null,
                          ),
                          _composerTool(
                            LucideIcons.image,
                            tr(context, 'profile.photos'),
                            canCompose && !uploadingCommentMedia
                                ? () => _attachCommentMedia()
                                : null,
                          ),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: commentController,
                            builder: (_, value, _) => _composerTool(
                              LucideIcons.sendHorizontal,
                              tr(context, 'feed.sendComment'),
                              canCompose &&
                                      !uploadingCommentMedia &&
                                      (value.text.trim().isNotEmpty ||
                                          _attachments.isNotEmpty)
                                  ? _submit
                                  : null,
                              key: const ValueKey('post-detail-send-comment'),
                              send: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const double _commentInset = 16;

const double _rootAvatarSize = 32;

const double _rootRailLeft = _commentInset + _rootAvatarSize / 2 - 1;

const double _replyInset = 60;

const double _replyAvatarSize = 26;

const double _replyAvatarCenter = _replyInset + _replyAvatarSize / 2;

const double _replyPreviewSize = 20;
