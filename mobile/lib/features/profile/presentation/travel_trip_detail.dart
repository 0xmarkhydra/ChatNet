part of 'travel_screen.dart';

class _TripDetail extends StatefulWidget {
  const _TripDetail({
    required this.api,
    required this.initial,
    this.onOpenPost,
    this.focusStageId,
    this.heroTag,
  });
  final Api api;
  final Json initial;
  final ValueChanged<int>? onOpenPost;
  final Object? focusStageId;

  /// The tapped card's cover tag; the header cover takes it over.
  final Object? heroTag;
  @override
  State<_TripDetail> createState() => _TripDetailState();
}

class _TripDetailState extends State<_TripDetail> {
  late Json trip = {...widget.initial};
  late final int epoch = widget.api.generation;
  String? cover;

  /// The trip's stops once loaded, for its story recap.
  List<Json> _stages = const [];
  bool removing = false;

  void _openStory() {
    final story = TripStory.from(
      trip,
      _stages,
      range: journeyDateRange(context, trip['startDate'], trip['endDate']),
      dayLabel: (day) => _tripDateLabel(context, day),
    );
    unawaited(TripStoryRecap.open(context, story));
  }

  bool get valid => mounted && epoch == widget.api.generation;

  /// The cover picture's colour, which the page's primary roles take on.
  Color? _tint;
  String? _tintKey;

  void _syncTint() {
    final image = TripCoverArt.image(
      _tripCover(trip['cover']),
      fallbackUrl: cover,
    );
    final key = image?.$1;
    if (key == _tintKey) return;
    _tintKey = key;
    if (image == null) {
      if (_tint != null) setState(() => _tint = null);
      return;
    }
    unawaited(
      coverTint(image.$1, image.$2).then((tint) {
        if (mounted && _tintKey == key && tint != _tint) {
          setState(() => _tint = tint);
        }
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    _syncTint();
  }

  String get path => '$_base/me/trips/${_enc(trip['id'])}';

  Future<void> _editTrip() async {
    Json? saved;
    final theme = Theme.of(context);
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: theme,
          child: _TravelEditor(
            api: widget.api,
            kind: 'trips',
            initial: trip,
            save: (body) async {
              if (!valid) return false;
              saved = object(await widget.api.request('PUT', path, body));
              return valid;
            },
          ),
        ),
      ),
    );
    if (ok == true && valid && saved?.isNotEmpty == true) {
      setState(() => trip = {...trip, ...saved!, 'cover': saved!['cover']});
      _syncTint();
    }
  }

  Future<void> _removeTrip() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'profile.travelTripDelete')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, 'common.confirm')),
          ),
        ],
      ),
    );
    if (!mounted || yes != true || !valid) return;
    setState(() => removing = true);
    try {
      await widget.api.request('DELETE', path);
      if (mounted && valid) Navigator.of(context).pop();
    } catch (_) {
      if (mounted && valid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'profile.tripWriteFailed'))),
        );
      }
    } finally {
      if (valid) setState(() => removing = false);
    }
  }

  Widget _hero(BuildContext context, {required bool compact}) {
    final s = context.sovo;
    final status = _tripStatus(trip, _utcToday());
    final meta = _tripMeta(context, trip);
    final back = _CoverButton(
      icon: LucideIcons.arrowLeft,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onTap: () => Navigator.of(context).maybePop(),
    );
    final edit = _CoverButton(
      icon: LucideIcons.pencil,
      tooltip: tr(context, 'profile.travelTripEdit'),
      onTap: removing ? null : _editTrip,
    );
    final more = PopupMenuButton<String>(
      enabled: !removing,
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onSelected: (_) => _removeTrip(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'delete',
          child: Text(tr(context, 'profile.travelTripDelete')),
        ),
      ],
      child: compact
          ? SizedBox.square(
              dimension: 44,
              child: Center(
                child: AppIcon(LucideIcons.ellipsis, color: s.text2),
              ),
            )
          : const IgnorePointer(
              child: _CoverButton(icon: LucideIcons.ellipsis, tooltip: ''),
            ),
    );
    if (compact) {
      return Material(
        color: s.surface,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
            child: Row(
              children: [
                const BackButton(),
                Expanded(
                  child: Text(
                    (trip['title'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _tripText(context, 17, FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'profile.travelTripEdit'),
                  onPressed: removing ? null : _editTrip,
                  icon: const AppIcon(LucideIcons.pencil),
                ),
                more,
              ],
            ),
          ),
        ),
      );
    }
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: 236 + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _TripCoverBackground(
            trip,
            photo: cover,
            heroTag: widget.heroTag,
            tint: _tint,
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(12, top + 8, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    back,
                    const Spacer(),
                    edit,
                    const SizedBox(width: 8),
                    more,
                  ],
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          JourneyCoverChip(_statusCaption(context, status)),
                          // A finished trip can be replayed as a story.
                          if (status == _TripStatus.past &&
                              _stages.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              child: Material(
                                color: s.onPrimary.withValues(alpha: .18),
                                shape: const StadiumBorder(),
                                child: InkWell(
                                  key: const ValueKey('trip-story-open'),
                                  customBorder: const StadiumBorder(),
                                  onTap: _openStory,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: SocoTokens.touch,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AppIcon(
                                            LucideIcons.circlePlay,
                                            size: 16,
                                            color: s.onPrimary,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              tr(context, 'profile.storyOpen'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: _tripText(
                                                context,
                                                13,
                                                FontWeight.w700,
                                                color: s.onPrimary,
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
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        (trip['title'] ?? '').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _tripText(
                          context,
                          24,
                          FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _tripText(
                            context,
                            13,
                            FontWeight.w400,
                            color: const Color(0xe6ffffff),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = _tint;
    final tinted = tint == null ? null : tintedSovo(context.sovo, tint);
    return AnimatedTheme(
      key: const ValueKey('trip-theme'),
      // The page eases into the cover's colour once it is read.
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : SocoTokens.motionSlow,
      data: tinted == null
          ? theme
          : theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(primary: tinted.primary),
              extensions: [
                for (final extension in theme.extensions.values)
                  if (extension is! SovoColors) extension,
                tinted,
              ],
            ),
      child: Builder(builder: _page),
    );
  }

  Widget _page(BuildContext context) {
    final s = context.sovo;
    final label = _tripText(context, 14, FontWeight.w700);
    final tabs = [
      tr(context, 'profile.previewItinerary'),
      tr(context, 'profile.travelRecapShort'),
      tr(context, 'profile.travelMembersShort'),
    ];
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: s.bg,
        body: LayoutBuilder(
          builder: (context, size) {
            final compact =
                size.maxHeight < 540 ||
                MediaQuery.textScalerOf(context).scale(16) > 24;
            return Column(
              children: [
                _hero(context, compact: compact),
                Material(
                  color: s.surface,
                  child: TabBar(
                    labelColor: s.accent,
                    unselectedLabelColor: s.text2,
                    indicatorColor: s.primary,
                    indicatorSize: TabBarIndicatorSize.label,
                    dividerColor: s.line,
                    labelStyle: label,
                    unselectedLabelStyle: label,
                    isScrollable: compact,
                    tabAlignment: compact
                        ? TabAlignment.start
                        : TabAlignment.fill,
                    tabs: [for (final name in tabs) Tab(text: name)],
                  ),
                ),
                Expanded(
                  child: SafeArea(
                    top: false,
                    child: TabBarView(
                      children: [
                        for (final kind in ['stages', 'recaps', 'members'])
                          _TravelList(
                            api: widget.api,
                            kind: kind,
                            path: '$path/$kind',
                            writePath: '$path/$kind',
                            trip: trip,
                            onOpenPost: widget.onOpenPost,
                            focusStageId: kind == 'stages'
                                ? widget.focusStageId
                                : null,
                            onStagesLoaded: kind != 'stages'
                                ? null
                                : (rows) {
                                    if (valid && !identical(_stages, rows)) {
                                      setState(() => _stages = rows);
                                    }
                                    final next = rows
                                        .expand(
                                          (stage) => objects(stage['photos']),
                                        )
                                        .where(
                                          (a) =>
                                              a['kind'] == 'image' &&
                                              a['url'] is String,
                                        )
                                        .map((a) => (a['url'] as String).trim())
                                        .where((s) => s.isNotEmpty)
                                        .firstOrNull;
                                    if (valid && cover != next) {
                                      setState(() => cover = next);
                                      _syncTint();
                                    }
                                  },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
