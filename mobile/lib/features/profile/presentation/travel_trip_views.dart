part of 'travel_screen.dart';

enum _TripFilter { upcoming, past }

enum _TripStatus { active, upcoming, past }

// Drafts and trips from older APIs may not have a cover at all.
Json? _tripCover(Object? value) => value is Json ? value : null;

String _utcToday() => DateTime.now().toUtc().toIso8601String().substring(0, 10);

DateTime? _tripDate(Object? raw) => journeyDate(raw);

String _isoDay(DateTime d) => d.toIso8601String().substring(0, 10);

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

String _tripDateLabel(BuildContext context, Object? raw) =>
    journeyShortDate(context, raw);

String _tripMeta(BuildContext context, Json trip) => [
  (trip['destination'] ?? '').toString().trim(),
  journeyDateRange(context, trip['startDate'], trip['endDate']),
].where((s) => s.isNotEmpty).join(' · ');

/// Every day of a trip, when it has a sensible date range.
List<String> _tripDays(Json? trip) {
  final start = journeyDate(trip?['startDate']);
  final end = journeyDate(trip?['endDate']);
  if (start == null || end == null || end.isBefore(start)) return const [];
  final length = end.difference(start).inDays;
  if (length > 60) return const [];
  return [
    for (var i = 0; i <= length; i++)
      _isoDay(DateTime.utc(start.year, start.month, start.day + i)),
  ];
}

Color _tripQuiet(BuildContext context) => context.sovo.text2;

TextStyle? _tripText(
  BuildContext context,
  double size,
  FontWeight weight, {
  Color? color,
}) => TextStyle(
  fontSize: size,
  fontWeight: weight,
  letterSpacing: 0,
  height: 1.3,
  color: color ?? context.sovo.text,
);

String _statusCaption(BuildContext context, _TripStatus status) =>
    tr(context, switch (status) {
      _TripStatus.active => 'profile.travelTripActive',
      _TripStatus.upcoming => 'profile.travelTripUpcoming',
      _TripStatus.past => 'profile.travelTripPast',
    });

/// Dark translucent round button laid over a trip cover.
class _CoverButton extends StatelessWidget {
  const _CoverButton({required this.icon, required this.tooltip, this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: const Color(0x730b1020),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: Center(child: AppIcon(icon, size: 20, color: Colors.white)),
        ),
      ),
    ),
  );
}

class _TripCoverBackground extends StatelessWidget {
  const _TripCoverBackground(this.trip, {this.photo, this.heroTag, this.tint});
  final Json trip;
  final String? photo;

  /// The cover's own colour, for the shade the title sits on.
  final Color? tint;

  /// Shared with the trip page header, so the cover grows into it.
  final Object? heroTag;
  @override
  Widget build(BuildContext context) {
    final tag = heroTag;
    final art = _art();
    if (tag == null || MediaQuery.disableAnimationsOf(context)) return art;
    return Hero(tag: tag, child: art);
  }

  Widget _art() {
    final cover = _tripCover(trip['cover']);
    final hasImage = TripCoverArt.available(cover) || photo != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xff3b6fe0), Color(0xff14284c)],
            ),
          ),
          child: hasImage
              ? TripCoverArt(cover: cover, fallbackUrl: photo)
              : null,
        ),
        if (tint case final tint?)
          // A deep shade of the cover's colour, so the title stays white
          // on a dark ground.
          DecoratedBox(
            key: const ValueKey('trip-cover-tint'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  for (final alpha in [.2, 0.0, .88])
                    HSLColor.fromColor(
                      tint,
                    ).withLightness(.1).toColor().withValues(alpha: alpha),
                ],
                stops: const [0, .35, 1],
              ),
            ),
          )
        else
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x330b1020),
                  Color(0x000b1020),
                  Color(0xd90b1020),
                ],
                stops: [0, .35, 1],
              ),
            ),
          ),
      ],
    );
  }
}

class _TripBanner extends StatelessWidget {
  const _TripBanner(
    this.trip,
    this.status, {
    this.photo,
    this.onTap,
    this.heroTag,
  });
  final Json trip;
  final _TripStatus status;
  final String? photo;
  final VoidCallback? onTap;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final meta = _tripMeta(context, trip);
    return SizedBox(
      height: 172,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _TripCoverBackground(trip, photo: photo, heroTag: heroTag),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    JourneyCoverChip(_statusCaption(context, status)),
                    const Spacer(),
                    Text(
                      (trip['title'] ?? '').toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _tripText(
                        context,
                        22,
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
                    if (onTap != null) ...[
                      const SizedBox(height: 6),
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
                          const SizedBox(width: 4),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Upcoming trip card: cover with countdown, then title and dates.
class _UpcomingTripCard extends StatelessWidget {
  const _UpcomingTripCard(this.trip, this.today, {this.onTap, this.heroTag});
  final Json trip;
  final String today;
  final VoidCallback? onTap;
  final Object? heroTag;
  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final hasCover = TripCoverArt.available(_tripCover(trip['cover']));
    if (!hasCover) {
      return Material(
        color: s.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: s.line),
        ),
        child: JourneyTripRow(trip: trip, today: today, onTap: onTap),
      );
    }
    final (caption, _) = journeyTripCaption(context, trip, today);
    final meta = _tripMeta(context, trip);
    return Material(
      color: s.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: s.line),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 128,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _TripCoverBackground(trip, heroTag: heroTag),
                  PositionedDirectional(
                    start: 12,
                    top: 12,
                    child: JourneyCoverChip(caption),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (trip['title'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _tripText(context, 16, FontWeight.w700),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _tripText(
                        context,
                        13,
                        FontWeight.w400,
                        color: s.text2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One tag per place a trip cover is shown, so a trip in both the banner and
/// the list never gives two heroes the same tag.
Object tripCoverHeroTag(String slot, Json trip) =>
    ('trip-cover', slot, trip['id']);

extension _TripListViews on _TravelListState {
  Future<void> _openListedTrip(Json row, {Object? heroTag}) async {
    await _openTravelTrip(
      context,
      widget.api,
      row,
      widget.onOpenPost,
      heroTag: heroTag,
    );
    if (_current) await _load();
  }

  Widget _quietMessage(String key) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
    child: Text(
      tr(context, key),
      textAlign: TextAlign.center,
      style: _tripText(
        context,
        13,
        FontWeight.w400,
        color: _tripQuiet(context),
      ),
    ),
  );

  Widget _segmented(List<(String, bool, VoidCallback)> options) {
    final s = context.sovo;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: s.surface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final (label, selected, onTap) in options)
            Expanded(
              child: Semantics(
                selected: selected,
                button: true,
                child: Material(
                  color: selected ? s.surface : Colors.transparent,
                  elevation: selected ? 1 : 0,
                  shadowColor: s.elevatedShadow,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onTap,
                    child: SizedBox(
                      height: 38,
                      child: Center(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _tripText(
                            context,
                            13,
                            FontWeight.w700,
                            color: selected ? s.text : s.text2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTrips() {
    final s = context.sovo;
    final today = _utcToday();
    final active = rows
        .where((r) => _tripStatus(r, today) == _TripStatus.active)
        .firstOrNull;
    final upcoming =
        rows
            .where((r) => _tripStatus(r, today) == _TripStatus.upcoming)
            .toList()
          ..sort((a, b) {
            final da = (a['startDate'] ?? '').toString(),
                db = (b['startDate'] ?? '').toString();
            if (da.isEmpty != db.isEmpty) return da.isEmpty ? 1 : -1;
            return da.compareTo(db);
          });
    final past =
        rows.where((r) => _tripStatus(r, today) == _TripStatus.past).toList()
          ..sort(
            (a, b) => (b['startDate'] ?? '').toString().compareTo(
              (a['startDate'] ?? '').toString(),
            ),
          );
    final filter =
        tripFilter ??
        (upcoming.isEmpty && past.isNotEmpty
            ? _TripFilter.past
            : _TripFilter.upcoming);
    final visible = filter == _TripFilter.past ? past : upcoming;
    String label(String key, int n) => '${tr(context, key)} · $n';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const PageStorageKey('travel-trips-list'),
        padding: const EdgeInsets.only(top: 12, bottom: 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (failed)
            TextButton(
              onPressed: busy ? null : () => _load(),
              child: Text(tr(context, 'common.retry')),
            ),
          if (active != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: _TripBanner(
                  active,
                  _TripStatus.active,
                  photo: active['id'] == widget.coverTripId
                      ? widget.coverUrl
                      : null,
                  heroTag: tripCoverHeroTag('banner', active),
                  onTap: () => _openListedTrip(
                    active,
                    heroTag: tripCoverHeroTag('banner', active),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: _segmented([
              (
                label('profile.travelTripUpcoming', upcoming.length),
                filter == _TripFilter.upcoming,
                () => filterTrips(_TripFilter.upcoming),
              ),
              (
                label('profile.travelTripPast', past.length),
                filter == _TripFilter.past,
                () => filterTrips(_TripFilter.past),
              ),
            ]),
          ),
          if (visible.isEmpty && !busy && !failed)
            _quietMessage(
              filter == _TripFilter.past
                  ? 'profile.travelNoPast'
                  : 'profile.travelNoUpcoming',
            ),
          if (filter == _TripFilter.upcoming)
            for (final row in visible)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _UpcomingTripCard(
                  row,
                  today,
                  heroTag: tripCoverHeroTag('card', row),
                  onTap: () => _openListedTrip(
                    row,
                    heroTag: tripCoverHeroTag('card', row),
                  ),
                ),
              )
          else if (visible.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: s.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: s.line),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final (i, row) in visible.indexed) ...[
                      if (i > 0) Divider(height: 1, indent: 80, color: s.line),
                      JourneyTripRow(
                        trip: row,
                        today: today,
                        onTap: () => _openListedTrip(row),
                      ),
                    ],
                  ],
                ),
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

  GlobalKey _dayKey(String day) => stageDayKeys[day] ??= GlobalKey();

  void _jumpToDay(String day, bool hidden) {
    void scroll() {
      final target = stageDayKeys[day]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    }

    if (hidden) {
      _setStageState(() => showPastStages = true);
      WidgetsBinding.instance.addPostFrameCallback((_) => scroll());
    } else {
      scroll();
    }
  }

  Widget _buildStages() {
    final s = context.sovo;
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
    final range = _tripDays(widget.trip);
    final days = {...range, ...groups.keys}.toList()
      ..sort((a, b) {
        if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
        return a.compareTo(b);
      });
    final pastDays = active
        ? days.where((d) => d.isNotEmpty && d.compareTo(today) < 0).toSet()
        : <String>{};
    final pastStops = pastDays.fold<int>(
      0,
      (n, d) => n + (groups[d]?.length ?? 0),
    );
    final collapse = pastDays.isNotEmpty && !showPastStages;
    String dayTitle(String day) {
      final n = range.indexOf(day);
      if (n >= 0) {
        return tr(context, 'profile.travelDayN').replaceAll('{n}', '${n + 1}');
      }
      return day.isEmpty
          ? tr(context, 'profile.travelNoDates')
          : _tripDateLabel(context, day);
    }

    // During the trip, a drawn map of the route around today: up to two
    // stops behind, then the stops ahead, five in all.
    final dated = [
      for (final row in ordered)
        if ((row['day'] ?? '').toString().isNotEmpty) row,
    ];
    final firstAhead = dated.indexWhere(
      (row) => row['day'].toString().compareTo(today) >= 0,
    );
    final routeStart = firstAhead < 0
        ? max(0, dated.length - 5)
        : max(0, firstAhead - 2);
    final routeRows = active
        ? dated.skip(routeStart).take(5).toList()
        : const <Json>[];
    final routeReached = routeRows
        .where((row) => row['day'].toString().compareTo(today) < 0)
        .length;
    String stopName(Json row) {
      final place = (row['placeName'] ?? '').toString().trim();
      final note = (row['note'] ?? '').toString().trim();
      return place.isNotEmpty
          ? place
          : note.isNotEmpty
          ? note
          : tr(context, 'profile.travelStop');
    }

    final routeNames = [for (final row in routeRows) stopName(row)];

    final strip = range.isNotEmpty || days.where((d) => d.isNotEmpty).length > 1
        ? days.where((d) => d.isNotEmpty).toList()
        : const <String>[];
    return Column(
      children: [
        if (busy) const LinearProgressIndicator(),
        if (failed)
          TextButton(
            onPressed: busy ? null : () => _load(),
            child: Text(tr(context, 'common.retry')),
          ),
        if (strip.isNotEmpty)
          Material(
            color: s.surface,
            child: SizedBox(
              height: 74,
              child: ListView.separated(
                key: const ValueKey('trip-day-strip'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                itemCount: strip.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final day = strip[i];
                  final isToday = day == today;
                  final hasStops = groups[day]?.isNotEmpty == true;
                  return Material(
                    color: isToday ? s.primary : s.surface2,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () =>
                          _jumpToDay(day, collapse && pastDays.contains(day)),
                      child: SizedBox(
                        width: 64,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              isToday
                                  ? tr(context, 'profile.travelTripToday')
                                  : dayTitle(day),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _tripText(
                                context,
                                11,
                                FontWeight.w600,
                                color: isToday ? Colors.white : s.text2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _tripDateLabel(context, day),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _tripText(
                                context,
                                13,
                                FontWeight.w700,
                                color: isToday ? Colors.white : s.text,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hasStops
                                    ? (isToday ? Colors.white : s.accent)
                                    : Colors.transparent,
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
          ),
        if (strip.isNotEmpty) Divider(height: 1, color: s.line),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(top: 4, bottom: 16),
              children: [
                if (days.isEmpty && !busy && !failed)
                  _quietMessage('profile.travelNoStages'),
                if (routeNames.length >= 2)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: TripRouteMap(
                      stops: routeNames,
                      reached: routeReached,
                      label: tr(context, 'profile.travelRouteLabel')
                          .replaceAll('{stops}', routeNames.join(', '))
                          .replaceAll('{n}', '$routeReached'),
                    ),
                  ),
                if (collapse)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Material(
                      color: s.surface2,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: const ValueKey('trip-past-days'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () =>
                            _setStageState(() => showPastStages = true),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                          child: Row(
                            children: [
                              AppIcon(
                                LucideIcons.circleCheck,
                                size: 18,
                                color: s.text2,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  tr(
                                    context,
                                    'profile.travelPastStops',
                                  ).replaceAll('{n}', '$pastStops'),
                                  style: _tripText(
                                    context,
                                    13,
                                    FontWeight.w700,
                                    color: s.text2,
                                  ),
                                ),
                              ),
                              AppIcon(
                                LucideIcons.chevronDown,
                                size: 18,
                                color: s.text3,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                for (final day in days)
                  if (!(collapse && pastDays.contains(day)))
                    KeyedSubtree(
                      key: _dayKey(day),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: dayTitle(day),
                                          style: _tripText(
                                            context,
                                            15,
                                            FontWeight.w700,
                                          ),
                                        ),
                                        if (day.isNotEmpty &&
                                            range.contains(day))
                                          TextSpan(
                                            text:
                                                ' · ${_tripDateLabel(context, day)}',
                                            style: _tripText(
                                              context,
                                              13,
                                              FontWeight.w500,
                                              color: s.text2,
                                            ),
                                          ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (day == today) ...[
                                  const SizedBox(width: 8),
                                  JourneyStatusChip(
                                    tr(context, 'profile.travelTripToday'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (groups[day]?.isNotEmpty == true)
                            for (final (i, row) in groups[day]!.indexed)
                              _stageRow(
                                row,
                                selected != null && row['id'] == selected,
                                done: pastDays.contains(day),
                                last: i == groups[day]!.length - 1,
                              )
                          else
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                              child: JourneyDashedButton(
                                icon: LucideIcons.plus,
                                height: 46,
                                label: tr(
                                  context,
                                  'profile.travelAddStopForDay',
                                ),
                                onTap: writing
                                    ? null
                                    : () => _edit({'day': day}),
                              ),
                            ),
                        ],
                      ),
                    ),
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
          icon: LucideIcons.plus,
          onPressed: writing ? null : () => _edit(),
        ),
      ],
    );
  }

  Widget _stageRow(
    Json row,
    bool selected, {
    bool done = false,
    bool last = true,
  }) {
    final s = context.sovo;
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
    final dot = done
        ? Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: s.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: AppIcon(LucideIcons.check, size: 13, color: s.accent),
            ),
          )
        : Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: selected ? s.primary : s.surface,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? s.primary : s.line,
                width: 2,
              ),
            ),
            child: selected
                ? const Center(
                    child: AppIcon(
                      LucideIcons.mapPin,
                      size: 12,
                      color: Colors.white,
                    ),
                  )
                : null,
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 26,
              child: Column(
                children: [
                  const SizedBox(height: 14),
                  dot,
                  Expanded(
                    child: last
                        ? const SizedBox.shrink()
                        : Container(width: 2, color: s.line),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: s.surface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: selected ? s.primary : s.line,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: InkWell(
                    onTap: row['postId'] is int && widget.onOpenPost != null
                        ? () => _open(row)
                        : writing
                        ? null
                        : () => _edit(row),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        14,
                        10,
                        2,
                        10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (selected)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 2,
                                          ),
                                          child: Text(
                                            tr(
                                              context,
                                              'profile.travelNextStop',
                                            ),
                                            style: _tripText(
                                              context,
                                              11.5,
                                              FontWeight.w700,
                                              color: s.accent,
                                            ),
                                          ),
                                        ),
                                      Text(
                                        title,
                                        style: _tripText(
                                          context,
                                          15,
                                          FontWeight.w700,
                                          color: done ? s.text2 : s.text,
                                        ),
                                      ),
                                      if (place.isNotEmpty && note.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            note,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: _tripText(
                                              context,
                                              13,
                                              FontWeight.w400,
                                              color: s.text2,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              PopupMenuButton<String>(
                                enabled: !writing,
                                icon: AppIcon(
                                  LucideIcons.ellipsisVertical,
                                  size: 18,
                                  color: s.text3,
                                ),
                                onSelected: (action) {
                                  if (action == 'edit') {
                                    _edit(row);
                                  } else {
                                    _remove(
                                      '${widget.writePath}/${_enc(row['id'])}',
                                      'profile.travelStopDelete',
                                    );
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text(
                                      tr(context, 'profile.travelStopEdit'),
                                    ),
                                  ),
                                  PopupMenuItem(
                                    value: 'remove',
                                    child: Text(
                                      tr(context, 'profile.travelStopDelete'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if (photos.isNotEmpty)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                top: 8,
                                end: 12,
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final a in photos)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(
                                        a['url'] as String,
                                        width: 72,
                                        height: 56,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const SizedBox.shrink(),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          if (row['postId'] is int && widget.onOpenPost != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: TextButton.icon(
                                onPressed: () => _open(row),
                                style: TextButton.styleFrom(
                                  foregroundColor: s.accent,
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 36),
                                  textStyle: const TextStyle(
                                    fontFamily: kSovoFontFamily,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                icon: const AppIcon(
                                  LucideIcons.newspaper,
                                  size: 16,
                                ),
                                label: Text(
                                  tr(context, 'profile.travelOpenPost'),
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
        ),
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
    final s = context.sovo;
    final style = FilledButton.styleFrom(
      backgroundColor: s.primary,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(
        fontFamily: kSovoFontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(top: BorderSide(color: s.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: SizedBox(
            width: double.infinity,
            child: icon == null
                ? FilledButton(
                    onPressed: onPressed,
                    style: style,
                    child: Text(label),
                  )
                : FilledButton.icon(
                    onPressed: onPressed,
                    style: style,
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
