part of 'travel_screen.dart';

/// The day-by-day stages of a trip and their rows.
extension _TripStageViews on _TravelListState {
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
