import 'package:flutter/material.dart';

import '../../../core/widgets/mobile_page_header.dart';
import '../../../core/widgets/mobile_subtab_bar.dart';
import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../public_post_location.dart';
import 'journey_data.dart';
import 'journey_visuals.dart';
import 'trip_cover_art.dart';

const _tabs = [
  ('Overview', LucideIcons.compass),
  ('Map', LucideIcons.map),
  ('Trips', LucideIcons.route),
  ('Collections', LucideIcons.images),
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
  bool loading = false, saving = false;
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
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = dark
        ? theme.colorScheme
        : theme.colorScheme.copyWith(
            primary: const Color(0xff2563eb),
            onPrimary: Colors.white,
            surface: Colors.white,
            onSurface: const Color(0xff17233d),
            onSurfaceVariant: const Color(0xff51627e),
            surfaceContainerLow: const Color(0xfff5f7fd),
            surfaceContainerHighest: const Color(0xffeff4ff),
          );
    // Match the web prototype's system sans stack instead of the app-wide
    // Be Vietnam Pro family. The native fallback supplies Vietnamese glyphs.
    final platformText = Typography.material2021(platform: theme.platform);
    final systemFamily =
        platformText.black.bodyMedium?.fontFamily ?? 'sans-serif';
    final text = theme.textTheme.apply(
      fontFamily: systemFamily,
      fontFamilyFallback: const ['Arial', 'sans-serif'],
      bodyColor: colors.onSurface,
      displayColor: colors.onSurface,
    );
    final actionText = TextStyle(
      fontFamily: systemFamily,
      fontFamilyFallback: const ['Arial', 'sans-serif'],
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      height: 1.3,
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: colors,
        scaffoldBackgroundColor: dark ? null : const Color(0xfff5f7fd),
        textTheme: text,
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(textStyle: actionText),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(textStyle: actionText),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(textStyle: actionText),
        ),
      ),
      child: Builder(builder: buildJourney),
    );
  }

  Widget buildJourney(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final secondary = !primary.contains(index);
    final tripTab = index == 2 && widget.tripsSection != null && query.isEmpty;
    final section = {
      2: 'trips',
      3: 'collections',
      5: 'notes',
      8: 'invitations',
    }[index];
    final actions = <Widget>[
      if (tripTab)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 12),
          child: FilledButton.icon(
            onPressed: () => createTrip(context),
            icon: const Icon(Icons.add, size: 17),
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
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 12),
          child: FilledButton.icon(
            onPressed: widget.onCheckIn,
            icon: const AppIcon(LucideIcons.mapPinPlus, size: 18),
            label: Text(t('CheckIn')),
          ),
        ),
    ];
    final leading = secondary ? BackButton(onPressed: () => go(0)) : null;
    final title = t(secondary ? _tabs[index].$1 : 'Journey');
    return Scaffold(
      appBar: MediaQuery.sizeOf(context).width <= 760
          ? PreferredSize(
              preferredSize: const Size.fromHeight(MobilePageHeader.height),
              child: SafeArea(
                bottom: false,
                child: MobilePageHeader(
                  title: title,
                  leading: leading,
                  actions: actions,
                ),
              ),
            )
          : AppBar(
              titleSpacing: 12,
              backgroundColor: colors.surface,
              foregroundColor: colors.onSurface,
              leading: leading,
              title: Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                  height: 1.2,
                ),
              ),
              actions: actions,
            ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (!tripTab)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: TextField(
                  controller: search,
                  onChanged: (s) =>
                      setState(() => query = s.trim().toLowerCase()),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: t('Search'),
                    prefixIcon: const AppIcon(LucideIcons.search),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).clearButtonTooltip,
                            onPressed: () => go(index),
                            icon: const AppIcon(LucideIcons.x),
                          ),
                  ),
                ),
              ),
            if (!secondary)
              if (MediaQuery.sizeOf(context).width <= 760)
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
                    color: colors.surface,
                    border: Border(
                      bottom: BorderSide(color: colors.outlineVariant),
                    ),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final i in primary)
                            Semantics(
                              selected: index == i && query.isEmpty,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      width: 3,
                                      color: index == i && query.isEmpty
                                          ? colors.primary
                                          : Colors.transparent,
                                    ),
                                  ),
                                ),
                                child: TextButton(
                                  key: keys[i],
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(64, 44),
                                    shape: const RoundedRectangleBorder(),
                                    backgroundColor: index == i && query.isEmpty
                                        ? colors.surfaceContainerHighest
                                        : null,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    foregroundColor: index == i && query.isEmpty
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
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

  Widget heading(BuildContext context, String name, [int? target]) => Row(
    children: [
      Expanded(
        child: Text(
          t(name),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
            height: 1.25,
          ),
        ),
      ),
      if (target != null)
        TextButton(
          onPressed: () => go(target),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).brightness == Brightness.light
                ? const Color(0xff2353d6)
                : null,
            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
              inherit: true,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 0,
            ),
          ),
          child: Text(t(target == 7 ? 'Year' : 'ViewAll')),
        ),
    ],
  );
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = data.passport['currentTrip'];
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final upcoming = upcomingJourneyStages(data.stages, today);
    final next = upcoming.firstOrNull;
    final cover = _tripStagePhoto(data.stages);
    final rawCover = current is Json ? current['cover'] : null;
    final storedCover = rawCover is Json ? rawCover : null;
    final hasCover = cover != null || TripCoverArt.available(storedCover);
    final heroInk = hasCover ? Colors.white : colors.onPrimary;
    final albums = journeyAlbums(data.media).take(8).toList();
    Widget inset(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: child,
    );
    final quietInk = theme.brightness == Brightness.light
        ? const Color(0xff526582)
        : colors.onSurfaceVariant;
    Widget group(String key, List<(String, IconData, int, String)> entries) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: colors.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 7, 16, 7),
                child: Text(
                  t(key),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: quietInk,
                    fontSize: 13,
                    height: 1.3,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            for (final (label, icon, target, description) in entries)
              Material(
                color: colors.surface,
                child: InkWell(
                  onTap: () => go(target),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: theme.brightness == Brightness.light
                              ? const Color(0xffe8ecf7)
                              : colors.outlineVariant,
                        ),
                      ),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 61),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            DecoratedBox(
                              key: ValueKey('journey-explore-icon-$target'),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: SizedBox.square(
                                dimension: 36,
                                child: Center(
                                  child: AppIcon(
                                    icon,
                                    size: 19,
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    t(label),
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0,
                                      height: 1.35,
                                    ),
                                  ),
                                  Text(
                                    t(description),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w400,
                                      letterSpacing: 0,
                                      height: 1.35,
                                      color: quietInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 11),
                            AppIcon(
                              LucideIcons.chevronRight,
                              size: 19,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const PageStorageKey('journey-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          if (loading) const LinearProgressIndicator(),
          if (data.errors.isNotEmpty)
            Center(
              child: TextButton(
                onPressed: () => refresh(),
                child: Text("${t('Failed')} · ${tr(context, 'common.retry')}"),
              ),
            ),
          if (current is Json) ...[
            Material(
              color: colors.primary,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  if (hasCover) ...[
                    Positioned.fill(
                      child: TripCoverArt(
                        cover: storedCover,
                        fallbackUrl: cover,
                      ),
                    ),
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xe60f244b), Color(0xa60f244b)],
                          ),
                        ),
                      ),
                    ),
                  ],
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => openTrip(context, current, next?['id']),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 20, 14, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t('CurrentTrip'),
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: heroInk,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              (current['title'] ?? '').toString(),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontSize: 23,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.5,
                                height: 1.2,
                                color: heroInk,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              [
                                    current['destination'],
                                    current['startDate'],
                                    current['endDate'],
                                  ]
                                  .whereType<String>()
                                  .where((s) => s.isNotEmpty)
                                  .join(' · '),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 13,
                                letterSpacing: 0,
                                color: heroInk,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                AppIcon(
                                  LucideIcons.route,
                                  size: 18,
                                  color: heroInk,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    tr(context, 'profile.previewItinerary'),
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontSize: 13,
                                      letterSpacing: 0,
                                      color: heroInk,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (next != null)
              Material(
                color: colors.surfaceContainerHighest,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  leading: AppIcon(LucideIcons.mapPin, color: colors.primary),
                  title: Text(
                    t(next['day'] == today ? 'NextToday' : 'NextStop'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                    ),
                  ),
                  subtitle: Text(
                    [
                          next['placeName'],
                          next['note'],
                          if (next['day'] != today) next['day'],
                        ]
                        .whereType<String>()
                        .where((s) => s.trim().isNotEmpty)
                        .join(' · '),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openTrip(context, current, next['id']),
                ),
              ),
          ] else if (data.pages.containsKey('passport'))
            ColoredBox(
              color: colors.surface,
              child: inset(
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('NoCurrentTrip'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (widget.onCheckIn != null)
                            FilledButton.tonal(
                              onPressed: widget.onCheckIn,
                              child: Text(t('CheckIn')),
                            ),
                          OutlinedButton.icon(
                            onPressed: () => createTrip(context),
                            icon: const AppIcon(LucideIcons.plus, size: 18),
                            label: Text(t('CreateTrip')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (albums.isNotEmpty) ...[
            const SizedBox(height: 8),
            ColoredBox(
              color: colors.surface,
              child: inset(heading(context, 'RecentMemories', 4)),
            ),
            JourneyMemoryRail(
              albums: albums,
              onAlbum: (album) =>
                  openJourneyAlbum(context, album, widget.onOpenPost),
            ),
          ],
          const SizedBox(height: 12),
          ColoredBox(
            color: colors.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 11, 16, 10),
              child: heading(context, 'ExploreMore'),
            ),
          ),
          group('KeepAndReview', const [
            ('Journal', LucideIcons.notebookPen, 5, 'JournalDesc'),
            ('Collections', LucideIcons.images, 3, 'CollectionsDesc'),
            ('Card', LucideIcons.bookOpen, 9, 'PassportDesc'),
          ]),
          group('Activities', const [
            ('Badges', LucideIcons.award, 6, 'BadgesDesc'),
            ('Year', LucideIcons.calendarDays, 7, 'YearDesc'),
            ('Invitations', LucideIcons.mail, 8, 'InvitationsDesc'),
          ]),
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
