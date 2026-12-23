part of 'travel_screen.dart';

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
    final s = context.sovo;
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
        : const JourneyIconTile(LucideIcons.images);
    if (tripCoverChecking) return const LinearProgressIndicator();
    return Material(
      color: s.surface2,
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
    final s = context.sovo;
    final title = tr(
      context,
      widget.creatingTrip
          ? 'profile.travelCreateTrip'
          : 'profile.travelTripEdit',
    );
    return Scaffold(
      backgroundColor: s.bg,
      appBar: AppBar(
        backgroundColor: s.surface,
        title: Text(title, style: _tripText(context, 21, FontWeight.w700)),
      ),
      body: Form(
        key: _tripFormKey,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            _tripCoverField(),
            ColoredBox(
              color: s.surface,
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
              color: s.surface,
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
                                FontWeight.w800,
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
                      icon: const Icon(Icons.close),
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
                style: _tripText(sheet, 17, FontWeight.w800),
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
                      style: _tripText(context, 18, FontWeight.w800),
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
