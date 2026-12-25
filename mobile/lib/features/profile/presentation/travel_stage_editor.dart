part of 'travel_screen.dart';

extension _StageEditorView on _TravelEditorState {
  Widget _sectionLabel(String key) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
    child: Text(
      tr(context, key),
      style: _tripText(context, 13, FontWeight.w700, color: context.sovo.text2),
    ),
  );

  Future<void> _pickStageDay() async {
    final today = DateTime.now();
    final currentDate = _tripDate(draft['day']) ?? today;
    final next = await showDatePicker(
      context: context,
      initialDate: currentDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (!current || next == null) return;
    change('day', _isoDay(DateTime.utc(next.year, next.month, next.day)));
  }

  Widget _stageDays() {
    final s = context.sovo;
    final range = _tripDays(widget.trip);
    final selectedDay = (draft['day'] ?? '').toString();
    if (range.isEmpty) {
      return Material(
        color: s.surface2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: const ValueKey('stage-day-picker'),
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : _pickStageDay,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                AppIcon(LucideIcons.calendarDays, size: 18, color: s.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _tripDateLabel(context, selectedDay),
                    style: _tripText(context, 14, FontWeight.w600),
                  ),
                ),
                AppIcon(LucideIcons.chevronDown, size: 18, color: s.text3),
              ],
            ),
          ),
        ),
      );
    }
    final days = [
      ...range,
      if (selectedDay.isNotEmpty && !range.contains(selectedDay)) selectedDay,
    ];
    final today = _utcToday();
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 8.0;
        final width = (box.maxWidth - gap * 4) / 5;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final day in days)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: day == selectedDay,
                  button: true,
                  child: Material(
                    color: day == selectedDay ? s.primary : s.surface2,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: ValueKey('stage-day-$day'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: busy ? null : () => change('day', day),
                      child: SizedBox(
                        height: 54,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              day == today
                                  ? tr(context, 'profile.travelTripToday')
                                  : range.contains(day)
                                  ? tr(
                                      context,
                                      'profile.travelDayN',
                                    ).replaceAll(
                                      '{n}',
                                      '${range.indexOf(day) + 1}',
                                    )
                                  : '•',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _tripText(
                                context,
                                11,
                                FontWeight.w600,
                                color: day == selectedDay
                                    ? Colors.white
                                    : s.text2,
                              ),
                            ),
                            Text(
                              _tripDateLabel(context, day),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _tripText(
                                context,
                                12.5,
                                FontWeight.w700,
                                color: day == selectedDay
                                    ? Colors.white
                                    : s.text,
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
        );
      },
    );
  }

  Widget _placeRow(Json place, bool selected) {
    final s = context.sovo;
    final name = (place['name'] ?? place['id']).toString();
    final detail = [
      place['address'],
      place['city'],
      place['province'],
    ].whereType<String>().where((v) => v.trim().isNotEmpty).join(' · ');
    return Material(
      color: selected ? s.primarySoft : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: ValueKey('stage-place-${place['id']}'),
        borderRadius: BorderRadius.circular(12),
        onTap: busy
            ? null
            : () {
                _updateTripState(() {
                  if (selected) {
                    draft['placeId'] = null;
                    draft['placeName'] = null;
                  } else {
                    draft['placeId'] = place['id'].toString();
                    draft['placeName'] = name;
                  }
                });
                _persist();
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              const JourneyIconTile(LucideIcons.mapPin, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _tripText(context, 14, FontWeight.w700),
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _tripText(
                          context,
                          12,
                          FontWeight.w400,
                          color: s.text2,
                        ),
                      ),
                  ],
                ),
              ),
              if (selected)
                AppIcon(LucideIcons.check, size: 18, color: s.accent),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stagePlaces() {
    final s = context.sovo;
    final selectedId = draft['placeId']?.toString();
    final selected = places
        .where((p) => p['id'].toString() == selectedId)
        .firstOrNull;
    final query = placeQuery.toLowerCase();
    final matches = places
        .where((p) => p['id'].toString() != selectedId)
        .where(
          (p) =>
              query.isEmpty ||
              (p['name'] ?? '').toString().toLowerCase().contains(query),
        )
        .take(query.isEmpty ? 4 : 8)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('stage-place-search'),
          controller: placeSearch,
          enabled: !busy,
          onChanged: (v) => _updateTripState(() => placeQuery = v.trim()),
          style: _tripText(context, 14, FontWeight.w400),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: s.surface2,
            hintText: tr(context, 'profile.travelSearchPlace'),
            hintStyle: TextStyle(color: s.text3),
            prefixIcon: AppIcon(LucideIcons.search, size: 18, color: s.text3),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (selected != null) _placeRow(selected, true),
        if (selected == null && selectedId != null)
          _placeRow({
            'id': selectedId,
            'name': draft['placeName'] ?? selectedId,
          }, true),
        for (final place in matches) _placeRow(place, false),
        if (matches.isEmpty &&
            query.isNotEmpty &&
            !(selected?['name'] ?? draft['placeName'] ?? '')
                .toString()
                .toLowerCase()
                .contains(query))
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              tr(context, 'profile.travelNoPlaces'),
              style: _tripText(context, 13, FontWeight.w400, color: s.text2),
            ),
          ),
      ],
    );
  }

  Widget _stagePhotos() {
    final s = context.sovo;
    final photos = objects(draft['photos']);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 8.0;
        final width = (box.maxWidth - gap * 3) / 4;
        Widget tile({required Widget child, VoidCallback? onTap, Key? key}) =>
            SizedBox.square(
              dimension: width,
              child: Material(
                color: s.surface2,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(key: key, onTap: onTap, child: child),
              ),
            );
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final a in photos)
              Stack(
                children: [
                  tile(
                    child: (a['url'] is String)
                        ? Image.network(
                            a['url'] as String,
                            width: width,
                            height: width,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Center(
                              child: AppIcon(LucideIcons.image, color: s.text3),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppIcon(LucideIcons.image, color: s.accent),
                                const SizedBox(height: 4),
                                Text(
                                  (a['name'] ?? '').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _tripText(
                                    context,
                                    10.5,
                                    FontWeight.w500,
                                    color: s.text2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  PositionedDirectional(
                    top: 2,
                    end: 2,
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).deleteButtonTooltip,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0x990b1020),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.square(28),
                        padding: EdgeInsets.zero,
                      ),
                      iconSize: 14,
                      onPressed: busy
                          ? null
                          : () => change(
                              'photos',
                              photos
                                  .where(
                                    (v) => v['storageRef'] != a['storageRef'],
                                  )
                                  .toList(),
                            ),
                      icon: const AppIcon(LucideIcons.x),
                    ),
                  ),
                ],
              ),
            if (photos.length < 4)
              tile(
                key: const ValueKey('stage-add-photo'),
                onTap: busy ? null : _photos,
                child: Center(
                  child: AppIcon(LucideIcons.plus, color: s.accent),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _pickPost() async {
    final s = context.sovo;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: s.surface,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
              child: Text(
                tr(sheet, 'profile.travelAttachPost'),
                style: _tripText(sheet, 17, FontWeight.w700),
              ),
            ),
            Expanded(
              child: posts.isEmpty
                  ? Center(
                      child: Text(
                        tr(sheet, 'profile.travelNoResults'),
                        style: _tripText(
                          sheet,
                          13,
                          FontWeight.w400,
                          color: s.text2,
                        ),
                      ),
                    )
                  : ListView(
                      children: [
                        if (draft['postId'] != null)
                          ListTile(
                            leading: const AppIcon(LucideIcons.x),
                            title: Text(tr(sheet, 'profile.travelDetachPost')),
                            onTap: () => Navigator.of(sheet).pop(''),
                          ),
                        for (final post in posts)
                          ListTile(
                            leading: const AppIcon(LucideIcons.newspaper),
                            title: Text(
                              postPreviewText(post['content'] ?? post['id']),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: post['id'] == draft['postId']
                                ? AppIcon(LucideIcons.check, color: s.accent)
                                : null,
                            onTap: () =>
                                Navigator.of(sheet).pop(post['id'].toString()),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
    if (!current || choice == null) return;
    change('postId', choice.isEmpty ? null : int.tryParse(choice));
  }

  Widget _buildStageEditor() {
    final s = context.sovo;
    final editing = widget.initial['version'] != null;
    final post = posts.where((p) => p['id'] == draft['postId']).firstOrNull;
    return Material(
      color: s.surface,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: s.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(
                        context,
                        editing
                            ? 'profile.travelStopEdit'
                            : 'profile.travelAddStop',
                      ),
                      style: _tripText(context, 18, FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const AppIcon(LucideIcons.x),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  _sectionLabel('profile.previewDay'),
                  _stageDays(),
                  _sectionLabel('profile.travelPlaces'),
                  _stagePlaces(),
                  _sectionLabel('profile.travelStopNote'),
                  TextFormField(
                    key: const ValueKey('stage-note'),
                    initialValue: draft['note']?.toString() ?? '',
                    maxLength: 2000,
                    minLines: 3,
                    maxLines: 6,
                    enabled: !busy,
                    style: _tripText(context, 14, FontWeight.w400),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: s.surface2,
                      hintText: tr(context, 'profile.travelStopNoteHint'),
                      hintStyle: TextStyle(color: s.text3),
                      counterText: '',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (v) => change('note', v),
                  ),
                  _sectionLabel('profile.travelPhotosMax'),
                  _stagePhotos(),
                  if (draft['postId'] != null) ...[
                    _sectionLabel('profile.travelAttachPost'),
                    Material(
                      color: s.surface2,
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        leading: AppIcon(
                          LucideIcons.newspaper,
                          color: s.accent,
                        ),
                        title: Text(
                          postPreviewText(
                            post?['content'] ?? '#${draft['postId']}',
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _tripText(context, 13, FontWeight.w500),
                        ),
                        trailing: IconButton(
                          tooltip: tr(context, 'profile.travelDetachPost'),
                          onPressed: busy ? null : () => change('postId', null),
                          icon: const AppIcon(LucideIcons.x, size: 18),
                        ),
                      ),
                    ),
                  ],
                  if (failed)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        tr(context, 'profile.tripWriteFailed'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (busy) const LinearProgressIndicator(),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: s.line)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('stage-attach-post'),
                      onPressed: busy ? null : _pickPost,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: s.accent,
                        side: BorderSide(color: s.line),
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const AppIcon(LucideIcons.link, size: 17),
                      label: Text(tr(context, 'profile.travelAttachPost')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('stage-save'),
                        onPressed: busy ? null : _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: s.primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontFamily: kSovoFontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text(tr(context, 'profile.travelSaveStop')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
