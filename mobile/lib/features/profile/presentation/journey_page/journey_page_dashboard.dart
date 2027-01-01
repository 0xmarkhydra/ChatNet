part of '../journey_page.dart';

/// Current trip card and the dashboard.
extension _JourneyDashboard on _JourneyPageState {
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
                              fontWeight: FontWeight.w700,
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
    final media = data.mediaFor(places);
    final trips = data.rows('trips');
    final badges = (p['badges'] as List?) ?? [];
    final badgeLevels = TravelBadgeLevel.parse(p['badgeLevels']);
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
    if (active == 6 && badgeLevels.isNotEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(12),
          child: TravelBadgeGallery(
            earned: badges.whereType<String>().toSet(),
            levels: badgeLevels,
            preview: false,
          ),
        ),
      );
    } else if (active == 6) {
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
            trailing: const AppIcon(LucideIcons.chevronRight),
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
