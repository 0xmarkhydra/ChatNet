part of '../../../../feed_screen.dart';

/// Post options, reports and the composer pickers.
extension _FeedPostOptions on _FeedScreenState {
  Future<void> _showPostOptions(Json post) async {
    if (!mounted) return;
    final visit = _captureFeedVisit();
    final mine = post['author'] == visit.api.user['username'];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.sovo.surface,
      builder: (sheetContext) {
        Widget option(
          String key,
          IconData icon,
          String label, {
          bool danger = false,
        }) {
          final ink = danger ? colors.error : (context.sovo.text);
          return ListTile(
            leading: AppIcon(icon, size: 22, color: ink),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            minTileHeight: 52,
            onTap: () {
              Navigator.pop(sheetContext);
              if (visit.isCurrent()) _postAction(post, key);
            },
          );
        }

        return Padding(
          key: const ValueKey('feed-post-options-sheet'),
          padding: const EdgeInsets.only(bottom: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 13),
                child: Text(
                  tr(sheetContext, 'feed.postOptions'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: context.sovo.text,
                  ),
                ),
              ),
              option(
                'save',
                LucideIcons.bookmark,
                post['saved'] == true
                    ? tr(context, 'feedx.unsave')
                    : tr(context, 'feed.savePost'),
              ),
              option('share', LucideIcons.share2, tr(context, 'feedx.share')),
              option('copy', LucideIcons.link, tr(context, 'feedx.copyLink')),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                child: Divider(height: 1),
              ),
              if (mine) ...[
                if (post['repostKind'] != 'quick')
                  option('edit', LucideIcons.pencil, tr(context, 'feedx.edit')),
                option(
                  'delete',
                  LucideIcons.trash2,
                  post['repostKind'] == 'quick'
                      ? tr(context, 'feed.shareSheet.undoRepost')
                      : tr(context, 'feedx.delete'),
                  danger: true,
                ),
              ] else
                option('report', LucideIcons.flag, tr(context, 'feedx.report')),
            ],
          ),
        );
      },
    );
  }

  Future<void> _postAction(Json post, String action) async {
    if (!mounted) return;
    final (:api, :isCurrent) = _captureFeedVisit();
    final id = (post['id'] as num).toInt();
    switch (action) {
      case 'share':
        try {
          final box = context.findRenderObject() as RenderBox?;
          await SharePlus.instance.share(
            ShareParams(
              text: postShareUri(
                id,
                username: post['author']?.toString(),
              ).toString(),
              sharePositionOrigin: box == null
                  ? const Rect.fromLTWH(0, 0, 1, 1)
                  : box.localToGlobal(Offset.zero) & box.size,
            ),
          );
        } catch (err) {
          if (mounted && isCurrent()) _show(tr(context, 'feedx.shareFailed'));
        }
        return;
      case 'copy':
        final link = postShareUri(
          id,
          username: post['author']?.toString(),
        ).toString();
        await Clipboard.setData(ClipboardData(text: link));
        if (mounted && isCurrent()) _show(tr(context, 'feedx.linkCopied'));
        return;
      case 'save':
        try {
          final updated = object(
            await api.request('POST', '/api/posts/$id/save'),
          );
          if (!mounted || !isCurrent()) return;
          _applyUpdatedPost(updated);
          _show(
            updated['saved'] == true
                ? tr(context, 'feedx.saved')
                : tr(context, 'feedx.unsaved'),
          );
        } catch (err) {
          if (isCurrent()) _show(err.toString());
        }
        return;
      case 'delete':
        final yes =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(
                  post['repostKind'] == 'quick'
                      ? tr(context, 'feedx.undoRepostAsk')
                      : tr(context, 'feedx.deleteAsk'),
                ),
                content: Text(
                  post['repostKind'] == 'quick'
                      ? tr(context, 'feedx.undoRepostBody')
                      : tr(context, 'feedx.deleteBody'),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr(context, 'common.cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(
                      post['repostKind'] == 'quick'
                          ? tr(context, 'feed.shareSheet.undoRepost')
                          : tr(context, 'ui.delete'),
                    ),
                  ),
                ],
              ),
            ) ??
            false;
        if (!yes || !isCurrent()) return;
        try {
          await api.request('DELETE', '/api/posts/$id');
          if (!mounted || !isCurrent()) return;
          _rebuild(() {
            posts.removeWhere((item) => item['id'] == id);
            communityPosts.removeWhere((item) => item['id'] == id);
            savedPosts.removeWhere((item) => item['id'] == id);
          });
          _show(
            post['repostKind'] == 'quick'
                ? tr(context, 'feedx.repostRemoved')
                : tr(context, 'feedx.deleted'),
          );
          if (post['repostKind'] == 'quick' && isCurrent()) await _load();
        } catch (err) {
          if (isCurrent()) _show(err.toString());
        }
        return;
      case 'report':
        await _reportFeedTarget(
          targetType: 'post',
          targetId: id,
          title: tr(context, 'feedx.report'),
        );
        return;
      case 'edit':
        var editCheckIn = namedPostCheckIn(post);
        final extras = PostExtras.parse(post['content']?.toString() ?? '');
        final initialText = extras.caption;
        var editedText = initialText;
        var visibility = post['visibility']?.toString() ?? 'public';
        var background = post['background']?.toString() ?? '';
        var busy = false;
        var locationDenied = false;
        final requiresLocationForPublic =
            post['visibility'] != null && post['visibility'] != 'public';
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheetState) => Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                18,
                18,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(context, 'feedx.edit'),
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      initialValue: initialText,
                      onChanged: (value) => editedText = value,
                      maxLines: 5,
                      minLines: 2,
                      maxLength: 5000,
                      decoration: InputDecoration(
                        labelText: tr(context, 'feedx.editField'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<String>(
                      value: visibility,
                      isExpanded: true,
                      items: [
                        DropdownMenuItem(
                          value: 'public',
                          child: Text(
                            '🌐 ${tr(ctx, 'feed.postCompose.public')}',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'friends',
                          child: Text(
                            '👥 ${tr(ctx, 'feed.postCompose.friends')}',
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'private',
                          child: Text(
                            '🔒 ${tr(ctx, 'feed.postCompose.private')}',
                          ),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setSheetState(() {
                                  visibility = value;
                                  locationDenied = false;
                                });
                              }
                            },
                    ),
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final item in [
                          '',
                          'violet',
                          'blue',
                          'sunset',
                          'mint',
                          'night',
                        ])
                          ChoiceChip(
                            label: Text(
                              tr(ctx, switch (item) {
                                'violet' => 'feedx.bgViolet',
                                'blue' => 'feedx.bgBlue',
                                'sunset' => 'feedx.bgSunset',
                                'mint' => 'feedx.bgMint',
                                'night' => 'feedx.bgNight',
                                _ => 'feedx.bgNone',
                              }),
                            ),
                            selected: background == item,
                            onSelected: busy
                                ? null
                                : (_) => setSheetState(() => background = item),
                          ),
                      ],
                    ),
                    if (visibility != 'public')
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                if (!isCurrent()) return;
                                final result = await choosePostMapLocation(
                                  ctx,
                                  editCheckIn,
                                );
                                if (result != null &&
                                    ctx.mounted &&
                                    isCurrent()) {
                                  setSheetState(() => editCheckIn = result);
                                }
                              },
                        icon: const AppIcon(LucideIcons.mapPin),
                        label: Text(
                          editCheckIn.isEmpty
                              ? tr(context, 'feedx.pickOnMap')
                              : checkInDisplayName(editCheckIn),
                        ),
                      ),
                    if (visibility == 'public' && requiresLocationForPublic)
                      Text(tr(context, 'feed.publicLocationNotice')),
                    if (locationDenied && visibility == 'public')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          key: const ValueKey('feed-edit-location-denied'),
                          liveRegion: true,
                          child: Text(
                            tr(ctx, 'feed.publicEditLocationDenied'),
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              if (!ctx.mounted || !isCurrent()) return;
                              setSheetState(() {
                                busy = true;
                                locationDenied = false;
                              });
                              try {
                                final location =
                                    visibility == 'public' &&
                                        requiresLocationForPublic
                                    ? await capturePublicPostLocation()
                                    : null;
                                if (!ctx.mounted || !isCurrent()) return;
                                final updated = object(
                                  await api.request(
                                    'PATCH',
                                    '/api/posts/$id',
                                    {
                                      'content': [
                                        if (editCheckIn.isNotEmpty)
                                          '📍 $editCheckIn',
                                        ...extras.headerLines,
                                        if (editedText.trim().isNotEmpty)
                                          editedText.trim(),
                                      ].join('\n'),
                                      'visibility': visibility,
                                      'background': background,
                                      'publishLocation': ?location,
                                    },
                                  ),
                                );
                                if (!mounted || !isCurrent()) return;
                                _applyUpdatedPost(updated);
                                if (ctx.mounted) Navigator.pop(ctx);
                                _show(tr(context, 'feedx.updated'));
                              } on PublicPostLocationPermissionDenied {
                                if (ctx.mounted && isCurrent()) {
                                  setSheetState(() {
                                    locationDenied = true;
                                  });
                                }
                              } catch (err) {
                                if (isCurrent()) _show(err.toString());
                              } finally {
                                if (ctx.mounted) {
                                  setSheetState(() => busy = false);
                                }
                              }
                            },
                      child: Text(
                        busy
                            ? tr(context, 'common.saving')
                            : tr(context, 'common.save'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        return;
    }
  }

  Future<void> _reportFeedTarget({
    required String targetType,
    required int targetId,
    required String title,
  }) async {
    if (!mounted) return;
    final api = widget.api;
    final epoch = api.generation;
    final key = (api, epoch, targetType, targetId);
    if (!_reportingTargets.add(key)) return;
    bool sameSession() => identical(widget.api, api) && api.generation == epoch;
    try {
      final reason = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: [
            // The reason is stored for moderators; only its label is translated.
            for (final (reason, label) in [
              ('Nội dung spam', 'feedx.reasonSpam'),
              ('Quấy rối hoặc xúc phạm', 'feedx.reasonAbuse'),
              ('Lừa đảo hoặc giả mạo', 'feedx.reasonFraud'),
              ('Nội dung không phù hợp', 'feedx.reasonOther'),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, reason),
                child: Text(tr(ctx, label)),
              ),
          ],
        ),
      );
      if (!mounted || !sameSession() || reason == null) return;
      await api.request('POST', '/api/feed/reports', {
        'targetType': targetType,
        'targetId': targetId,
        'reason': reason,
      });
      if (mounted && sameSession()) _show(tr(context, 'feed.reportSubmitted'));
    } catch (cause) {
      if (mounted && sameSession()) _showReportError(cause);
    } finally {
      _reportingTargets.remove(key);
    }
  }

  void _showReportError(Object cause) {
    if (!mounted) return;
    final status = cause is ApiError ? cause.status : null;
    final key = switch (status) {
      401 => 'feed.reportAuthRequired',
      404 => 'feed.reportTargetUnavailable',
      429 => 'feed.reportRateLimited',
      int code when code >= 400 && code < 500 => 'feed.reportRejected',
      _ => 'feed.reportSubmitFailed',
    };
    _show(tr(context, key));
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _chooseTags(
    BuildContext composerContext,
    StateSetter refreshSheet,
  ) async {
    if (!mounted || !composerContext.mounted) return;
    final (:api, :isCurrent) = _captureFeedVisit();
    bool canUse() => isCurrent() && composerContext.mounted;
    final failedText = tr(context, 'feedx.friendsFailed');
    try {
      final friends = objects(await api.request('GET', '/api/friends'));
      if (!composerContext.mounted || !isCurrent()) return;
      await showModalBottomSheet<void>(
        context: composerContext,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refreshTags) => SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .58,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      tr(ctx, 'feedx.tagFriends'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: friends.length,
                      itemBuilder: (context, index) {
                        final person = friends[index];
                        final username = person['username']?.toString() ?? '';
                        return CheckboxListTile(
                          title: Text(
                            person['displayName']?.toString() ?? username,
                          ),
                          subtitle: Text('@$username'),
                          value: taggedUsernames.contains(username),
                          onChanged: username.isEmpty || !canUse()
                              ? null
                              : (checked) {
                                  if (!canUse() || !ctx.mounted) return;
                                  _rebuild(() {
                                    if (checked == true) {
                                      if (!taggedUsernames.contains(username)) {
                                        taggedUsernames.add(username);
                                      }
                                    } else {
                                      taggedUsernames.remove(username);
                                    }
                                  });
                                  refreshTags(() {});
                                  refreshSheet(() {});
                                },
                        );
                      },
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Xong'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (_) {
      if (canUse()) _show(failedText);
    }
  }

  Future<void> _chooseFeeling(StateSetter refreshSheet) async {
    // The web client reads this exact Vietnamese line from the post content.
    const feelings = [
      ('😊', 'vui vẻ', 'feedx.feel.happy'),
      ('🥰', 'hạnh phúc', 'feedx.feel.blessed'),
      ('🤩', 'hào hứng', 'feedx.feel.excited'),
      ('😌', 'bình yên', 'feedx.feel.calm'),
      ('🙏', 'biết ơn', 'feedx.feel.grateful'),
      ('😍', 'yêu đời', 'feedx.feel.loving'),
      ('😔', 'buồn', 'feedx.feel.sad'),
      ('😟', 'lo lắng', 'feedx.feel.worried'),
      ('😴', 'mệt mỏi', 'feedx.feel.tired'),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final item in feelings)
              ListTile(
                leading: Text(item.$1, style: const TextStyle(fontSize: 24)),
                title: Text(tr(ctx, item.$3)),
                onTap: () =>
                    Navigator.pop(ctx, '${item.$1} Đang cảm thấy ${item.$2}'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: Text(tr(context, 'feedx.feelClear')),
            ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      _rebuild(() => feelingLine = choice);
      refreshSheet(() {});
    }
  }

  Future<void> _chooseCheckIn(StateSetter refreshSheet) async {
    if (postVisibility != 'public') {
      final result = await choosePostMapLocation(context, checkInLocation);
      if (result != null && mounted) {
        _rebuild(() => checkInLocation = result);
        refreshSheet(() {});
      }
      return;
    }
    var locationName = checkInDisplayName(checkInLocation);
    final location = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(context, 'feed.tagLocation')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: locationName,
              onChanged: (value) => locationName = value,
              autofocus: true,
              maxLength: 120,
              decoration: InputDecoration(
                hintText: tr(context, 'feedx.placeHint'),
              ),
            ),
            Text(
              (postTopic != null || postVisibility == 'public')
                  ? tr(context, 'feedx.placePublic')
                  : tr(context, 'feedx.placePrivate'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(context, 'common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(tr(context, 'ui.delete')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, locationName.trim()),
            child: Text(tr(context, 'places.save')),
          ),
        ],
      ),
    );
    if (location != null && mounted) {
      _rebuild(() => checkInLocation = location);
      refreshSheet(() {});
    }
  }

  /// TH-05: a self-thread is written in its own screen and lands on top of
  /// the feed once every part is saved.
  Future<void> _openThreadComposer() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => FeedThreadComposer(
        api: widget.api,
        onPosted: (post) {
          if (mounted) _rebuild(() => posts = [post, ...posts]);
        },
      ),
    ),
  );
}
