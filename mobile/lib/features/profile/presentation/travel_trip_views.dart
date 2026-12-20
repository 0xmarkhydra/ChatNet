part of 'travel_screen.dart';

enum _TripFilter { all, upcoming, past }

enum _TripStatus { active, upcoming, past }

// Drafts and trips from older APIs may not have a cover at all.
Json? _tripCover(Object? value) => value is Json ? value : null;

String _utcToday() => DateTime.now().toUtc().toIso8601String().substring(0, 10);

DateTime? _tripDate(Object? raw) {
  final text = raw?.toString() ?? '';
  final d = DateTime.tryParse(text);
  if (d == null ||
      text.length != 10 ||
      d.toIso8601String().substring(0, 10) != text)
    return null;
  return d;
}

_TripStatus _tripStatus(Json trip, String today) {
  final start = (trip['startDate'] ?? '').toString();
  final end = (trip['endDate'] ?? '').toString();
  if (end.isNotEmpty && end.compareTo(today) < 0) return _TripStatus.past;
  if (trip['current'] == true &&
      start.isNotEmpty &&
      end.isNotEmpty &&
      start.compareTo(today) <= 0 &&
      end.compareTo(today) >= 0)
    return _TripStatus.active;
  return _TripStatus.upcoming;
}

String _tripDateLabel(BuildContext context, Object? raw) {
  final date = _tripDate(raw);
  return date == null
      ? ''
      : MaterialLocalizations.of(context).formatCompactDate(date);
}

String _tripMeta(BuildContext context, Json trip) {
  final start = _tripDateLabel(context, trip['startDate']);
  final end = _tripDateLabel(context, trip['endDate']);
  final dates = [
    start,
    if (end != start) end,
  ].where((s) => s.isNotEmpty).join(' – ');
  return [
    (trip['destination'] ?? '').toString(),
    dates,
  ].where((s) => s.isNotEmpty).join(' · ');
}

Color _tripQuiet(BuildContext context) =>
    Theme.of(context).brightness == Brightness.light
    ? const Color(0xff526582)
    : Theme.of(context).colorScheme.onSurfaceVariant;

TextStyle? _tripText(
  BuildContext context,
  double size,
  FontWeight weight, {
  Color? color,
}) => Theme.of(context).textTheme.bodyMedium?.copyWith(
  fontSize: size,
  fontWeight: weight,
  letterSpacing: 0,
  height: 1.3,
  color: color,
);

class _TripPill extends StatelessWidget {
  const _TripPill(this.status);
  final _TripStatus status;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final caption = switch (status) {
      _TripStatus.active => 'profile.travelTripActive',
      _TripStatus.upcoming => 'profile.travelTripUpcoming',
      _TripStatus.past => 'profile.travelTripPast',
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          tr(context, caption),
          style: _tripText(
            context,
            11,
            FontWeight.w700,
            color: status == _TripStatus.past
                ? colors.onSurfaceVariant
                : colors.primary,
          ),
        ),
      ),
    );
  }
}

class _TripIcon extends StatelessWidget {
  const _TripIcon(this.icon, {this.dimension = 36});
  final IconData icon;
  final double dimension;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SizedBox.square(
        dimension: dimension,
        child: Center(child: AppIcon(icon, size: 19, color: colors.primary)),
      ),
    );
  }
}

class _TripBanner extends StatelessWidget {
  const _TripBanner(this.trip, this.status, {this.photo, this.onTap});
  final Json trip;
  final _TripStatus status;
  final String? photo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tappable = onTap != null;
    final cover = _tripCover(trip['cover']);
    final hasImage = TripCoverArt.available(cover) || photo != null;
    final content = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 12, 16, tappable ? 18 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TripPill(status),
          SizedBox(height: tappable ? 52 : 32),
          Text(
            (trip['title'] ?? '').toString(),
            style: _tripText(context, 24, FontWeight.w700, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            _tripMeta(context, trip),
            style: _tripText(context, 13, FontWeight.w400, color: Colors.white),
          ),
          if (tappable) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Flexible(
                  child: Text(
                    tr(context, 'profile.travelOpenItinerary'),
                    style: _tripText(
                      context,
                      13,
                      FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const AppIcon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: Colors.white,
                ),
              ],
            ),
          ],
        ],
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xff355e9c), Color(0xff14284c)],
              ),
            ),
            child: hasImage
                ? TripCoverArt(cover: cover, fallbackUrl: photo)
                : null,
          ),
        ),
        if (hasImage)
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x170e1e3f), Color(0xf20e1e3f)],
                ),
              ),
            ),
          ),
        Material(
          type: MaterialType.transparency,
          child: tappable ? InkWell(onTap: onTap, child: content) : content,
        ),
      ],
    );
  }
}

extension _TripListViews on _TravelListState {
  Future<void> _openListedTrip(Json row) async {
    await _openTravelTrip(context, widget.api, row, widget.onOpenPost);
    if (_current) await _load();
  }

  Widget _quietMessage(String key) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(
      tr(context, key),
      style: _tripText(
        context,
        13,
        FontWeight.w400,
        color: _tripQuiet(context),
      ),
    ),
  );

  Widget _buildTrips() {
    final colors = Theme.of(context).colorScheme;
    final today = _utcToday();
    final active = rows
        .where((r) => _tripStatus(r, today) == _TripStatus.active)
        .firstOrNull;
    final visible =
        rows.where((row) {
          final status = _tripStatus(row, today);
          if (status == _TripStatus.active) return false;
          return switch (tripFilter) {
            _TripFilter.all => true,
            _TripFilter.upcoming => status == _TripStatus.upcoming,
            _TripFilter.past => status == _TripStatus.past,
          };
        }).toList()..sort((a, b) {
          final sa = _tripStatus(a, today), sb = _tripStatus(b, today);
          if (sa != sb) return sa.index.compareTo(sb.index);
          final da = (a['startDate'] ?? '').toString(),
              db = (b['startDate'] ?? '').toString();
          return sa == _TripStatus.past ? db.compareTo(da) : da.compareTo(db);
        });
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const PageStorageKey('travel-trips-list'),
        padding: const EdgeInsets.only(bottom: 12),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (failed)
            TextButton(
              onPressed: busy ? null : () => _load(),
              child: Text(tr(context, 'common.retry')),
            ),
          if (active != null)
            _TripBanner(
              active,
              _TripStatus.active,
              photo: active['id'] == widget.coverTripId
                  ? widget.coverUrl
                  : null,
              onTap: () => _openListedTrip(active),
            ),
          Material(
            color: colors.surface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final (filter, label) in const [
                    (_TripFilter.all, 'profile.travelTripAll'),
                    (_TripFilter.upcoming, 'profile.travelTripUpcoming'),
                    (_TripFilter.past, 'profile.travelTripPast'),
                  ])
                    ChoiceChip(
                      label: Text(tr(context, label)),
                      showCheckmark: false,
                      selected: tripFilter == filter,
                      selectedColor: colors.surfaceContainerHighest,
                      labelStyle: _tripText(
                        context,
                        12,
                        FontWeight.w700,
                        color: tripFilter == filter
                            ? colors.primary
                            : _tripQuiet(context),
                      ),
                      onSelected: (_) => filterTrips(filter),
                    ),
                ],
              ),
            ),
          ),
          if (visible.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 7),
              child: Text(
                tr(
                  context,
                  tripFilter == _TripFilter.all
                      ? 'profile.travelTripOthers'
                      : tripFilter == _TripFilter.upcoming
                      ? 'profile.travelTripUpcoming'
                      : 'profile.travelTripPast',
                ),
                style: _tripText(
                  context,
                  12,
                  FontWeight.w700,
                  color: _tripQuiet(context),
                ),
              ),
            ),
          if (visible.isEmpty &&
              !busy &&
              !failed &&
              (active == null || tripFilter != _TripFilter.all))
            _quietMessage('profile.travelNoResults'),
          for (final row in visible)
            Material(
              color: colors.surface,
              child: Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: TripCoverArt.available(_tripCover(row['cover']))
                        ? SizedBox.square(
                            dimension: 52,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: TripCoverArt(cover: _tripCover(row['cover'])),
                            ),
                          )
                        : const _TripIcon(LucideIcons.mapPin, dimension: 52),
                    title: Text(
                      (row['title'] ?? '').toString(),
                      style: _tripText(context, 15, FontWeight.w700),
                    ),
                    subtitle: Text(
                      _tripMeta(context, row),
                      style: _tripText(
                        context,
                        12,
                        FontWeight.w400,
                        color: _tripQuiet(context),
                      ),
                    ),
                    trailing: _TripPill(_tripStatus(row, today)),
                    onTap: () => _openListedTrip(row),
                  ),
                  const Divider(height: 1, indent: 80),
                ],
              ),
            ),
          if (cursor != null && !offline)
            TextButton(
              onPressed: busy ? null : () => _load(more: true),
              child: Text(tr(context, 'profile.travelMore')),
            ),
        ],
      ),
    );
  }

  Widget _buildStages() {
    final today = _utcToday();
    final next = upcomingJourneyStages(rows, today).firstOrNull;
    final active =
        widget.trip != null &&
        _tripStatus(widget.trip!, today) == _TripStatus.active;
    final selected = active && next != null ? next['id'] : null;
    final ordered = [...rows]
      ..sort((a, b) {
        final day = (a['day'] ?? '').toString().compareTo(
          (b['day'] ?? '').toString(),
        );
        if (day != 0) return day;
        final focus = widget.focusStageId;
        if (focus != null && a['id'] != b['id']) {
          if (a['id'] == focus) return -1;
          if (b['id'] == focus) return 1;
        }
        return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
      });
    final groups = <String, List<Json>>{};
    for (final row in ordered) {
      (groups[(row['day'] ?? '').toString()] ??= []).add(row);
    }
    final days = groups.keys.toList();
    if (active)
      days.sort((a, b) {
        final aPast = a.compareTo(today) < 0, bPast = b.compareTo(today) < 0;
        return aPast == bPast
            ? a.compareTo(b)
            : aPast
            ? 1
            : -1;
      });
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (busy) const LinearProgressIndicator(),
        if (failed)
          TextButton(
            onPressed: busy ? null : () => _load(),
            child: Text(tr(context, 'common.retry')),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              children: [
                if (days.isEmpty && !busy && !failed)
                  _quietMessage('profile.travelNoStages'),
                for (final day in days) ...[
                  ColoredBox(
                    color: day == today
                        ? colors.surfaceContainerHighest
                        : colors.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              day == today
                                  ? tr(context, 'profile.travelTripToday')
                                  : _tripDateLabel(context, day),
                              style: _tripText(
                                context,
                                14,
                                FontWeight.w700,
                                color: day == today
                                    ? colors.primary
                                    : _tripQuiet(context),
                              ),
                            ),
                          ),
                          if (day == today)
                            Text(
                              _tripDateLabel(context, day),
                              style: _tripText(
                                context,
                                12,
                                FontWeight.w700,
                                color: colors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  for (final row in groups[day]!)
                    _stageRow(row, selected != null && row['id'] == selected),
                ],
                if (cursor != null)
                  TextButton(
                    onPressed: busy ? null : () => _load(more: true),
                    child: Text(tr(context, 'profile.travelMore')),
                  ),
              ],
            ),
          ),
        ),
        _TripFooter(
          label: tr(context, 'profile.travelAddStop'),
          icon: Icons.add,
          onPressed: writing ? null : () => _edit(),
        ),
      ],
    );
  }

  Widget _stageRow(Json row, bool selected) {
    final colors = Theme.of(context).colorScheme;
    final place = (row['placeName'] ?? '').toString().trim();
    final note = (row['note'] ?? '').toString().trim();
    final title = place.isNotEmpty
        ? place
        : note.isNotEmpty
        ? note
        : tr(context, 'profile.travelStop');
    final photos = objects(row['photos'])
        .where((a) => a['url'] is String && (a['url'] as String).isNotEmpty)
        .toList();
    return Material(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 6),
            leading: const _TripIcon(LucideIcons.mapPin),
            title: Text(title, style: _tripText(context, 15, FontWeight.w700)),
            subtitle: (place.isNotEmpty && note.isNotEmpty) || selected
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (place.isNotEmpty && note.isNotEmpty)
                        Text(
                          note,
                          style: _tripText(
                            context,
                            12,
                            FontWeight.w400,
                            color: _tripQuiet(context),
                          ),
                        ),
                      if (selected)
                        Text(
                          tr(context, 'profile.travelNextStop'),
                          style: _tripText(
                            context,
                            11,
                            FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                    ],
                  )
                : null,
            onTap: row['postId'] is int && widget.onOpenPost != null
                ? () => _open(row)
                : writing
                ? null
                : () => _edit(row),
            trailing: PopupMenuButton<String>(
              enabled: !writing,
              onSelected: (action) {
                if (action == 'edit') {
                  _edit(row);
                } else {
                  _remove('${widget.writePath}/${_enc(row['id'])}');
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(tr(context, 'common.edit')),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(tr(context, 'profile.travelRemove')),
                ),
              ],
            ),
          ),
          if (photos.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(63, 0, 16, 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final a in photos)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        a['url'] as String,
                        width: 64,
                        height: 52,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 1, indent: 63),
        ],
      ),
    );
  }
}

class _TripFooter extends StatelessWidget {
  const _TripFooter({required this.label, required this.onPressed, this.icon});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 9),
          child: SizedBox(
            width: double.infinity,
            child: icon == null
                ? FilledButton(onPressed: onPressed, child: Text(label))
                : FilledButton.icon(
                    onPressed: onPressed,
                    icon: Icon(icon, size: 18),
                    label: Text(label),
                  ),
          ),
        ),
      ),
    );
  }
}

class _TripDetail extends StatefulWidget {
  const _TripDetail({
    required this.api,
    required this.initial,
    this.onOpenPost,
    this.focusStageId,
  });
  final Api api;
  final Json initial;
  final ValueChanged<int>? onOpenPost;
  final Object? focusStageId;
  @override
  State<_TripDetail> createState() => _TripDetailState();
}

class _TripDetailState extends State<_TripDetail> {
  late Json trip = {...widget.initial};
  late final int epoch = widget.api.generation;
  String? cover;
  bool removing = false;
  bool get valid => mounted && epoch == widget.api.generation;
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
    }
  }

  Future<void> _removeTrip() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'profile.travelRemove')),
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

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = _tripText(context, 13, FontWeight.w700);
    final tabs = [
      tr(context, 'profile.previewItinerary'),
      tr(context, 'profile.travelRecap'),
      tr(context, 'profile.travelMembers'),
    ];
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: colors.surface,
          title: Text(
            tr(context, 'profile.travelTripDetails'),
            style: _tripText(context, 21, FontWeight.w700),
          ),
          actions: [
            TextButton(
              onPressed: removing ? null : _editTrip,
              child: Text(tr(context, 'common.edit')),
            ),
            PopupMenuButton<String>(
              enabled: !removing,
              onSelected: (_) => _removeTrip(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'delete',
                  child: Text(tr(context, 'profile.travelRemove')),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, size) {
              final compact =
                  size.maxHeight < 540 ||
                  MediaQuery.textScalerOf(context).scale(16) > 24;
              return Column(
                children: [
                  if (!compact)
                    _TripBanner(
                      trip,
                      _tripStatus(trip, _utcToday()),
                      photo: cover,
                    ),
                  if (compact)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          (trip['title'] ?? '').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _tripText(context, 17, FontWeight.w700),
                        ),
                      ),
                    ),
                  Material(
                    color: colors.surface,
                    child: TabBar(
                      labelColor: colors.primary,
                      unselectedLabelColor: _tripQuiet(context),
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
                                    if (valid && cover != next)
                                      setState(() => cover = next);
                                  },
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

extension _TripEditorView on _TravelEditorState {
  Future<void> _checkTripCover() async {
    tripCoverChecking = true;
    try {
      final catalog = object(await widget.api.request('GET', '$_base/catalog'));
      if (!current) return;
      final raw = catalog['tripCoverPresets'];
      _updateTripState(() {
        tripPresets = raw is List
            ? raw
                  .whereType<String>()
                  .where((id) => TripCoverArt.available({'preset': id}))
                  .toList()
            : const [];
        tripCoverUpload = catalog['tripCoverUpload'] == true;
      });
    } catch (_) {
      // Older deployments keep their original trip form and request payload.
    } finally {
      if (current) _updateTripState(() => tripCoverChecking = false);
    }
  }

  void _replaceTripCover({
    String? preset,
    Json? attachment,
    Uint8List? bytes,
    bool clear = false,
  }) {
    _updateTripState(() {
      draft.remove('coverPreset');
      draft.remove('coverImage');
      draft.remove('clearCover');
      if (preset != null) draft['coverPreset'] = preset;
      if (attachment != null) draft['coverImage'] = attachment;
      if (clear) draft['clearCover'] = true;
      tripCoverBytes = bytes;
    });
    _persist();
  }

  String _presetLabel(String id) => tr(context, switch (id) {
    'coast' => 'profile.travelTripPresetCoast',
    'heritage' => 'profile.travelTripPresetHeritage',
    _ => 'profile.travelTripPresetHighlands',
  });

  Future<void> _pickTripCover() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(sheet, 'profile.travelTripCover'),
                style: _tripText(sheet, 19, FontWeight.w700),
              ),
              const SizedBox(height: 12),
              for (final id in tripPresets)
                ListTile(
                  leading: SizedBox(
                    width: 66,
                    height: 44,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: TripCoverArt(cover: {'preset': id}),
                    ),
                  ),
                  contentPadding: EdgeInsets.zero,
                  title: Text(_presetLabel(id)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(sheet).pop(id),
                ),
              if (tripCoverUpload)
                OutlinedButton.icon(
                  icon: const AppIcon(LucideIcons.images),
                  label: Text(tr(sheet, 'profile.travelTripUploadCover')),
                  onPressed: () => Navigator.of(sheet).pop('upload'),
                ),
              if (!widget.creatingTrip &&
                  (draft['cover'] != null ||
                      draft['coverPreset'] != null ||
                      draft['coverImage'] != null) &&
                  draft['clearCover'] != true)
                TextButton(
                  onPressed: () => Navigator.of(sheet).pop('remove'),
                  child: Text(tr(sheet, 'profile.travelTripRemoveCover')),
                ),
            ],
          ),
        ),
      ),
    );
    if (!current || choice == null) return;
    if (choice == 'remove') {
      _replaceTripCover(clear: true);
    } else if (choice == 'upload') {
      await _uploadTripCover();
    } else if (tripPresets.contains(choice)) {
      _replaceTripCover(preset: choice);
    }
  }

  Future<void> _uploadTripCover() async {
    _updateTripState(() => busy = true);
    try {
      final picked = await FilePicker.pickFiles(type: FileType.image);
      if (!current || picked.isEmpty) return;
      final file = picked.single;
      final bytes = await file.readAsBytes();
      if (!current) return;
      final mime = lookupMimeType(file.name, headerBytes: bytes);
      if (bytes.isEmpty ||
          bytes.length > 20 * 1024 * 1024 ||
          mime == null ||
          !mime.startsWith('image/'))
        throw const FormatException();
      final uploaded = await widget.api.upload('feed', file.name, mime, bytes);
      if (!current) return;
      if (uploaded['storageRef'] is! String) throw const FormatException();
      _replaceTripCover(
        bytes: bytes,
        attachment: {
          'storageRef': uploaded['storageRef'],
          'name': uploaded['name'] ?? file.name,
          'sizeBytes': uploaded['sizeBytes'] ?? bytes.length,
          'contentType': uploaded['contentType'] ?? mime,
          'kind': 'image',
        },
      );
    } catch (_) {
      if (mounted && current)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(context, 'profile.travelTripCoverUploadFailed')),
          ),
        );
    } finally {
      if (current) _updateTripState(() => busy = false);
    }
  }

  Widget _tripCoverField() {
    final colors = Theme.of(context).colorScheme;
    final supported = tripPresets.isNotEmpty;
    final cleared = draft['clearCover'] == true;
    final cover = cleared
        ? null
        : draft['coverPreset'] != null
        ? <String, dynamic>{'preset': draft['coverPreset']}
        : draft['coverImage'] == null
        ? _tripCover(draft['cover'])
        : null;
    final picked =
        (cover?.isNotEmpty ?? false) ||
        (!cleared && draft['coverImage'] != null);
    final bytes = tripCoverBytes;
    final thumbnail = bytes != null || TripCoverArt.available(cover)
        ? SizedBox(
            width: 60,
            height: 42,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: bytes != null
                  ? Image.memory(
                      bytes,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                    )
                  : TripCoverArt(cover: cover),
            ),
          )
        : const _TripIcon(LucideIcons.images);
    if (tripCoverChecking) return const LinearProgressIndicator();
    return Material(
      color: colors.surfaceContainerHighest,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: thumbnail,
        title: supported
            ? Text(
                tr(
                  context,
                  picked
                      ? 'profile.travelTripChangeCover'
                      : 'profile.travelTripCover',
                ),
                style: _tripText(context, 15, FontWeight.w700),
              )
            : null,
        subtitle: Text(
          tr(
            context,
            supported
                ? tripCoverUpload
                      ? 'profile.travelTripCoverHint'
                      : 'profile.travelTripPresetHint'
                : 'profile.travelTripStageCover',
          ),
          style: _tripText(
            context,
            12,
            FontWeight.w400,
            color: _tripQuiet(context),
          ),
        ),
        trailing: supported
            ? const AppIcon(LucideIcons.chevronRight, size: 18)
            : null,
        onTap: supported && !busy ? _pickTripCover : null,
      ),
    );
  }

  InputDecoration _tripInput(String label) => InputDecoration(
    labelText: tr(context, label),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
    isDense: true,
    counterText: '',
  );

  Widget _tripField(String key, String label, int limit) => TextFormField(
    initialValue: (draft[key] ?? '').toString(),
    maxLength: limit,
    enabled: !busy,
    decoration: _tripInput(label),
    textInputAction: TextInputAction.next,
    textCapitalization: TextCapitalization.sentences,
    validator: (value) => (value ?? '').trim().isEmpty
        ? tr(context, 'profile.travelTripRequired')
        : null,
    onChanged: (value) => change(key, value),
  );

  Widget _tripDateField(String key, String label) => FormField<String>(
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: (_) {
      final start = _tripDate(draft['startDate']);
      final end = _tripDate(draft['endDate']);
      if (_tripDate(draft[key]) == null)
        return tr(context, 'profile.travelTripRequired');
      if (key == 'endDate' &&
          start != null &&
          end != null &&
          end.isBefore(start)) {
        return tr(context, 'profile.travelTripDateOrder');
      }
      return null;
    },
    builder: (field) {
      final shown = _tripDateLabel(context, draft[key]);
      final error = field.errorText;
      return InkWell(
        onTap: busy
            ? null
            : () async {
                final today = DateTime.now();
                final first = DateTime(1900);
                final last = DateTime(2100, 12, 31);
                final currentDate = _tripDate(draft[key]) ?? today;
                final next = await showDatePicker(
                  context: context,
                  initialDate:
                      currentDate.isBefore(first) || currentDate.isAfter(last)
                      ? today
                      : currentDate,
                  firstDate: first,
                  lastDate: last,
                );
                if (!current || next == null) return;
                final value = next.toIso8601String().substring(0, 10);
                change(key, value);
                if (field.mounted) field.didChange(value);
              },
        child: InputDecorator(
          isEmpty: shown.isEmpty,
          decoration: _tripInput(
            label,
          ).copyWith(errorText: error, errorMaxLines: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  shown,
                  style: _tripText(context, 13, FontWeight.w400),
                ),
              ),
              const SizedBox(width: 4),
              const AppIcon(LucideIcons.calendarDays, size: 16),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildTripEditor() {
    final colors = Theme.of(context).colorScheme;
    final title = tr(
      context,
      widget.creatingTrip
          ? 'profile.travelCreateTrip'
          : 'profile.travelTripEdit',
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: colors.surface,
        title: Text(title, style: _tripText(context, 21, FontWeight.w700)),
      ),
      body: Form(
        key: _tripFormKey,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _tripCoverField(),
            ColoredBox(
              color: colors.surface,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(context, 'profile.travelTripInfo'),
                      style: _tripText(context, 18, FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    _tripField('title', 'profile.travelTripName', 120),
                    const SizedBox(height: 12),
                    _tripField('destination', 'profile.tripDestination', 160),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (_, constraints) {
                        final start = _tripDateField(
                          'startDate',
                          'profile.tripStart',
                        );
                        final end = _tripDateField(
                          'endDate',
                          'profile.tripEnd',
                        );
                        if (constraints.maxWidth < 312 ||
                            MediaQuery.textScalerOf(context).scale(13) > 18) {
                          return Column(
                            children: [start, const SizedBox(height: 12), end],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: start),
                            const SizedBox(width: 10),
                            Expanded(child: end),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Material(
              color: colors.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Text(
                      tr(context, 'profile.travelTripPrivacy'),
                      style: _tripText(context, 18, FontWeight.w700),
                    ),
                  ),
                  SwitchListTile(
                    title: Text(
                      tr(context, 'profile.tripShared'),
                      style: _tripText(context, 14, FontWeight.w700),
                    ),
                    subtitle: Text(
                      tr(context, 'profile.travelTripPrivacyHint'),
                      style: _tripText(
                        context,
                        12,
                        FontWeight.w400,
                        color: _tripQuiet(context),
                      ),
                    ),
                    value: draft['shared'] == true,
                    onChanged: busy ? null : (v) => change('shared', v),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  SwitchListTile(
                    title: Text(
                      tr(context, 'profile.travelCurrentTrip'),
                      style: _tripText(context, 14, FontWeight.w700),
                    ),
                    value: draft['current'] == true,
                    onChanged: busy ? null : (v) => change('current', v),
                  ),
                ],
              ),
            ),
            if (failed)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr(context, 'profile.tripWriteFailed'),
                  style: TextStyle(color: colors.error),
                ),
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
      bottomNavigationBar: _TripFooter(
        label: widget.creatingTrip ? title : tr(context, 'common.save'),
        onPressed: busy || tripCoverChecking ? null : _save,
      ),
    );
  }
}