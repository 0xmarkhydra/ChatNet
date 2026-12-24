import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/sovo/sovo_empty_state.dart';
import '../../../core/widgets/mobile_page_header.dart';
import '../../../presentation/mobile_header_search.dart';
import '../../../core/widgets/mobile_subtab_bar.dart';
import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../public_post_location.dart';
import 'journey_data.dart';
import 'journey_visuals.dart';
import 'journey_widgets.dart';
import 'trip_cover_art.dart';

const _tabs = [
  ('Overview', LucideIcons.compass),
  ('Map', LucideIcons.map),
  ('Trips', LucideIcons.route),
  ('Collections', LucideIcons.bookmark),
  ('Memories', LucideIcons.images),
  ('Journal', LucideIcons.notebookPen),
  ('Badges', LucideIcons.award),
  ('Year', LucideIcons.calendarDays),
  ('Invitations', LucideIcons.mail),
  ('Card', LucideIcons.bookOpen),
];

class JourneyPage extends StatefulWidget {
  const JourneyPage({
    super.key,
    required this.api,
    required this.section,
    this.tripsSection,
    this.onOpenPost,
    this.onCheckIn,
    this.onOpenTrip,
    this.onCreateTrip,
  });
  final Api api;
  final Widget Function(String) section;
  final Widget Function(int revision, String? coverTripId, String? coverUrl)?
  tripsSection;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onCheckIn;
  final Future<void> Function(BuildContext, Json, Object?)? onOpenTrip;
  final Future<bool> Function(BuildContext)? onCreateTrip;
  @override
  State<JourneyPage> createState() => _JourneyPageState();
}

class _JourneyPageState extends State<JourneyPage> {
  late final data = JourneyData(widget.api);
  final search = TextEditingController();
  static const primary = [0, 2, 1, 4];
  final keys = List.generate(_tabs.length, (_) => GlobalKey());
  int index = 0;
  int tripRevision = 0;
  bool loading = false, saving = false, searching = false;
  String query = '';
  String t(String name) => tr(context, 'profile.travel$name');
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> refresh({String? more}) async {
    if (loading || saving) return;
    setState(() => loading = true);
    final requests = more == null
        ? [
            'passport',
            'posts',
            'items',
            'trips',
            if (index == 7) 'years',
            if (index == 9) 'catalog',
          ]
        : [more];
    await Future.wait(requests.map((k) => data.fetch(k, more: more != null)));
    if (!mounted) return;
    if (more == null) {
      final current = data.passport['currentTrip'];
      final id = current is Json ? current['id'] as String? : null;
      await data.fetchStages(id);
    }
    if (!mounted) return;
    setState(() => loading = false);
    if (more == null &&
        ((index == 7 && !requests.contains('years')) ||
            (index == 9 && !requests.contains('catalog')))) {
      await refresh();
    }
  }

  void go(int i) {
    search.clear();
    setState(() {
      query = '';
      searching = false;
      index = i;
    });
    final anchor = keys[i].currentContext;
    if (anchor != null && MediaQuery.sizeOf(context).width > 760) {
      Scrollable.ensureVisible(
        anchor,
        alignment: 0.5,
        duration: const Duration(milliseconds: 200),
      );
    }
    if ([0, 7, 9].contains(i)) refresh();
  }

  Future<void> visibility(String? v) async {
    if (v == null || saving || data.epoch != widget.api.generation) return;
    setState(() => saving = true);
    try {
      final result = object(
        await widget.api.request('PUT', '$travelRoot/me/settings', {
          'visibility': v,
        }),
      );
      if (result['visibility'] != v) throw const FormatException();
      if (mounted && data.epoch == widget.api.generation) {
        data.passport['visibility'] = v;
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(t('Failed'))));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final secondary = !primary.contains(index);
    final tripTab = index == 2 && widget.tripsSection != null && query.isEmpty;
    final section = {
      2: 'trips',
      3: 'collections',
      5: 'notes',
      8: 'invitations',
    }[index];
    final narrow = MediaQuery.sizeOf(context).width < 420;
    final actions = <Widget>[
      if (!tripTab && !secondary)
        compact
            ? MobileHeaderSearchButton(
                key: const ValueKey('journey-header-search'),
                onPressed: toggleSearch,
              )
            : IconButton(
                key: const ValueKey('journey-header-search'),
                tooltip: t('Search'),
                onPressed: toggleSearch,
                isSelected: searching,
                icon: AppIcon(searching ? LucideIcons.x : LucideIcons.search),
              ),
      if (tripTab)
        Padding(
          padding: EdgeInsetsDirectional.only(end: compact ? 0 : 12),
          child: FilledButton.icon(
            onPressed: () => createTrip(context),
            style: journeyPillButton(context),
            icon: const AppIcon(LucideIcons.plus, size: 17),
            label: Text(t('CreateTripShort')),
          ),
        ),
      if (!tripTab)
        IconButton(
          key: const ValueKey('journey-header-card'),
          tooltip: t('Card'),
          onPressed: () => go(9),
          icon: const AppIcon(LucideIcons.bookOpen),
        ),
      if (!tripTab && widget.onCheckIn != null)
        narrow
            ? IconButton(
                tooltip: t('CheckIn'),
                style: MobilePageHeader.actionStyle(context, primary: true),
                onPressed: widget.onCheckIn,
                icon: const AppIcon(LucideIcons.mapPinPlus),
              )
            : Padding(
                padding: EdgeInsetsDirectional.only(end: compact ? 0 : 12),
                child: FilledButton.icon(
                  onPressed: widget.onCheckIn,
                  style: journeyPillButton(context),
                  icon: const AppIcon(LucideIcons.mapPinPlus, size: 18),
                  label: Text(t('CheckIn')),
                ),
              ),
    ];
    final leading = secondary ? BackButton(onPressed: () => go(0)) : null;
    final title = t(secondary ? _tabs[index].$1 : 'Journey');
    final searchField = searching && !tripTab
        ? TextField(
            key: const ValueKey('journey-search-field'),
            controller: search,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            style: TextStyle(fontSize: 15, color: s.text),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: s.surface,
              hintText: t('Search'),
              hintStyle: TextStyle(color: s.text3),
              prefixIcon: AppIcon(LucideIcons.search, color: s.text3),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: s.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: s.line),
              ),
            ),
          )
        : null;
    return Scaffold(
      backgroundColor: s.bg,
      appBar: compact
          ? PreferredSize(
              preferredSize: const Size.fromHeight(MobilePageHeader.height),
              child: SafeArea(
                bottom: false,
                child: MobilePageHeader(
                  title: title,
                  leading: leading,
                  actions: actions,
                  expandedSearch: searching && !tripTab
                      ? MobileExpandedHeaderSearch(
                          inputKey: const ValueKey('journey-search-field'),
                          closeKey: const ValueKey('journey-search-close'),
                          controller: search,
                          autofocus: true,
                          onChanged: (v) =>
                              setState(() => query = v.trim().toLowerCase()),
                          onClose: toggleSearch,
                        )
                      : null,
                ),
              ),
            )
          : AppBar(
              titleSpacing: 12,
              backgroundColor: s.surface,
              foregroundColor: s.text,
              surfaceTintColor: Colors.transparent,
              leading: leading,
              title: Text(
                title,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.3,
                  height: 1.2,
                  color: s.text,
                ),
              ),
              actions: actions,
            ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (!compact && searchField != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: searchField,
              ),
            if (!secondary)
              if (compact)
                MobileSubtabBar(
                  key: const ValueKey('journey-tabs'),
                  labels: [for (final i in primary) t(_tabs[i].$1)],
                  tabKeys: [
                    for (final i in primary) ValueKey('journey-tab-$i'),
                  ],
                  selectedIndex: query.isEmpty ? primary.indexOf(index) : -1,
                  onSelected: (i) => go(primary[i]),
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: s.surface,
                    border: Border(bottom: BorderSide(color: s.line)),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          for (final i in primary)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: Semantics(
                                selected: index == i && query.isEmpty,
                                child: TextButton(
                                  key: keys[i],
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(64, 36),
                                    shape: const StadiumBorder(),
                                    backgroundColor: index == i && query.isEmpty
                                        ? s.primary
                                        : s.surface2,
                                    foregroundColor: index == i && query.isEmpty
                                        ? Colors.white
                                        : s.text2,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    textStyle: const TextStyle(
                                      fontFamily: kSovoFontFamily,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  onPressed: () => go(i),
                                  child: Text(t(_tabs[i].$1)),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            Expanded(
              child: tripTab
                  ? widget.tripsSection!(
                      tripRevision,
                      data.stagesTrip,
                      _tripStagePhoto(data.stages),
                    )
                  : section != null && query.isEmpty
                  ? widget.section(section)
                  : query.isEmpty && index == 0
                  ? overview(context)
                  : dashboard(context),
            ),
          ],
        ),
      ),
    );
  }

  void toggleSearch() {
    if (searching) {
      search.clear();
      setState(() {
        searching = false;
        query = '';
      });
    } else {
      setState(() => searching = true);
    }
  }

  Widget heading(
    BuildContext context,
    String name, {
    int? target,
    String? action,
  }) {
    final s = context.sovo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              t(name),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -.2,
                height: 1.25,
                color: s.text,
              ),
            ),
          ),
          if (target != null)
            TextButton(
              onPressed: () => go(target),
              style: TextButton.styleFrom(
                foregroundColor: s.accent,
                minimumSize: const Size(44, 36),
                textStyle: const TextStyle(
                  fontFamily: kSovoFontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(t(action ?? 'ViewAll')),
            ),
        ],
      ),
    );
  }

  Future<void> openTrip(
    BuildContext context,
    Json trip, [
    Object? stageId,
  ]) async {
    final open = widget.onOpenTrip;
    if (open == null || trip['id'] == null) {
      go(2);
      return;
    }
    await open(context, trip, stageId);
    if (mounted && index == 0) await refresh();
  }

  Future<void> createTrip(BuildContext context) async {
    final create = widget.onCreateTrip;
    if (create == null) {
      go(2);
      return;
    }
    if (await create(context) && mounted) {
      setState(() => tripRevision++);
      await refresh();
    }
  }

  Widget overview(BuildContext context) {
    final s = context.sovo;
    final current = data.passport['currentTrip'];
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final next = upcomingJourneyStages(data.stages, today).firstOrNull;
    final albums = journeyAlbums(data.media).take(8).toList();
    final passportReady = data.pages.containsKey('passport');
    final p = data.passport;
    final upcoming =
        data
            .rows('trips')
            .where(
              (trip) =>
                  (current is! Json || trip['id'] != current['id']) &&
                  (trip['startDate'] ?? '').toString().compareTo(today) > 0,
            )
            .toList()
          ..sort(
            (a, b) => (a['startDate'] ?? '').toString().compareTo(
              (b['startDate'] ?? '').toString(),
            ),
          );
    Widget card({required Widget child, EdgeInsetsGeometry? padding}) =>
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: padding,
          decoration: BoxDecoration(
            color: s.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: s.line),
          ),
          child: child,
        );
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const PageStorageKey('journey-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 28),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (data.errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SovoErrorState(
                key: const ValueKey('journey-load-error'),
                compact: true,
                title: t('Failed'),
                retryLabel: tr(context, 'common.retry'),
                onRetry: loading ? null : () => refresh(),
              ),
            ),
          if (current is Json)
            currentTripCard(context, current, next, today)
          else if (passportReady)
            card(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  JourneyIconTile(LucideIcons.compass, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('NoCurrentTrip'),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: s.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          t('First'),
                          style: TextStyle(fontSize: 13, color: s.text2),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onCheckIn != null) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: widget.onCheckIn,
                      style: FilledButton.styleFrom(
                        backgroundColor: s.primarySoft,
                        foregroundColor: s.onPrimarySoft,
                        minimumSize: const Size(0, 40),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontFamily: kSovoFontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(t('CheckIn')),
                    ),
                  ],
                ],
              ),
            ),
          if (passportReady) ...[
            heading(context, 'Footprints', target: 9, action: 'Card'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (i, (label, value)) in [
                    (
                      'Provinces',
                      p['provincesTotal'] == null
                          ? '${p['provincesVisited'] ?? 0}'
                          : '${p['provincesVisited'] ?? 0}/${p['provincesTotal']}',
                    ),
                    ('Countries', '${p['countriesCount'] ?? 0}'),
                    ('Checkins', '${data.places.length}'),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: JourneyStatTile(
                        key: ValueKey('journey-stat-$label'),
                        value: value,
                        label: t(label),
                        onTap: () => go(9),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          heading(context, 'TripUpcoming', target: upcoming.isEmpty ? null : 2),
          if (upcoming.isNotEmpty)
            card(
              child: Column(
                children: [
                  for (final (i, trip) in upcoming.take(3).indexed) ...[
                    if (i > 0) Divider(height: 1, indent: 80, color: s.line),
                    JourneyTripRow(
                      trip: trip,
                      today: today,
                      onTap: () => openTrip(context, trip),
                    ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, upcoming.isEmpty ? 0 : 10, 16, 0),
            child: JourneyDashedButton(
              icon: LucideIcons.plus,
              label: t('CreateTrip'),
              onTap: () => createTrip(context),
            ),
          ),
          if (albums.isNotEmpty) ...[
            heading(context, 'RecentMemories', target: 4),
            JourneyMemoryRail(
              albums: albums,
              onAlbum: (album) =>
                  openJourneyAlbum(context, album, widget.onOpenPost),
            ),
          ],
          heading(context, 'KeepAndReview'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 8.0;
                final columns = box.maxWidth >= 600 ? 6 : 3;
                final width = (box.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final (label, icon, target) in const [
                      ('Journal', LucideIcons.notebookPen, 5),
                      ('Collections', LucideIcons.bookmark, 3),
                      ('Card', LucideIcons.bookOpen, 9),
                      ('Badges', LucideIcons.award, 6),
                      ('Year', LucideIcons.calendarDays, 7),
                      ('Invitations', LucideIcons.mail, 8),
                    ])
                      SizedBox(
                        width: width,
                        child: JourneyShortcutTile(
                          iconKey: ValueKey('journey-explore-icon-$target'),
                          icon: icon,
                          label: t(label),
                          onTap: () => go(target),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget currentTripCard(
    BuildContext context,
    Json current,
    Json? next,
    String today,
  ) {
    final s = context.sovo;
    final cover = _tripStagePhoto(data.stages);
    final rawCover = current['cover'];
    final storedCover = rawCover is Json ? rawCover : null;
    final hasCover = cover != null || TripCoverArt.available(storedCover);
    final start = journeyDate(current['startDate']);
    final end = journeyDate(current['endDate']);
    final now = journeyDate(today);
    final total = start != null && end != null && !end.isBefore(start)
        ? end.difference(start).inDays + 1
        : null;
    final dayIndex = total != null && now != null
        ? now.difference(start!).inDays + 1
        : null;
    final inRange = dayIndex != null && dayIndex >= 1 && dayIndex <= total!;
    final status = [
      t('TripActive'),
      if (inRange)
        t(
          'TripDayOf',
        ).replaceAll('{day}', '$dayIndex').replaceAll('{total}', '$total'),
    ].join(' · ');
    final meta = [
      (current['destination'] ?? '').toString().trim(),
      journeyDateRange(context, current['startDate'], current['endDate']),
    ].where((v) => v.isNotEmpty).join(' · ');
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 188,
            child: Stack(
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
                  child: hasCover
                      ? TripCoverArt(cover: storedCover, fallbackUrl: cover)
                      : null,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x000b1020), Color(0xcc0b1020)],
                      stops: [.35, 1],
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () => openTrip(context, current, next?['id']),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          JourneyCoverChip(status),
                          const Spacer(),
                          Text(
                            (current['title'] ?? '').toString(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.4,
                              height: 1.2,
                              color: Colors.white,
                            ),
                          ),
                          if (meta.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xe6ffffff),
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
          ),
          if (inRange && total <= 31)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Row(
                children: [
                  for (var d = 1; d <= total; d++) ...[
                    if (d > 1) const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: d <= dayIndex ? s.primary : s.surface2,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Material(
                color: s.primarySoft,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => openTrip(context, current, next['id']),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: Row(
                      children: [
                        AppIcon(LucideIcons.mapPin, size: 20, color: s.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t(
                                  next['day'] == today
                                      ? 'NextToday'
                                      : 'NextStop',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: s.onPrimarySoft,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                      next['placeName'],
                                      next['note'],
                                      if (next['day'] != today)
                                        journeyShortDate(context, next['day']),
                                    ]
                                    .whereType<String>()
                                    .where((v) => v.trim().isNotEmpty)
                                    .join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: s.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                        AppIcon(
                          LucideIcons.chevronRight,
                          size: 18,
                          color: s.text3,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => openTrip(context, current, next?['id']),
                style: TextButton.styleFrom(
                  foregroundColor: s.accent,
                  minimumSize: const Size(44, 44),
                  textStyle: const TextStyle(
                    fontFamily: kSovoFontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const AppIcon(LucideIcons.route, size: 17),
                label: Text(tr(context, 'profile.previewItinerary')),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget dashboard(BuildContext context) {
    final p = data.passport;
    final places = data.places;
    final media = data.media;
    final trips = data.rows('trips');
    final badges = (p['badges'] as List?) ?? [];
    final active = query.isEmpty ? index : -1;
    final children = <Widget>[];
    if (active == 1) {
      final pins = places
          .map((post) => parseMapCheckIn(namedPostCheckIn(post)))
          .whereType<MapCheckIn>()
          .toList();
      if (pins.isNotEmpty) {
        children.add(
          SizedBox(
            height: 286,
            child: JourneyMap(
              pins,
              key: ValueKey(
                Object.hashAll(
                  pins.map((pin) => (pin.latitude, pin.longitude)),
                ),
              ),
              embedded: true,
            ),
          ),
        );
      }
    }
    if (active == -1 || active == 1) {
      children.addAll([
        for (final post in places)
          if (placeName(post).toLowerCase().contains(query))
            ListTile(
              leading: const AppIcon(LucideIcons.mapPin),
              title: Text(placeName(post)),
              subtitle: Text(
                (post['createdAt'] ?? '').toString().split('T').first,
              ),
              onTap: widget.onOpenPost == null || post['id'] is! int
                  ? null
                  : () => widget.onOpenPost!(post['id'] as int),
            ),
      ]);
    }
    if (active == -1) {
      for (final trip in trips.where(
        (e) =>
            '${e['title']} ${e['destination']}'.toLowerCase().contains(query),
      )) {
        children.add(
          ListTile(
            leading: const AppIcon(LucideIcons.route),
            title: Text((trip['title'] ?? '').toString()),
            subtitle: Text((trip['destination'] ?? '').toString()),
            onTap: () => openTrip(context, trip),
          ),
        );
      }
    }
    if (active == 6) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final code in [
                'first_checkin',
                'ten_provinces',
                'all_vietnam',
                'three_countries',
                'five_shared_trips',
              ])
                Chip(
                  avatar: AppIcon(
                    badges.contains(code)
                        ? LucideIcons.award
                        : LucideIcons.lock,
                    size: 18,
                  ),
                  label: Text(t(code)),
                ),
            ],
          ),
        ),
      );
    }
    if (active == 4 && media.isNotEmpty) {
      final albums = journeyAlbums(media);
      children.addAll([
        for (final album in albums)
          ListTile(
            key: ValueKey(album.key),
            leading: SizedBox(
              width: 54,
              height: 44,
              child: JourneyAlbumCover(album),
            ),
            title: Text(album.place.isEmpty ? t('Memories') : album.place),
            subtitle: album.date == null
                ? null
                : Text(
                    MaterialLocalizations.of(
                      context,
                    ).formatShortDate(album.date!.toLocal()),
                  ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openJourneyAlbum(context, album, widget.onOpenPost),
          ),
      ]);
    }
    if (active == 7) {
      for (final y in data.rows('years')) {
        children.add(
          Card(
            child: ListTile(
              leading: const AppIcon(LucideIcons.calendarDays),
              title: Text('${y['year']}'),
              subtitle: Text(
                "${t('Trips')}: ${y['tripsCount']} · ${t('CheckIn')}: ${y['checkinsCount']} · ${t('Memories')}: ${y['memoriesCount']}",
              ),
            ),
          ),
        );
      }
    }
    if (active == 9 && p.isNotEmpty) {
      final provinces = {
        for (final region in objects(data.pages['catalog']?['provinces']))
          region['code']: region['name'],
      };
      children.add(
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '@${widget.api.user['username']}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final k in ['provinces', 'countries']) ...[
                  const SizedBox(height: 16),
                  Text(
                    k == 'provinces'
                        ? "${t('Provinces')} · ${p['provincesVisited'] ?? '—'}/${p['provincesTotal'] ?? '—'}"
                        : "${t('Countries')} · ${p['countriesCount'] ?? '—'}",
                  ),
                  for (final v in objects(p[k]))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        ((k == 'provinces' ? provinces[v['code']] : null) ??
                                v['code'] ??
                                '')
                            .toString(),
                      ),
                    ),
                ],
                if (['private', 'counts', 'details'].contains(p['visibility']))
                  DropdownButton<String>(
                    isExpanded: true,
                    value: p['visibility'],
                    items: [
                      for (final v in ['private', 'counts', 'details'])
                        DropdownMenuItem(
                          value: v,
                          child: Text("${t('Settings')} · ${t(v)}"),
                        ),
                    ],
                    onChanged: saving || loading ? null : visibility,
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => refresh(),
      child: ListView(
        key: ValueKey(active),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          if (active == -1) heading(context, 'Search'),
          if (loading) const LinearProgressIndicator(),
          if (data.errors.isNotEmpty)
            TextButton(
              onPressed: () => refresh(),
              child: Text("${t('Failed')} · ${tr(context, 'common.retry')}"),
            ),
          if (children.isEmpty && !loading)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(active == -1 ? t('NoResults') : t('Empty')),
              ),
            ),
          for (final child in children)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: child),
          for (final k in data.cursors.keys)
            if ((k == 'posts' && [-1, 1, 4].contains(active)) ||
                (k == 'items' && active == 4) ||
                (k == 'trips' && active == -1))
              OutlinedButton(
                onPressed: loading ? null : () => refresh(more: k),
                child: Text(
                  "${t('More')} · ${t(k == 'posts'
                      ? 'CheckIn'
                      : k == 'items'
                      ? 'Memories'
                      : 'Trips')}",
                ),
              ),
        ],
      ),
    );
  }
}

String? _tripStagePhoto(List<Json> stages) => stages
    .expand((stage) => objects(stage['photos']))
    .where((photo) => photo['kind'] == 'image' && photo['url'] is String)
    .map((photo) => (photo['url'] as String).trim())
    .where((url) => url.isNotEmpty)
    .firstOrNull;
