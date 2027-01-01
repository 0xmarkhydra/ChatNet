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
