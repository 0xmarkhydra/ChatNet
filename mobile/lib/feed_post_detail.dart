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
import 'features/feed/presentation/widgets/feed_post_author_line.dart';
import 'features/feed/presentation/widgets/post_headline.dart';
import 'features/feed/presentation/widgets/post_background.dart';
import 'features/feed/presentation/widgets/post_snap_badge.dart';
import 'features/feed/presentation/widgets/topic_links.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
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
  final commentController = TextEditingController();
  final commentFocus = FocusNode();
  late Json post;
  final _translations = <(String, String), Future<String>>{};

  /// SOC-008: comment translations are fetched on request only, so reading a
  /// long thread never spends translation quota by itself.
  final _commentTranslations = <Object?, String>{};
  final _commentTranslating = <Object?>{};

  Future<void> _toggleCommentTranslation(Json comment) async {
    final id = comment['id'];
    if (_commentTranslations.containsKey(id)) {
      setState(() => _commentTranslations.remove(id));
      return;
    }
    final text = comment['content']?.toString() ?? '';
    if (text.trim().isEmpty || _commentTranslating.contains(id)) return;
    final preferred =
        ref.read(preferencesProvider).value?.targetLanguage.trim() ?? '';
    final target = preferred.isNotEmpty
        ? preferred
        : UiTranslations.localeOf(context);
    final failedText = tr(context, 'feed.commentTranslateFailed');
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _commentTranslating.add(id));
    try {
      final key = (target, text);
      final value = await _translations.putIfAbsent(key, () async {
        final result = object(
          await widget.api.request('POST', '/api/translate', {
            'text': text,
            'target': target,
          }),
        );
        final translated = result['translatedText']?.toString() ?? '';
        if (translated.trim().isEmpty) throw StateError('Empty translation');
        return translated;
      });
      if (!mounted) return;
      setState(() => _commentTranslations[id] = value);
    } catch (_) {
      _translations.remove((target, text));
      messenger?.showSnackBar(SnackBar(content: Text(failedText)));
    } finally {
      if (mounted) setState(() => _commentTranslating.remove(id));
    }
  }

  String _relative(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final elapsed = DateTime.now().difference(date);
    if (elapsed.inMinutes < 1) return 'Vừa xong';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes} phút trước';
    if (elapsed.inDays < 1) return '${elapsed.inHours} giờ trước';
    if (elapsed.inDays < 7) return '${elapsed.inDays} ngày trước';
    return displayDateTime(value);
  }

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
  bool get _durableComments => _draftApi.supportsFeedDraftRecovery;
  bool get _draftCurrent =>
      mounted &&
      identical(widget.api, _draftApi) &&
      _draftApi.generation == _draftEpoch &&
      _draftApi.chatStateStorageKey == _draftScope;
  String get _commentPath => '/api/posts/$postId/comments';
  bool get _draftBlocked =>
      !_draftCurrent ||
      (_durableComments &&
          (_pendingLoading || _pendingReadError || _pendingComment != null));

  bool uploadingCommentMedia = false;
  final _commentAttachments = <int?, List<Json>>{};
  List<Json> get _attachments =>
      _commentAttachments[_focusedCommentId] ?? const [];
  bool liking = false;
  bool saving = false;
  final _pendingCommentLikes = <int, bool>{};
  final _expandedThreads = <Object?>{};
  final _drafts = <Object?, TextEditingValue>{};
  final _commentHistory = <LocalHistoryEntry>[];
  String commentSort = 'newest';
  bool get newestFirst => commentSort != 'oldest';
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

  int get postId => (post['id'] as num).toInt();

  void _update(Json updated) {
    if (!mounted) return;
    setState(() => post = {...updated});
    widget.onUpdate(updated);
  }

  void _show(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  void _visit(String username) {
    if (username.trim().isEmpty) return;
    // The caller opens the visitor route only AFTER this modal is disposed.
    _returnToPost();
    Navigator.of(context).pop(username.trim());
  }

  Future<void> _like({String emoji = '👍'}) async {
    if (!mounted || liking || post['repostKind'] == 'quick') return;
    final parentReaction = widget.onReaction;
    if (parentReaction != null) {
      setState(() => liking = true);
      try {
        await parentReaction(emoji, (fields) {
          if (mounted) setState(() => post = {...post, ...fields});
        });
      } finally {
        if (mounted) setState(() => liking = false);
      }
      return;
    }
    final id = postId;
    final api = widget.api;
    final epoch = api.generation;
    final previous = postReactionFields(post);
    final optimistic = optimisticPostReaction(post, emoji);
    setState(() => liking = true);
    _update({...post, ...optimistic});
    try {
      final updated = object(
        await api.request(
          'POST',
          '/api/posts/$id/${emoji == '👍' ? 'like' : 'reactions'}',
          emoji == '👍' ? null : {'emoji': emoji},
        ),
      );
      if (!mounted || !identical(widget.api, api) || api.generation != epoch) {
        return;
      }
      if (updated['id'] != id ||
          updated['liked'] is! bool ||
          updated['likes'] is! num) {
        throw const ApiError('Không cập nhật được cảm xúc.');
      }
      _update({...post, ...postReactionFields(updated)});
    } catch (error) {
      if (!mounted || !identical(widget.api, api) || api.generation != epoch) {
        return;
      }
      if (matchesPostReaction(post, optimistic)) {
        _update({...post, ...previous});
      }
      _show('Không cập nhật được cảm xúc: $error');
    } finally {
      if (mounted && identical(widget.api, api) && api.generation == epoch) {
        setState(() => liking = false);
      }
    }
  }

  Future<void> _toggleCommentLike(Json comment) async {
    final id = (comment['id'] as num?)?.toInt();
    if (id == null || _pendingCommentLikes.containsKey(id)) return;
    final desired = comment['liked'] != true;
    setState(() => _pendingCommentLikes[id] = desired);
    try {
      final updated = object(
        await widget.api.request(
          desired ? 'PUT' : 'DELETE',
          '/api/posts/$postId/comments/$id/like',
        ),
      );
      final fresh = objects(
        updated['comments'],
      ).where((item) => item['id'] == id);
      if (fresh.isEmpty || fresh.first['liked'] != desired) {
        throw const ApiError('Chưa xác nhận cập nhật lượt thích.');
      }
      _update({
        ...post,
        'comments': [
          for (final item in objects(post['comments']))
            if (item['id'] == id)
              {...item, 'liked': desired, 'likes': fresh.first['likes']}
            else
              item,
        ],
      });
    } catch (error) {
      _show('Không cập nhật được lượt thích bình luận: $error');
    } finally {
      if (mounted) setState(() => _pendingCommentLikes.remove(id));
    }
  }

  String _authorName(Json comment) {
    final displayName = comment['authorDisplayName']?.toString().trim() ?? '';
    return displayName.isEmpty
        ? comment['author']?.toString() ?? ''
        : displayName;
  }

  String _replyMention(Json? comment) {
    final author = comment?['author']?.toString() ?? '';
    return author.isEmpty ? '' : '@$author';
  }

  Json? get replyingTo {
    final id = _focusedCommentId;
    if (id == null) return null;
    for (final comment in objects(post['comments'])) {
      if (comment['id'] == id) return comment;
    }
    return null;
  }

  void _showCommentThread(int? id) {
    _drafts[_focusedCommentId] = commentController.value;
    setState(() => _focusedCommentId = id);
    commentController.value = _drafts.remove(id) ?? TextEditingValue.empty;
  }

  void _openCommentThread(Json comment) {
    final id = (comment['id'] as num?)?.toInt();
    final route = ModalRoute.of(context);
    if (submitting || id == null || id <= 0 || route == null) return;
    final previous = _focusedCommentId;
    if (id != previous) {
      final entry = LocalHistoryEntry(
        onRemove: () {
          _commentHistory.removeLast();
          if (mounted) {
            commentFocus.unfocus();
            _showCommentThread(previous);
          }
        },
      );
      _commentHistory.add(entry);
      route.addLocalHistoryEntry(entry);
      _showCommentThread(id);
    }
    commentFocus.requestFocus();
  }

  void _returnToPost() {
    while (_commentHistory.isNotEmpty) {
      _commentHistory.last.remove();
    }
  }

  Future<void> _insertEmoji() async {
    final emoji = await showStickerPicker(context);
    if (!_draftCurrent || emoji == null || submitting || _draftBlocked) return;
    final value = commentController.value;
    final start = value.selection.isValid
        ? value.selection.start
        : value.text.length;
    final end = value.selection.isValid ? value.selection.end : start;
    final text = value.text.replaceRange(start, end, emoji);
    if (text.length > 1000) return;
    commentController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    commentFocus.requestFocus();
  }

  Future<void> _attachCommentMedia({bool sticker = false}) async {
    if (uploadingCommentMedia || submitting || _draftBlocked) return;
    final id = _focusedCommentId;
    final existing = _attachments;
    if (existing.length >= 12) return;
    setState(() => uploadingCommentMedia = true);
    try {
      final additions = <Json>[];
      if (sticker) {
        final emoji = await showStickerPicker(context);
        if (!mounted || emoji == null) return;
        final bytes = await createStickerPng(emoji);
        additions.add(
          await widget.api.upload('feed', 'sticker.png', 'image/png', bytes),
        );
      } else {
        final files = await FilePicker.pickFiles(type: FileType.image);
        if (!mounted || files.isEmpty) return;
        if (files.length + existing.length > 12) {
          _show('Chọn tối đa 12 ảnh, mỗi ảnh không quá 20 MB.');
          return;
        }
        for (final file in files) {
          final bytes = await file.readAsBytes();
          if (bytes.length > 20 * 1024 * 1024) {
            throw StateError('Mỗi ảnh không quá 20 MB.');
          }
          final mime = lookupMimeType(file.name, headerBytes: bytes);
          if (mime == null || !mime.startsWith('image/')) {
            throw StateError('Chỉ hỗ trợ ảnh');
          }
          additions.add(
            await widget.api.upload('feed', file.name, mime, bytes),
          );
        }
      }
      if (!_draftCurrent) return;
      setState(() => _commentAttachments[id] = [...existing, ...additions]);
    } catch (error) {
      _show('Không thể tải ảnh: $error');
    } finally {
      if (mounted) setState(() => uploadingCommentMedia = false);
    }
  }

  Future<void> _readPendingComment() async {
    if (!_draftCurrent || !_durableComments || _pendingLoading) return;
    final path = _commentPath;
    setState(() => _pendingLoading = true);
    try {
      final rows = await _draftApi.pendingFeedCreates();
      if (!_draftCurrent || _commentPath != path) return;
      final pending = rows.where((row) => row.path == path).firstOrNull;
      _commentRecoveryClock?.cancel();
      _commentRecoveryClock = pending == null
          ? null
          : Timer.periodic(const Duration(seconds: 5), (_) {
              if (mounted) setState(() {});
            });
      setState(() {
        _pendingComment = pending;
        _pendingReadError = false;
        if (pending == null || pending.key != _boundDraftKey) {
          _boundDraftKey = null;
          _boundParent = null;
        }
      });
    } catch (_) {
      if (_draftCurrent) setState(() => _pendingReadError = true);
    } finally {
      if (_draftCurrent) setState(() => _pendingLoading = false);
    }
  }

  Future<void> _settleComment(FeedCreateIntent row, dynamic response) async {
    if (!_draftCurrent || row.path != _commentPath) {
      throw const FeedQueueError('Comment editor session changed');
    }
    final updated = object(response);
    if (updated['id'] != postId || updated['comments'] is! List) {
      throw const FeedQueueError('Comment acknowledgement mismatch');
    }
    // Update the actual mounted detail and its owning Feed/Profile cache,
    // preserving unrelated top-level post metadata.
    _update({
      ...post,
      'comments': updated['comments'],
      if (updated.containsKey('commentCount'))
        'commentCount': updated['commentCount'],
    });
    // Only the editor owning this exact submitted key may clear its draft.
    // A reopened editor or another reply draft is never cleared by content.
    if (_boundDraftKey == row.key) {
      final parent = _boundParent;
      setState(() {
        _drafts.remove(parent);
        _commentAttachments.remove(parent);
        if (_focusedCommentId == parent) {
          commentController.clear();
          commentFocus.unfocus();
        }
        _boundDraftKey = null;
        _boundParent = null;
      });
    }
  }

  Future<void> _recoverComment({bool discard = false}) async {
    final row = _pendingComment;
    if (!_draftCurrent ||
        !_durableComments ||
        submitting ||
        uploadingCommentMedia ||
        _pendingLoading ||
        _pendingReadError ||
        row == null) {
      return;
    }
    final policy = FeedRecoveryPolicy.forIntent(
      row,
      now: DateTime.now().millisecondsSinceEpoch,
      reconciliationAvailable: _draftApi.feedCreateReplay,
    );
    if (discard ? !policy.canDiscard : !policy.canRetry) return;
    setState(() => submitting = true);
    try {
      if (discard) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr(context, 'feed.recovery.discard')),
            content: Text(tr(context, 'feed.recovery.commentDiscardConfirm')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr(context, 'common.close')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr(context, 'feed.recovery.discard')),
              ),
            ],
          ),
        );
        if (!_draftCurrent || confirmed != true) return;
        await _draftApi.discardUnsentFeedCreate(row.key);
        if (mounted && _draftCurrent) {
          _show(tr(context, 'feed.recovery.discarded'));
        }
      } else {
        await _draftApi.recoverFeedCreate(row.key, reconcile: _settleComment);
        if (mounted && _draftCurrent) {
          _show(tr(context, 'feed.recovery.confirmed'));
        }
      }
    } catch (_) {
      if (mounted && _draftCurrent) {
        _show(tr(context, 'feed.recovery.actionFailed'));
      }
    } finally {
      if (_draftCurrent) {
        await _readPendingComment();
        if (_draftCurrent) setState(() => submitting = false);
      }
    }
  }

  Widget _commentRecoveryNotice() {
    if (!_draftCurrent) {
      return Text(tr(context, 'feed.recovery.sessionChanged'));
    }
    if (_pendingLoading) return const LinearProgressIndicator();
    final row = _pendingComment;
    if (row == null && !_pendingReadError) return const SizedBox.shrink();
    final policy = row == null
        ? null
        : FeedRecoveryPolicy.forIntent(
            row,
            now: DateTime.now().millisecondsSinceEpoch,
            reconciliationAvailable: _draftApi.feedCreateReplay,
          );
    final enabled = !submitting && !uploadingCommentMedia && !_pendingReadError;
    final original = row == null ? null : jsonDecode(row.body);
    final preview = original is Map && original['content'] is String
        ? (original['content'] as String).trim()
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: SocoTokens.space2),
      child: Column(
        key: const ValueKey('comment-draft-recovery'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              context,
              _pendingReadError
                  ? 'feed.recovery.storageUnavailable'
                  : 'feed.recovery.${policy!.status.name}',
            ),
          ),
          if (row != null && !_pendingReadError) ...[
            if (preview.isNotEmpty)
              Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              tr(context, 'feed.recovery.commentPendingHint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          Wrap(
            spacing: SocoTokens.space2,
            children: [
              if (policy?.canRetry == true)
                TextButton(
                  key: const ValueKey('comment-draft-retry'),
                  onPressed: enabled
                      ? () => unawaited(_recoverComment())
                      : null,
                  child: Text(
                    tr(
                      context,
                      row!.confirmedId == null
                          ? 'common.retry'
                          : 'feed.recovery.sync',
                    ),
                  ),
                ),
              if (policy?.canDiscard == true)
                TextButton(
                  key: const ValueKey('comment-draft-discard'),
                  onPressed: enabled
                      ? () => unawaited(_recoverComment(discard: true))
                      : null,
                  child: Text(tr(context, 'feed.recovery.discard')),
                ),
              TextButton(
                key: const ValueKey('comment-draft-refresh'),
                onPressed: !submitting
                    ? () => unawaited(_readPendingComment())
                    : null,
                child: Text(tr(context, 'feed.recovery.refresh')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final text = commentController.text.trim();
    final id = _focusedCommentId;
    final reply = replyingTo;
    final attachments = _attachments;
    if (!_draftCurrent ||
        submitting ||
        uploadingCommentMedia ||
        _draftBlocked ||
        (text.isEmpty && attachments.isEmpty) ||
        (id != null && reply == null)) {
      return;
    }
    final payload = <String, dynamic>{
      'content': text,
      if (attachments.isNotEmpty) 'attachments': attachments,
      if (reply != null) 'parentId': reply['id'],
    };
    setState(() => submitting = true);
    try {
      if (_durableComments) {
        if (!_draftCurrent) {
          throw const FeedQueueError('Comment editor session changed');
        }
        final draft = _draftApi.newFeedDraft(_commentPath, payload);
        _boundDraftKey = draft.key;
        _boundParent = id;
        await _draftApi.submitFeedDraft(draft, reconcile: _settleComment);
        return;
      }
      final updated = object(
        await widget.api.request('POST', _commentPath, payload),
      );
      if (!_draftCurrent) return;
      _drafts.remove(id);
      _commentAttachments.remove(id);
      if (_focusedCommentId == id) {
        commentController.clear();
        commentFocus.unfocus();
      }
      _update(updated);
    } catch (error) {
      if (mounted && _draftCurrent) {
        _show(
          _durableComments
              ? tr(context, 'feed.recovery.actionFailed')
              : 'Không thể gửi bình luận: $error',
        );
      }
    } finally {
      if (_draftCurrent) {
        if (_durableComments) await _readPendingComment();
        if (_draftCurrent) setState(() => submitting = false);
      }
    }
  }

  Future<void> _commentAction(Json comment, String action) async {
    if (action == 'translate') {
      await _toggleCommentTranslation(comment);
      return;
    }
    final updated = await widget.onCommentAction(post, comment, action);
    if (!mounted || updated == null) return;
    _update(updated);
  }

  List<List<Json>> _commentThreads(List<Json> comments) {
    int id(Json comment) => (comment['id'] as num?)?.toInt() ?? 0;

    final threads = <int, List<Json>>{};
    final rootsById = <int, int>{};
    final ordered = [...comments]..sort((a, b) => id(a).compareTo(id(b)));
    for (final comment in ordered) {
      final commentId = id(comment);
      final parentId = (comment['parentId'] as num?)?.toInt();
      final rootId = rootsById[parentId] ?? commentId;
      rootsById[commentId] = rootId;
      (threads[rootId] ??= []).add(comment);
    }
    return threads.values.toList()..sort((left, right) {
      final a = left.first;
      final b = right.first;
      if (commentSort == 'engagement') {
        int score(List<Json> thread) =>
            ((thread.first['likes'] as num?)?.toInt() ?? 0) +
            ((thread.first['threadReplyCount'] as num?)?.toInt() ??
                thread.length - 1);
        final difference = score(right) - score(left);
        if (difference != 0) return difference;
      }
      final aDate = DateTime.tryParse(a['createdAt']?.toString() ?? '');
      final bDate = DateTime.tryParse(b['createdAt']?.toString() ?? '');
      final byDate = aDate != null && bDate != null
          ? aDate.compareTo(bDate)
          : 0;
      final order = byDate == 0 ? id(a).compareTo(id(b)) : byDate;
      return newestFirst ? -order : order;
    });
  }

  static const double _commentInset = 16;
  static const double _rootAvatarSize = 32;
  static const double _rootRailLeft = _commentInset + _rootAvatarSize / 2 - 1;
  static const double _replyInset = 60;
  static const double _replyAvatarSize = 26;
  static const double _replyAvatarCenter = _replyInset + _replyAvatarSize / 2;
  static const double _replyPreviewSize = 20;

  Widget _commentTile(
    Json comment, {
    bool reply = false,
    bool connectToReplies = false,
    bool hasNextReply = false,
    bool connectToPreview = false,
    Json? parent,
  }) {
    final username = comment['author']?.toString() ?? '';
    final display = _authorName(comment);
    final mine = username == widget.api.user['username'];
    final initialLiked = comment['liked'] == true;
    final pendingLike = _pendingCommentLikes[comment['id']];
    final liked = pendingLike ?? initialLiked;
    final count =
        ((comment['likes'] as num?)?.toInt() ?? (initialLiked ? 1 : 0)) +
        (liked ? 1 : 0) -
        (initialLiked ? 1 : 0);
    final content = comment['content']?.toString() ?? '';
    final parentAuthor = parent?['author']?.toString() ?? '';
    final mention = '@$parentAuthor';
    final hasMention =
        parentAuthor.isNotEmpty &&
        (content == mention || content.startsWith('$mention '));
    final replyCount = objects(
      post['comments'],
    ).where((item) => item['parentId'] == comment['id']).length;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final connectorColor = theme.dividerColor;
    final muted = dark ? scheme.onSurfaceVariant : socoMuted;
    final accent = dark ? scheme.secondary : socoBlue;
    final reaction = dark ? scheme.error : SocoTokens.reactionLike;
    return Stack(
      key: ValueKey('post-comment-${comment['id']}'),
      children: [
        if (connectToReplies && !reply)
          Positioned(
            left: _rootRailLeft,
            top: SocoTokens.space3 + _rootAvatarSize + 6,
            bottom: 0,
            width: 2,
            child: ColoredBox(color: connectorColor),
          ),
        if (reply) ...[
          if (hasNextReply)
            Positioned(
              left: _rootRailLeft,
              top: 0,
              bottom: 0,
              width: 2,
              child: ColoredBox(color: connectorColor),
            ),
          Positioned(
            left: _rootRailLeft,
            top: 0,
            width: _replyInset - _rootRailLeft - 6,
            height: SocoTokens.space3 + _replyAvatarSize / 2 + 1,
            child: CustomPaint(
              painter: _CommentConnectorPainter(connectorColor),
            ),
          ),
        ],
        if (connectToPreview)
          Positioned(
            left: _replyAvatarCenter - 1,
            top: SocoTokens.space3 + _replyAvatarSize + SocoTokens.space1,
            bottom: 0,
            width: 2,
            child: ColoredBox(color: connectorColor),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            reply ? _replyInset : _commentInset,
            12,
            16,
            12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => _visit(username),
                child: SizedBox.square(
                  dimension: SocoTokens.touch,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: UserAvatar(
                      name: display,
                      username: username,
                      size: reply ? _replyAvatarSize : _rootAvatarSize,
                      circular: true,
                      showShadow: false,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: SocoTokens.space1),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.start,
                            spacing: 8,
                            children: [
                              InkWell(
                                onTap: () => _visit(username),
                                child: Text(
                                  display,
                                  style: TextStyle(
                                    fontSize: SocoTokens.body,
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                              Text(
                                _relative(comment['createdAt']),
                                style: TextStyle(
                                  fontSize: SocoTokens.caption,
                                  color: muted,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          key: ValueKey('post-comment-menu-${comment['id']}'),
                          tooltip: tr(context, 'feed.commentOptions'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 150),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: muted,
                            minimumSize: const Size.square(SocoTokens.touch),
                            maximumSize: const Size.square(SocoTokens.touch),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.standard,
                          ),
                          icon: const AppIcon(
                            LucideIcons.ellipsis,
                            size: SocoTokens.iconSm,
                          ),
                          onSelected: (value) => _commentAction(comment, value),
                          itemBuilder: (_) => [
                            if (content.trim().isNotEmpty)
                              PopupMenuItem(
                                value: 'translate',
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const AppIcon(
                                      LucideIcons.languages,
                                      size: SocoTokens.iconMd,
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        tr(
                                          context,
                                          _commentTranslations.containsKey(
                                                comment['id'],
                                              )
                                              ? 'feed.commentOriginal'
                                              : 'feed.translateComment',
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (mine) ...[
                              PopupMenuItem(
                                value: 'edit',
                                child: Text(tr(context, 'feed.editComment')),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(tr(context, 'feed.deleteComment')),
                              ),
                            ] else
                              PopupMenuItem(
                                value: 'report',
                                child: Text(tr(context, 'feed.reportComment')),
                              ),
                          ],
                        ),
                      ],
                    ),
                    if (content.isNotEmpty)
                      Text.rich(
                        TextSpan(
                          children: [
                            if (hasMention)
                              TextSpan(
                                text: _authorName(parent!),
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            TextSpan(
                              text: hasMention
                                  ? content.substring(mention.length)
                                  : content,
                            ),
                          ],
                        ),
                        style: const TextStyle(
                          fontSize: SocoTokens.body,
                          height: 1.4,
                        ),
                      ),
                    if (_commentTranslating.contains(comment['id']))
                      for (final width in [0.9, 0.6])
                        FractionallySizedBox(
                          widthFactor: width,
                          child: Container(
                            margin: const EdgeInsets.only(top: 6),
                            height: 12,
                            decoration: BoxDecoration(
                              color: dark
                                  ? SocoDarkColors.skeletonHighlight
                                  : socoLine,
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusSm,
                              ),
                            ),
                          ),
                        ),
                    if (_commentTranslations[comment['id']]
                        case final translated?)
                      Container(
                        key: ValueKey(
                          'post-comment-translation-${comment['id']}',
                        ),
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: dark
                              ? SocoDarkColors.accentSoft.withAlpha(0x40)
                              : SocoTokens.accentSoft,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(10),
                          ),
                          border: Border(
                            left: BorderSide(color: accent, width: 3),
                          ),
                        ),
                        child: Text(
                          translated,
                          style: TextStyle(
                            fontSize: SocoTokens.body,
                            height: 1.4,
                          ),
                        ),
                      ),
                    if (objects(comment['attachments']).isNotEmpty) ...[
                      const SizedBox(height: 8),
                      FeedPostMedia(items: objects(comment['attachments'])),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        InkWell(
                          key: ValueKey('post-comment-like-${comment['id']}'),
                          onTap: pendingLike == null
                              ? () => _toggleCommentLike(comment)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                AppIcon(
                                  LucideIcons.heart,
                                  selected: liked,
                                  color: liked ? reaction : muted,
                                ),
                                if (count > 0) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    '$count',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: SocoTokens.caption,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        Tooltip(
                          message: tr(context, 'feed.reply'),
                          child: InkWell(
                            key: ValueKey(
                              'post-comment-reply-${comment['id']}',
                            ),
                            onTap: submitting
                                ? null
                                : () => _openCommentThread(comment),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  AppIcon(
                                    LucideIcons.messageCircle,
                                    color: muted,
                                  ),
                                  if (replyCount > 0) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '$replyCount',
                                      style: TextStyle(
                                        fontSize: SocoTokens.caption,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _commentGroup(List<Json> thread, Map<Object?, Json> byId) {
    final root = thread.first;
    final replies = thread.skip(1).toList();
    final rootId = root['id'];
    final expanded = _expandedThreads.contains(rootId);
    final visible = expanded ? replies : replies.take(1).toList();
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _commentTile(
          root,
          parent: byId[root['parentId']],
          connectToReplies: visible.isNotEmpty,
        ),
        for (var index = 0; index < visible.length; index++)
          _commentTile(
            visible[index],
            parent: byId[visible[index]['parentId']],
            reply: true,
            hasNextReply: index < visible.length - 1,
            connectToPreview: !expanded && replies.length > 1,
          ),
        if (replies.length > 1)
          _replyToggle(rootId, expanded ? null : replies[1]),
      ],
    );
    return Container(
      key: ValueKey('post-comment-group-$rootId'),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: MediaQuery.disableAnimationsOf(context)
          ? content
          : AnimatedSize(
              duration: SocoTokens.motionNormal,
              alignment: Alignment.topCenter,
              curve: Curves.easeOut,
              child: content,
            ),
    );
  }

  Widget _replyToggle(Object? rootId, Json? preview) {
    final expanded = preview == null;
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        if (preview != null)
          Positioned(
            left: _replyAvatarCenter - 1,
            top: 0,
            height: (SocoTokens.touch - _replyPreviewSize) / 2,
            width: 2,
            child: ColoredBox(color: Theme.of(context).dividerColor),
          ),
        Padding(
          padding: const EdgeInsets.only(
            left: _replyAvatarCenter - _replyPreviewSize / 2,
            right: SocoTokens.space4,
          ),
          child: Semantics(
            expanded: expanded,
            child: TextButton(
              key: ValueKey('post-comment-replies-$rootId'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
                foregroundColor: socoMuted,
                textStyle: const TextStyle(
                  fontFamily: kSovoFontFamily,
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w400,
                ),
              ),
              onPressed: () => setState(() {
                if (!_expandedThreads.remove(rootId)) {
                  _expandedThreads.add(rootId);
                }
              }),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 34,
                      child: preview == null
                          ? const AppIcon(
                              LucideIcons.chevronUp,
                              size: SocoTokens.iconSm,
                            )
                          : Stack(
                              key: ValueKey(
                                'post-comment-reply-preview-$rootId',
                              ),
                              alignment: Alignment.centerLeft,
                              children: [
                                UserAvatar(
                                  name: _authorName(preview),
                                  username: preview['author']?.toString(),
                                  size: _replyPreviewSize,
                                  circular: true,
                                  showShadow: false,
                                  fetchProfileImage: !widget.api.isDemo,
                                ),
                                Positioned(
                                  right: 0,
                                  child: Container(
                                    width: _replyPreviewSize,
                                    height: _replyPreviewSize,
                                    decoration: BoxDecoration(
                                      color: colors.onSurface,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: colors.surface),
                                    ),
                                    alignment: Alignment.center,
                                    child: AppIcon(
                                      LucideIcons.arrowDown,
                                      size: SocoTokens.caption,
                                      color: colors.surface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Flexible(
                    child: Text(
                      tr(
                        context,
                        expanded ? 'feed.hideReplies' : 'feed.showMoreReplies',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _openTopic(String topic) => Navigator.of(context).pushNamed(
    Uri(
      path: '/discover',
      queryParameters: {'tab': 'topics', 'topic': topic},
    ).toString(),
  );

  Widget _postArticle({bool ancestor = false}) {
    final author = post['author']?.toString() ?? '';
    final display = post['authorDisplayName']?.toString().isNotEmpty == true
        ? post['authorDisplayName'].toString()
        : author;
    final extras = PostExtras.parse(post['content']?.toString() ?? '');
    final caption = extras.caption;
    final background = postBackgroundDecoration(
      post['background']?.toString() ?? '',
    );
    return Container(
      key: const ValueKey('post-detail-original-article'),
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post['repostKind'] == 'quick')
            const Padding(
              padding: EdgeInsets.only(bottom: 9),
              child: Row(
                children: [
                  AppIcon(
                    LucideIcons.repeat2,
                    size: SocoTokens.iconSm,
                    color: socoMuted,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Đã đăng lại',
                    style: TextStyle(
                      color: socoMuted,
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UserAvatar(
                name: display,
                username: author,
                size: 44,
                circular: true,
                showShadow: false,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FeedPostAuthorLine(
                      name: display,
                      time: _relative(
                        post['createdAt'],
                      ).replaceFirst(' trước', ''),
                      visibility: post['visibility']?.toString(),
                      onAuthorTap: () => _visit(author),
                      authorKey: const ValueKey('post-detail-author'),
                      headline: PostHeadline.applies(extras)
                          ? PostHeadline(
                              name: display,
                              extras: extras,
                              onAuthorTap: () => _visit(author),
                              onUserTap: _visit,
                            )
                          : null,
                      location:
                          post['visibility'] == 'public' &&
                              post['publishLocation'] is Map
                          ? PublicPostLocationLink(post: post)
                          : null,
                    ),
                    PostSnapBadge(post: post),
                    TopicLinks(post: post, onOpen: _openTopic),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr(context, 'feed.postOptions'),
                onPressed: () => widget.onPostAction(post, 'options'),
                icon: const AppIcon(
                  LucideIcons.ellipsis,
                  size: SocoTokens.iconSm,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: socoMuted,
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(left: ancestor ? 55 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (caption.trim().isNotEmpty) ...[
                  const SizedBox(height: 13),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(background == null ? 0 : 20),
                    decoration: background,
                    child: TranslatedPostText(
                      text: caption,
                      api: widget.api,
                      cache: _translations,
                      target:
                          ref
                              .watch(preferencesProvider)
                              .value
                              ?.targetLanguage ??
                          '',
                      colored: background != null,
                      onOpen: () {},
                      maxLines: null,
                      fontSize: SocoTokens.body,
                      linkFontSize: SocoTokens.caption,
                    ),
                  ),
                ],
                PostExtrasView(content: post['content'], showMeta: false),
                if (objects(post['attachments']).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  FeedPostMedia(
                    items: objects(post['attachments']),
                    post: post,
                    onLike: liking
                        ? null
                        : () => _like(emoji: togglePostReactionEmoji(post)),
                    onAction: (action) async {
                      if (!mounted) return;
                      switch (action) {
                        case 'comment':
                          if (submitting) return;
                          _returnToPost();
                          commentFocus.requestFocus();
                        case 'repost':
                          await widget.onShare(post);
                        case 'share':
                          await widget.onPostAction(post, 'share');
                      }
                    },
                  ),
                ],
                if (post['originalPost'] is Map) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey('post-detail-original-preview'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F7FB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: socoLine),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (post['originalPost'] as Map)['authorDisplayName']
                                  ?.toString() ??
                              (post['originalPost'] as Map)['author']
                                  ?.toString() ??
                              '',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          PostExtras.parse(
                            (post['originalPost'] as Map)['content']
                                    ?.toString() ??
                                '',
                          ).caption,
                          maxLines: 8,
                          overflow: TextOverflow.ellipsis,
                        ),
                        PostExtrasView(
                          content: (post['originalPost'] as Map)['content'],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final updated = object(
        await widget.api.request('POST', '/api/posts/$postId/save'),
      );
      if (updated['saved'] is! bool) {
        throw const ApiError('Không cập nhật được bài đã lưu.');
      }
      _update({...post, ...updated});
    } catch (error) {
      _show(error.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _showActivity() {
    final likes = (post['likes'] as num?)?.toInt() ?? 0;
    final reactions = objects(post['reactions']);
    showReactionParticipants(
      context,
      api: widget.api,
      id: postId,
      isPost: true,
      reactions: reactions.isEmpty && likes > 0
          ? [
              {'emoji': '👍', 'count': likes},
            ]
          : reactions,
    );
  }

  Future<void> _chooseReaction() async {
    final current = post['myReaction']?.toString();
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            heightFactor: 1,
            child: Material(
              color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 3,
                  runSpacing: 4,
                  children: [
                    for (final item in ['👍', '❤️', '😂', '😮', '😢', '😡'])
                      Semantics(
                        selected: item == current,
                        child: TextButton(
                          key: ValueKey('post-detail-reaction-$item'),
                          onPressed: () => Navigator.pop(ctx, item),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.square(44),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: const CircleBorder(),
                            backgroundColor: item == current
                                ? Theme.of(ctx).colorScheme.primaryContainer
                                : null,
                          ),
                          child: Text(
                            item,
                            style: TextStyle(
                              fontSize: item == current ? 26 : 22,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && selected != null) await _like(emoji: selected);
  }

  Widget _actions() {
    final reaction = post['myReaction']?.toString() ?? '';
    final liked = post['liked'] == true || reaction.isNotEmpty;
    final saved = post['saved'] == true;
    Widget action(
      String key,
      String label,
      IconData icon,
      int count,
      VoidCallback? tap, {
      Color color = socoMuted,
      VoidCallback? longPress,
      bool selected = false,
    }) => Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        enabled: tap != null,
        child: InkWell(
          key: ValueKey(key),
          onTap: tap,
          onLongPress: longPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SocoTokens.space2,
              vertical: SocoTokens.space3,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(icon, color: color, selected: selected),
                if (count > 0) ...[
                  const SizedBox(width: 5),
                  Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: SocoTokens.body,
                      color: socoMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (post['repostKind'] == 'quick') {
      return Align(
        alignment: Alignment.centerLeft,
        child: action(
          'post-detail-share',
          tr(context, 'feed.repost'),
          LucideIcons.repeat2,
          (post['repostCount'] as num?)?.toInt() ?? 0,
          () => widget.onShare(post),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      color: Theme.of(context).colorScheme.surface,
      child: Wrap(
        spacing: 4,
        children: [
          action(
            'post-detail-like',
            tr(context, liked ? 'feed.unlike' : 'feed.like'),
            LucideIcons.heart,
            (post['likes'] as num?)?.toInt() ?? 0,
            liking
                ? null
                : () => _like(
                    emoji: reaction.isNotEmpty
                        ? reaction
                        : (liked ? '👍' : '❤️'),
                  ),
            color: liked ? SocoTokens.reactionLike : socoMuted,
            longPress: liking ? null : _chooseReaction,
            selected: liked,
          ),
          action(
            'post-detail-focus-comment',
            tr(context, 'feed.comment'),
            LucideIcons.messageCircle,
            (post['commentCount'] as num?)?.toInt() ??
                objects(post['comments']).length,
            () {
              if (submitting) return;
              _returnToPost();
              commentFocus.requestFocus();
            },
          ),
          action(
            'post-detail-repost',
            tr(context, 'feed.repost'),
            LucideIcons.repeat2,
            (post['repostCount'] as num?)?.toInt() ?? 0,
            () => widget.onShare(post),
          ),
          action(
            'post-detail-share',
            tr(context, 'feed.share'),
            LucideIcons.send,
            0,
            () => widget.onPostAction(post, 'share'),
          ),
          action(
            'post-detail-save',
            tr(context, saved ? 'feed.unsavePost' : 'feed.savePost'),
            LucideIcons.bookmark,
            0,
            saving ? null : _save,
            selected: saved,
          ),
        ],
      ),
    );
  }

  /// Sort button sized to the selected label, like the web dropdown.
  Widget _sortMenu(String key) {
    const labels = {
      'newest': 'feed.newest',
      'oldest': 'feed.oldest',
      'engagement': 'feed.engagement',
    };
    return PopupMenuButton<String>(
      key: ValueKey(key),
      initialValue: commentSort,
      onSelected: (value) => setState(() => commentSort = value),
      itemBuilder: (_) => [
        for (final entry in labels.entries)
          PopupMenuItem(
            value: entry.key,
            child: Text(tr(context, entry.value)),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SocoTokens.touch),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            const AppIcon(LucideIcons.arrowDownUp),
            Flexible(
              child: Text(
                tr(context, labels[commentSort]!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: SocoTokens.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const AppIcon(LucideIcons.chevronDown, size: SocoTokens.iconSm),
          ],
        ),
      ),
    );
  }

  Widget _commentDetail(
    Json focused,
    List<Json> comments,
    Map<Object?, Json> byId,
  ) {
    final ancestors = <Json>[];
    final seen = <Object?>{focused['id']};
    var parent = byId[focused['parentId']];
    while (parent != null && seen.add(parent['id'])) {
      ancestors.add(parent);
      parent = byId[parent['parentId']];
    }

    final children = <Object?, List<Json>>{};
    for (final comment in comments) {
      (children[comment['parentId']] ??= []).add(comment);
    }
    List<Json> ordered(Object? id) {
      return [...(children[id] ?? const <Json>[])]..sort((a, b) {
        if (commentSort == 'engagement') {
          final difference =
              ((b['likes'] as num?) ?? 0).toInt() -
              ((a['likes'] as num?) ?? 0).toInt();
          if (difference != 0) return difference;
        }
        final order = (a['id'] as num).compareTo(b['id'] as num);
        return newestFirst ? -order : order;
      });
    }

    final direct = ordered(
      focused['id'],
    ).where((comment) => !seen.contains(comment['id'])).toList();
    final hasReplies = direct.isNotEmpty;
    final initialLiked = focused['liked'] == true;
    final liked = _pendingCommentLikes[focused['id']] ?? initialLiked;
    final commentLikes =
        ((focused['likes'] as num?)?.toInt() ?? 0) +
        (liked ? 1 : 0) -
        (initialLiked ? 1 : 0);
    List<Json> branch(Json root) {
      final visited = <Object?>{...seen, root['id']};
      final result = <Json>[root];
      final queue = ordered(root['id']);
      while (queue.isNotEmpty) {
        final next = queue.removeAt(0);
        if (!visited.add(next['id'])) continue;
        result.add(next);
        queue.insertAll(0, ordered(next['id']));
      }
      return result;
    }

    return Column(
      key: const ValueKey('comment-detail-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final comment in ancestors.reversed)
          _commentTile(
            comment,
            parent: byId[comment['parentId']],
            connectToReplies: true,
          ),
        _commentTile(focused, parent: byId[focused['parentId']]),
        if (hasReplies || commentLikes > 0) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
            child: OverflowBar(
              alignment: hasReplies
                  ? MainAxisAlignment.spaceBetween
                  : MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                if (hasReplies) _sortMenu('comment-detail-sort'),
                if (commentLikes > 0)
                  TextButton(
                    key: const ValueKey('comment-detail-reactions'),
                    onPressed: () => showReactionParticipants(
                      context,
                      api: widget.api,
                      id: (focused['id'] as num).toInt(),
                      isPost: true,
                      commentPostId: postId,
                      reactions: [
                        {'emoji': '❤️', 'count': commentLikes},
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr(context, 'feed.viewActivity'),
                          style: const TextStyle(
                            fontSize: SocoTokens.caption,
                            color: socoMuted,
                          ),
                        ),
                        const AppIcon(
                          LucideIcons.chevronRight,
                          size: SocoTokens.iconSm,
                          color: socoMuted,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (hasReplies) const Divider(height: 1),
          for (final root in direct) _commentGroup(branch(root), byId),
        ],
      ],
    );
  }

  Widget _composerTool(
    IconData icon,
    String label,
    VoidCallback? onTap, {
    Key? key,
    bool send = false,
  }) {
    return IconButton(
      key: key,
      tooltip: label,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: send ? socoBlue : socoMuted,
        disabledForegroundColor: (send ? socoBlue : socoMuted).withValues(
          alpha: .4,
        ),
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ),
      icon: AppIcon(icon, size: 18),
    );
  }

  Widget _thread() {
    final comments = objects(post['comments']);
    final byId = {for (final comment in comments) comment['id']: comment};
    if (_focusedCommentId != null) {
      final focused = byId[_focusedCommentId];
      return focused == null
          ? Padding(
              padding: const EdgeInsets.all(SocoTokens.space4),
              child: Text(tr(context, 'feed.noComments')),
            )
          : _commentDetail(focused, comments, byId);
    }
    final threads = _commentThreads(comments);
    final hasComments = threads.isNotEmpty;
    final hasLikes = ((post['likes'] as num?)?.toInt() ?? 0) > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasComments || hasLikes)
          Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            width: double.infinity,
            child: Wrap(
              alignment: hasComments
                  ? WrapAlignment.spaceBetween
                  : WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (hasComments) _sortMenu('post-comment-sort'),
                if (hasLikes)
                  TextButton(
                    key: const ValueKey('post-detail-reactions'),
                    onPressed: _showActivity,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          tr(context, 'feed.viewActivity'),
                          style: const TextStyle(
                            fontSize: SocoTokens.caption,
                            color: socoMuted,
                          ),
                        ),
                        const AppIcon(
                          LucideIcons.chevronRight,
                          size: SocoTokens.iconSm,
                          color: socoMuted,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

        if (!hasComments)
          Padding(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Text(
              tr(context, 'feed.noComments'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        for (final thread in threads) _commentGroup(thread, byId),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final isCommentDetail = _focusedCommentId != null;
    final reply = replyingTo;
    final mention = _replyMention(reply);
    final canCompose =
        !submitting && !_draftBlocked && (!isCommentDetail || reply != null);
    return Dialog.fullscreen(
      backgroundColor: surface,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: surface,
                border: Border(
                  bottom: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('close-post-detail'),
                    tooltip: isCommentDetail
                        ? MaterialLocalizations.of(context).backButtonTooltip
                        : tr(context, 'feed.closeDetail'),
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                    ),
                    icon: const AppIcon(LucideIcons.arrowLeft),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    tr(
                      context,
                      isCommentDetail ? 'feed.comment' : 'feed.postTitle',
                    ),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: SocoTokens.section,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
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
                                  tooltip: 'Xóa ảnh',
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
                            : socoCanvas,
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
                            'Ảnh',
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
