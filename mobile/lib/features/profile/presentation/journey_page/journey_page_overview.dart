part of '../journey_page.dart';

/// Refresh, navigation, heading and the overview.
extension _JourneyOverview on _JourneyPageState {
  String t(String name) => tr(context, 'profile.travel$name');

  Future<void> refresh({String? more}) async {
    if (loading || saving) return;
    _rebuild(() => loading = true);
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
    _rebuild(() => loading = false);
    if (more == null &&
        ((index == 7 && !requests.contains('years')) ||
            (index == 9 && !requests.contains('catalog')))) {
      await refresh();
    }
  }

  void go(int i) {
    search.clear();
    _rebuild(() {
      query = '';
      searching = false;
      index = i;
    });
    final anchor = keys[i].currentContext;
    if (anchor != null) {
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
    _rebuild(() => saving = true);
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
      if (mounted) _rebuild(() => saving = false);
    }
  }

  void toggleSearch() {
    if (searching) {
      search.clear();
      _rebuild(() {
        searching = false;
        query = '';
      });
    } else {
      _rebuild(() => searching = true);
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
                fontWeight: FontWeight.w700,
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
      _rebuild(() => tripRevision++);
      await refresh();
    }
  }

  Widget overview(BuildContext context) {
    final s = context.sovo;
    final current = data.passport['currentTrip'];
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final next = upcomingJourneyStages(data.stages, today).firstOrNull;
    final places = data.places;
    final albums = journeyAlbums(data.mediaFor(places)).take(8).toList();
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
            Center(
              child: TextButton(
                onPressed: () => refresh(),
                child: Text("${t('Failed')} · ${tr(context, 'common.retry')}"),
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
                    ('Checkins', '${places.length}'),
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
}
