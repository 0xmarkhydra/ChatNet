part of '../../../../feed_screen.dart';

/// The post composer sheet.
extension _FeedComposer on _FeedScreenState {
  Future<void> _openComposer() async {
    if (!mounted) return;
    final visit = _captureFeedVisit();
    var confirming = false;
    var locationDenied = false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (routeContext) => StatefulBuilder(
          builder: (sheetContext, setComposerState) {
            void refreshSheet(VoidCallback update) {
              if (sheetContext.mounted) setComposerState(update);
            }

            final theme = Theme.of(sheetContext);
            final colors = theme.colorScheme;
            final dark = theme.brightness == Brightness.dark;
            final optionSurface = dark ? colors.surface : Colors.white;
            final activeSurface = dark
                ? colors.surfaceContainer
                : colors.primaryContainer;
            final optionAccent = dark ? colors.secondary : colors.primary;
            final enabled = !posting && !uploading;
            final hasContent =
                postController.text.trim().isNotEmpty ||
                attachments.isNotEmpty ||
                taggedUsernames.isNotEmpty ||
                checkInLocation.isNotEmpty ||
                feelingLine.isNotEmpty;
            final name =
                widget.api.user['displayName']?.toString() ??
                widget.api.user['username']?.toString() ??
                '';
            final effectiveVisibility = postTopic == null
                ? postVisibility
                : 'public';
            final topicsValid =
                postTopic == null ||
                (postTopic!.isNotEmpty &&
                    postTopic!.length <= 5 &&
                    postTopic!.every(
                      (name) =>
                          name.trim().isNotEmpty && name.runes.length <= 80,
                    ));
            String audienceLabel(BuildContext ctx, String visibility) =>
                tr(ctx, switch (visibility) {
                  'friends' => 'feed.postCompose.friends',
                  'private' => 'feed.postCompose.private',
                  _ => 'feed.postCompose.public',
                });
            final audience = audienceLabel(sheetContext, effectiveVisibility);
            final audienceIcon = switch (effectiveVisibility) {
              'friends' => LucideIcons.users,
              'private' => LucideIcons.lock,
              _ => LucideIcons.globe,
            };
            Future<void> publish() async {
              if (!visit.isCurrent() ||
                  !enabled ||
                  !hasContent ||
                  !topicsValid ||
                  confirming ||
                  posting ||
                  uploading) {
                return;
              }
              confirming = true;
              try {
                FocusScope.of(sheetContext).unfocus();
                final confirmed = await showDialog<bool>(
                  context: sheetContext,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr(ctx, 'feed.postCompose.confirm')),
                    scrollable: effectiveVisibility == 'public',
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AppIcon(audienceIcon),
                            const SizedBox(width: 8),
                            Expanded(child: Text(audience)),
                          ],
                        ),
                        if (effectiveVisibility == 'public') ...[
                          const SizedBox(height: 12),
                          Text(tr(ctx, 'feed.publicLocationNotice')),
                        ],
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr(ctx, 'feed.postCompose.back')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(tr(ctx, 'feed.postCompose.publish')),
                      ),
                    ],
                  ),
                );
                if (confirmed != true ||
                    !sheetContext.mounted ||
                    !visit.isCurrent()) {
                  return;
                }
                final future = _createPost();
                refreshSheet(() => locationDenied = false);
                final published = await future;
                if (!sheetContext.mounted || !visit.isCurrent()) return;
                if (published) {
                  Navigator.pop(sheetContext);
                } else {
                  refreshSheet(() {});
                }
              } on PublicPostLocationPermissionDenied {
                if (visit.isCurrent()) refreshSheet(() => locationDenied = true);
              } finally {
                confirming = false;
              }
            }

            Future<void> pickMedia() async {
              if (!enabled || !visit.isCurrent()) return;
              final future = _pickAndUpload('feed', multiple: true);
              refreshSheet(() {});
              await future;
              if (visit.isCurrent()) refreshSheet(() {});
            }

            Widget option(
              IconData icon,
              String label,
              VoidCallback callback, {
              bool active = false,
            }) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: active ? activeSurface : optionSurface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: active ? optionAccent : colors.outlineVariant,
                  ),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: enabled
                      ? () {
                          if (visit.isCurrent()) callback();
                        }
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          icon,
                          size: 18,
                          color: active ? optionAccent : colors.onSurface,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: active ? optionAccent : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            Widget advanceButton() => ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 138),
              child: FilledButton(
                key: const ValueKey('feed-post-compose-next'),
                onPressed: enabled && hasContent && topicsValid
                    ? publish
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(76, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  tr(
                    sheetContext,
                    posting
                        ? 'feed.postCompose.posting'
                        : 'feed.postCompose.next',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            );

            return PopScope(
              canPop: enabled,
              child: Scaffold(
                key: const ValueKey('feed-compose-canvas'),
                backgroundColor: context.sovo.bg,
                appBar: SkyAppBar(
                  title: tr(context, 'feedx.newPost'),
                  scene: SkyScene.feed,
                  onBack: enabled ? () => Navigator.pop(sheetContext) : null,
                  actions: [
                    IconButton(
                      tooltip: tr(context, 'common.close'),
                      onPressed: enabled
                          ? () => Navigator.pop(sheetContext)
                          : null,
                      icon: const AppIcon(LucideIcons.x),
                    ),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            UserAvatar(
                              name: name,
                              username: widget.api.user['username']?.toString(),
                              size: 42,
                              circular: true,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  PopupMenuButton<String>(
                                    key: const ValueKey(
                                      'feed-post-compose-audience',
                                    ),
                                    enabled: enabled && postTopic == null,
                                    initialValue: effectiveVisibility,
                                    offset: const Offset(0, 6),
                                    position: PopupMenuPosition.under,
                                    color: colors.surface,
                                    surfaceTintColor: Colors.transparent,
                                    elevation: 8,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                        SocoTokens.radiusLg,
                                      ),
                                      side: BorderSide(
                                        color: colors.outlineVariant,
                                      ),
                                    ),
                                    menuPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    onSelected: (value) {
                                      _rebuild(() => postVisibility = value);
                                      refreshSheet(
                                        () => locationDenied = false,
                                      );
                                    },
                                    itemBuilder: (menuContext) => [
                                      for (final value in [
                                        'public',
                                        'friends',
                                        'private',
                                      ])
                                        PopupMenuItem(
                                          value: value,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              AppIcon(
                                                switch (value) {
                                                  'public' => LucideIcons.globe,
                                                  'friends' =>
                                                    LucideIcons.users,
                                                  _ => LucideIcons.lock,
                                                },
                                                size: 16,
                                                color:
                                                    value == effectiveVisibility
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                              ),
                                              const SizedBox(width: 10),
                                              Flexible(
                                                child: Text(
                                                  audienceLabel(
                                                    menuContext,
                                                    value,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minHeight: 44,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.sovo.primarySoft,
                                        borderRadius: BorderRadius.circular(
                                          SocoTokens.radiusFull,
                                        ),
                                        border: Border.all(
                                          color: colors.outlineVariant,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AppIcon(audienceIcon, size: 14),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              audience,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const AppIcon(
                                            LucideIcons.chevronDown,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (effectiveVisibility == 'public')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: InkWell(
                                        onTap: () => showDialog<void>(
                                          context: sheetContext,
                                          builder: (ctx) => AlertDialog(
                                            title: Text(
                                              tr(
                                                ctx,
                                                'feed.postCompose.locationDetails',
                                              ),
                                            ),
                                            content: Text(
                                              tr(
                                                ctx,
                                                'feed.publicLocationNotice',
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: Text(
                                                  tr(
                                                    ctx,
                                                    'feed.postCompose.locationAcknowledged',
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            AppIcon(
                                              LucideIcons.mapPin,
                                              size: 14,
                                              color: colors.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                tr(
                                                  context,
                                                  'feedx.locationShared',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            AppIcon(
                                              LucideIcons.info,
                                              size: 14,
                                              color: colors.onSurfaceVariant,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            option(
                              LucideIcons.userRoundPlus,
                              tr(context, 'feedx.tag'),
                              () => _chooseTags(sheetContext, refreshSheet),
                              active: taggedUsernames.isNotEmpty,
                            ),
                            option(
                              LucideIcons.mapPin,
                              tr(context, 'feedx.place'),
                              () => _chooseCheckIn(refreshSheet),
                              active: checkInLocation.isNotEmpty,
                            ),
                            option(
                              LucideIcons.smile,
                              tr(context, 'feedx.feeling'),
                              () => _chooseFeeling(refreshSheet),
                              active: feelingLine.isNotEmpty,
                            ),
                            option(
                              LucideIcons.palette,
                              tr(context, 'feedx.textBackground'),
                              () {
                                _rebuild(
                                  () => postBackground = postBackground.isEmpty
                                      ? 'violet'
                                      : '',
                                );
                                refreshSheet(() {});
                              },
                              active: postBackground.isNotEmpty,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (locationDenied &&
                                  effectiveVisibility == 'public')
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Semantics(
                                    key: const ValueKey(
                                      'feed-compose-location-denied',
                                    ),
                                    liveRegion: true,
                                    child: Text(
                                      tr(
                                        sheetContext,
                                        postTopic == null
                                            ? 'feed.publicLocationDenied'
                                            : 'feed.publicLocationDeniedTopic',
                                      ),
                                      style: TextStyle(color: colors.error),
                                    ),
                                  ),
                                ),
                              Text(
                                tr(context, 'feedx.destination'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  ChoiceChip(
                                    label: Text(tr(context, 'feedx.profile')),
                                    selected: postTopic == null,
                                    onSelected: enabled
                                        ? (_) {
                                            _rebuild(() => postTopic = null);
                                            refreshSheet(() {});
                                          }
                                        : null,
                                  ),
                                  ChoiceChip(
                                    label: Text(
                                      tr(context, 'feed.topicDestination'),
                                    ),
                                    selected: postTopic != null,
                                    onSelected: enabled
                                        ? (_) {
                                            _rebuild(
                                              () => postTopic =
                                                  postTopic ?? <String>[],
                                            );
                                            refreshSheet(() {});
                                          }
                                        : null,
                                  ),
                                ],
                              ),
                              if (postTopic != null)
                                PostTopicPicker(
                                  api: widget.api,
                                  selected: postTopic!,
                                  disabled: !enabled,
                                  onChanged: (topics) {
                                    _rebuild(() => postTopic = topics);
                                    refreshSheet(() {});
                                  },
                                ),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('feed-post-compose-input'),
                                controller: postController,
                                focusNode: postFocusNode,
                                enabled: enabled,
                                maxLines: null,
                                minLines: 5,
                                maxLength: 5000,
                                onChanged: (_) => refreshSheet(() {}),
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.2,
                                  color: colors.onSurface,
                                ),
                                decoration: InputDecoration(
                                  hintText: tr(context, 'feedx.prompt'),
                                  filled: true,
                                  fillColor: colors.surface,
                                  contentPadding: const EdgeInsets.all(14),
                                  counterText: '',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                              ),
                              if (attachments.isNotEmpty)
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (var i = 0; i < attachments.length; i++)
                                      InputChip(
                                        label: Text(
                                          attachments[i]['name']?.toString() ??
                                              'Media',
                                        ),
                                        avatar: const AppIcon(
                                          LucideIcons.image,
                                          size: 16,
                                        ),
                                        onDeleted: !enabled
                                            ? null
                                            : () {
                                                _rebuild(
                                                  () => attachments.removeAt(i),
                                                );
                                                refreshSheet(() {});
                                              },
                                      ),
                                  ],
                                ),
                              if (checkInLocation.isNotEmpty)
                                Chip(
                                  avatar: const AppIcon(
                                    LucideIcons.mapPin,
                                    size: 16,
                                  ),
                                  label: Text(
                                    checkInDisplayName(checkInLocation),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onDeleted: !enabled
                                      ? null
                                      : () {
                                          _rebuild(() => checkInLocation = '');
                                          refreshSheet(() {});
                                        },
                                ),
                              if (taggedUsernames.isNotEmpty)
                                Text(
                                  tr(context, 'feedx.with').replaceFirst(
                                    '{names}',
                                    taggedUsernames
                                        .map((name) => '@$name')
                                        .join(', '),
                                  ),
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              if (feelingLine.isNotEmpty)
                                Text(
                                  feelingLine,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      ColoredBox(
                        key: const ValueKey('feed-compose-media-tools'),
                        color: optionSurface,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: tr(
                                  context,
                                  'story.create.mediaChoice',
                                ),
                                onPressed: enabled ? pickMedia : null,
                                icon: const AppIcon(
                                  LucideIcons.images,
                                  size: 24,
                                ),
                              ),
                              if (uploading)
                                const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              const Spacer(),
                              advanceButton(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
