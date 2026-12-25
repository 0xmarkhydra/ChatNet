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
                  trailing: const AppIcon(LucideIcons.chevronRight),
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
      appBar: SkyAppBar(scene: SkyScene.explore, title: title),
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
