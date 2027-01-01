part of '../../../../feed_post_detail.dart';

/// Comment drafts, likes, replies and sending.
extension _PostDetailData on _FeedPostDetailState {
  Future<void> _toggleCommentTranslation(Json comment) async {
    final Object? id = comment['id'];
    final text = comment['content']?.toString() ?? '';
    if (id == null || text.trim().isEmpty || !_draftCurrent) return;
    if (_commentTranslations[id]?.source == text) {
      _rebuild(() => _commentTranslations.remove(id));
      return;
    }
    final pendingKey = (id, text);
    if (_commentTranslating.contains(pendingKey)) return;
    bool isCurrent() =>
        _draftCurrent &&
        objects(post['comments']).any(
          (item) => item['id'] == id && item['content']?.toString() == text,
        );
    final preferred =
        ref.read(preferencesProvider).value?.targetLanguage.trim() ?? '';
    final target = preferred.isNotEmpty
        ? preferred
        : UiTranslations.localeOf(context);
    final failedText = tr(context, 'feed.commentTranslateFailed');
    final messenger = ScaffoldMessenger.maybeOf(context);
    _rebuild(() => _commentTranslating.add(pendingKey));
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
      if (!isCurrent()) return;
      _rebuild(() => _commentTranslations[id] = (source: text, value: value));
    } catch (_) {
      _translations.remove((target, text));
      if (isCurrent()) {
        messenger?.showSnackBar(SnackBar(content: Text(failedText)));
      }
    } finally {
      if (mounted) _rebuild(() => _commentTranslating.remove(pendingKey));
    }
  }

  String _relative(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final elapsed = DateTime.now().difference(date);
    if (elapsed.inMinutes < 1) return tr(context, 'contacts.justNow');
    if (elapsed.inHours < 1)
      return tr(
        context,
        'contacts.minutesAgo',
      ).replaceFirst('{n}', '${elapsed.inMinutes}');
    if (elapsed.inDays < 1)
      return tr(
        context,
        'feedx.hoursAgo',
      ).replaceFirst('{n}', '${elapsed.inHours}');
    if (elapsed.inDays < 7)
      return tr(
        context,
        'feedx.daysAgo',
      ).replaceFirst('{n}', '${elapsed.inDays}');
    return displayDateTime(context, value);
  }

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

  List<Json> get _attachments =>
      _commentAttachments[_focusedCommentId] ?? const [];

  bool get newestFirst => commentSort != 'oldest';

  int get postId => (post['id'] as num).toInt();

  void _update(Json updated) {
    if (!mounted) return;
    _rebuild(() => post = {...updated});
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
      _rebuild(() => liking = true);
      try {
        await parentReaction(emoji, (fields) {
          if (mounted) _rebuild(() => post = {...post, ...fields});
        });
      } finally {
        if (mounted) _rebuild(() => liking = false);
      }
      return;
    }
    final id = postId;
    final api = widget.api;
    final epoch = api.generation;
    final previous = postReactionFields(post);
    final optimistic = optimisticPostReaction(post, emoji);
    _rebuild(() => liking = true);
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
        throw ApiError(tr(context, 'feedx.reactionFailed'));
      }
      _update({...post, ...postReactionFields(updated)});
    } catch (error) {
      if (!mounted || !identical(widget.api, api) || api.generation != epoch) {
        return;
      }
      if (matchesPostReaction(post, optimistic)) {
        _update({...post, ...previous});
      }
      _show(tr(context, 'feedx.reactionFailed'));
    } finally {
      if (mounted && identical(widget.api, api) && api.generation == epoch) {
        _rebuild(() => liking = false);
      }
    }
  }

  Future<void> _toggleCommentLike(Json comment) async {
    final id = (comment['id'] as num?)?.toInt();
    if (!_draftCurrent || id == null || _pendingCommentLikes.containsKey(id)) {
      return;
    }
    final desired = comment['liked'] != true;
    final failedText = tr(context, 'feedx.commentLikeFailed');
    _rebuild(() => _pendingCommentLikes[id] = desired);
    try {
      final updated = object(
        await widget.api.request(
          desired ? 'PUT' : 'DELETE',
          '/api/posts/$postId/comments/$id/like',
        ),
      );
      if (!_draftCurrent) return;
      final fresh = objects(
        updated['comments'],
      ).where((item) => item['id'] == id);
      if (fresh.isEmpty || fresh.first['liked'] != desired) {
        throw ApiError(failedText);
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
    } catch (_) {
      if (_draftCurrent) _show(failedText);
    } finally {
      if (mounted) _rebuild(() => _pendingCommentLikes.remove(id));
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
    _rebuild(() => _focusedCommentId = id);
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
    _rebuild(() => uploadingCommentMedia = true);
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
          _show(tr(context, 'feedx.imageLimit'));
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
      _rebuild(() => _commentAttachments[id] = [...existing, ...additions]);
    } catch (error) {
      _show(tr(context, 'feedx.imageFailed'));
    } finally {
      if (mounted) _rebuild(() => uploadingCommentMedia = false);
    }
  }

  Future<void> _readPendingComment() async {
    if (!_draftCurrent || !_durableComments || _pendingLoading) return;
    final path = _commentPath;
    _rebuild(() => _pendingLoading = true);
    try {
      final rows = await _draftApi.pendingFeedCreates();
      if (!_draftCurrent || _commentPath != path) return;
      final pending = rows.where((row) => row.path == path).firstOrNull;
      _commentRecoveryClock?.cancel();
      _commentRecoveryClock = pending == null
          ? null
          : Timer.periodic(const Duration(seconds: 5), (_) {
              if (mounted) _rebuild(() {});
            });
      _rebuild(() {
        _pendingComment = pending;
        _pendingReadError = false;
        if (pending == null || pending.key != _boundDraftKey) {
          _boundDraftKey = null;
          _boundParent = null;
        }
      });
    } catch (_) {
      if (_draftCurrent) _rebuild(() => _pendingReadError = true);
    } finally {
      if (_draftCurrent) _rebuild(() => _pendingLoading = false);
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
      _rebuild(() {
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
    _rebuild(() => submitting = true);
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
        if (_draftCurrent) _rebuild(() => submitting = false);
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
    _rebuild(() => submitting = true);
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
              : tr(context, 'feedx.commentFailed'),
        );
      }
    } finally {
      if (_draftCurrent) {
        if (_durableComments) await _readPendingComment();
        if (_draftCurrent) _rebuild(() => submitting = false);
      }
    }
  }
}
