part of 'travel_screen.dart';

class _TravelEditor extends StatefulWidget {
  const _TravelEditor({
    required this.api,
    required this.kind,
    required this.initial,
    required this.save,
    this.trip,
    this.shared = false,
    this.draftKey,
    this.creatingTrip = false,
  });
  final Api api;
  final String kind;
  final Json initial;
  final Future<bool> Function(Json) save;
  final Json? trip;
  final bool shared;
  final String? draftKey;
  final bool creatingTrip;
  @override
  State<_TravelEditor> createState() => _TravelEditorState();
}

class _TravelEditorState extends State<_TravelEditor> {
  late Json draft = {...widget.initial};
  final _tripFormKey = GlobalKey<FormState>();
  List<String> tripPresets = const [];
  bool tripCoverUpload = false, tripCoverChecking = false;
  Uint8List? tripCoverBytes;
  void _updateTripState(VoidCallback update) => setState(update);
  bool busy = false, failed = false, submitted = false;
  List<Json> places = [], posts = [];
  final placeSearch = TextEditingController();
  String placeQuery = '';
  late final int epoch = widget.api.generation;
  bool get current => mounted && epoch == widget.api.generation;

  @override
  void dispose() {
    placeSearch.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.kind == 'trips') {
      _checkTripCover();
      draft['startDate'] ??= _today();
      draft['endDate'] ??= _today();
    }
    if (['notes', 'stages'].contains(widget.kind)) {
      final range = _tripDays(widget.trip);
      final today = _utcToday();
      draft['day'] ??= range.contains(today)
          ? today
          : widget.trip?['startDate'] ?? _today();
    }
    if (widget.kind == 'recaps') {
      draft['visibility'] ??= 'private';
      submitted = draft['submittedBody'] is Map;
    }
    if (['items', 'stages', 'recaps'].contains(widget.kind)) _choices();
  }

  Future<void> _choices() async {
    try {
      final p = objects(
        await widget.api.request('GET', '/api/feed/places?limit=80'),
      );
      final s = widget.shared || widget.kind == 'recaps'
          ? <Json>[]
          : objects(
              await widget.api.request(
                'GET',
                '/api/posts?scope=saved&limit=50&comments=preview',
              ),
            );
      if (current)
        setState(() {
          places = p;
          posts = s;
        });
    } catch (_) {
      if (current) setState(() => failed = true);
    }
  }

  void change(String key, Object? value) {
    setState(() => draft[key] = value);
    _persist();
  }

  Future<void> _persist() async {
    final key = widget.draftKey;
    if (key == null || !current) return;
    try {
      await widget.api.storage.write(
        key: key,
        value: jsonEncode({
          ...draft,
          if (draft['photos'] is List)
            'photos': objects(
              draft['photos'],
            ).map((a) => {...a}..remove('url')).toList(),
        }),
      );
    } catch (_) {
      if (current) setState(() => failed = true);
    }
  }

  Future<void> _photos() async {
    setState(() => busy = true);
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      final previous = objects(draft['photos']);
      for (final file in files.take(max(0, 4 - previous.length))) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        final mime =
            lookupMimeType(file.name, headerBytes: bytes) ?? 'image/jpeg';
        if (!mime.startsWith('image/')) continue;
        final a = await widget.api.upload('feed', file.name, mime, bytes);
        if (!current) return;
        previous.add({...a}..remove('url'));
      }
      if (current) {
        setState(() => draft['photos'] = previous);
        await _persist();
      }
    } catch (_) {
      if (current) setState(() => failed = true);
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Widget field(
    String name,
    String label, {
    int maxLength = 120,
    int lines = 1,
  }) => TextFormField(
    initialValue: draft[name]?.toString() ?? '',
    maxLength: maxLength,
    maxLines: lines,
    enabled: !busy && !submitted,
    decoration: InputDecoration(labelText: tr(context, label)),
    onChanged: (v) => change(name, v),
  );
  Widget day(String name, String label) => TextFormField(
    initialValue: draft[name]?.toString() ?? _today(),
    enabled: !busy,
    decoration: InputDecoration(
      labelText: tr(context, label),
      hintText: 'YYYY-MM-DD',
    ),
    onChanged: (v) => change(name, v),
  );
  Widget choice(String name, String label, List<Json> values, String textKey) =>
      DropdownButtonFormField<String>(
        initialValue:
            values.any((v) => v['id'].toString() == draft[name]?.toString())
            ? draft[name].toString()
            : '',
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(context, label)),
        items: [
          DropdownMenuItem(value: '', child: Text(tr(context, label))),
          for (final v in values)
            DropdownMenuItem(
              value: v['id'].toString(),
              child: Text(
                (v[textKey] ?? v['id']).toString(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: busy || submitted
            ? null
            : (v) {
                setState(() {
                  draft[name] = v == null || v.isEmpty
                      ? null
                      : name == 'postId'
                      ? int.tryParse(v)
                      : v;
                  if (widget.kind == 'items' && draft[name] != null)
                    draft[name == 'postId' ? 'placeId' : 'postId'] = null;
                });
                _persist();
              },
      );
  Future<void> _save() async {
    if (busy) return;
    if (widget.kind == 'trips' &&
        !(_tripFormKey.currentState?.validate() ?? false)) {
      return;
    }
    if (widget.kind == 'trips' &&
        widget.creatingTrip &&
        tripPresets.isNotEmpty &&
        !tripPresets.contains(draft['coverPreset']) &&
        !(tripCoverUpload && draft['coverImage'] is Json)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'profile.travelTripCoverRequired'))),
      );
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final kind = widget.kind;
      Json body;
      if (kind == 'trips') {
        body = {
          for (final k in [
            'id',
            'title',
            'destination',
            'startDate',
            'endDate',
          ])
            k: k == 'title' || k == 'destination'
                ? (draft[k] ?? '').toString().trim()
                : draft[k],
          'shared': draft['shared'] == true,
          'current': draft['current'] == true,
          'lookingForCompanion': draft['lookingForCompanion'] == true,
          if (tripPresets.contains(draft['coverPreset']))
            'coverPreset': draft['coverPreset'],
          if (tripCoverUpload && draft['coverImage'] is Json)
            'coverImage': draft['coverImage'],
          if (tripPresets.isNotEmpty && draft['clearCover'] == true)
            'clearCover': true,
        };
      } else if (kind == 'collections') {
        body = {
          'id': draft['id'],
          'title': draft['title'],
          'shared': draft['shared'] == true,
        };
      } else if (kind == 'notes') {
        body = {
          'id': draft['id'],
          'day': draft['day'],
          'note': draft['note'],
          'shared': draft['shared'] == true,
        };
      } else if (kind == 'items') {
        body = {
          'id': draft['id'],
          'placeId': draft['placeId'],
          'postId': draft['postId'],
        };
      } else if (kind == 'stages') {
        body = {
          'day': draft['day'],
          'note': draft['note'] ?? '',
          'placeId': draft['placeId'],
          'version': draft['version'] ?? 0,
          if (!widget.shared) 'postId': draft['postId'],
          if (!widget.shared)
            'photos': objects(draft['photos'])
                .map(
                  (a) => {
                    for (final k in [
                      'storageRef',
                      'name',
                      'sizeBytes',
                      'contentType',
                      'kind',
                    ])
                      k: a[k],
                  },
                )
                .toList(),
        };
      } else {
        if (submitted) {
          body = object(draft['submittedBody']);
        } else {
          final visibility = draft['visibility'] ?? 'private';
          final location = visibility == 'public'
              ? await capturePublicPostLocation()
              : null;
          if (!current) return;
          body = {
            'travelTripId': widget.trip!['id'],
            'content': draft['content'],
            'visibility': visibility,
            'background': '',
            'attachments': [],
            if (visibility == 'public') 'placeId': draft['placeId'] ?? '',
            if (location != null) 'publishLocation': location,
          };
          setState(() {
            submitted = true;
            draft['submittedBody'] = body;
          });
        }
        await _persist();
      }
      if (await widget.save(body)) {
        if (widget.draftKey != null)
          await widget.api.storage.delete(key: widget.draftKey!);
        if (mounted && current) Navigator.pop(context, true);
      } else if (current)
        setState(() => failed = true);
    } catch (_) {
      if (current) setState(() => failed = true);
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    if (kind == 'trips') return _buildTripEditor();
    if (kind == 'stages' && !widget.shared) return _buildStageEditor();
    return Scaffold(
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(
          context,
          kind == 'recaps' ? 'profile.travelRecap' : 'common.edit',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (kind == 'collections') field('title', 'profile.travelTitle'),
          if (['notes', 'stages'].contains(kind)) ...[
            day('day', 'profile.previewDay'),
            field('note', 'profile.travelNotes', maxLength: 2000, lines: 4),
          ],
          if (['trips', 'collections', 'notes'].contains(kind))
            SwitchListTile(
              title: Text(
                tr(
                  context,
                  kind == 'notes'
                      ? 'profile.travelShareNote'
                      : kind == 'collections'
                      ? 'profile.travelShareCollection'
                      : 'profile.tripShared',
                ),
              ),
              value: draft['shared'] == true,
              onChanged: busy ? null : (v) => change('shared', v),
            ),
          if (kind == 'recaps') ...[
            Text(tr(context, 'profile.travelRecapHint')),
            field('content', 'profile.travelRecap', maxLength: 5000, lines: 5),
            DropdownButtonFormField<String>(
              initialValue: draft['visibility'] as String,
              items: [
                DropdownMenuItem(
                  value: 'private',
                  child: Text(tr(context, 'profile.passportPrivate')),
                ),
                DropdownMenuItem(
                  value: 'friends',
                  child: Text(tr(context, 'contacts.friends')),
                ),
                DropdownMenuItem(
                  value: 'public',
                  child: Text(tr(context, 'profile.travelSharedCollection')),
                ),
              ],
              onChanged: busy || submitted
                  ? null
                  : (v) => change('visibility', v),
            ),
            if (draft['visibility'] == 'public')
              Text(tr(context, 'profile.travelRecapLocation')),
          ],
          if (['items', 'stages'].contains(kind) ||
              (kind == 'recaps' && draft['visibility'] == 'public'))
            choice('placeId', 'profile.travelSelectPlace', places, 'name'),
          if (!widget.shared && ['items', 'stages'].contains(kind))
            choice('postId', 'profile.travelSelectPost', posts, 'content'),
          if (kind == 'stages' && !widget.shared) ...[
            OutlinedButton(
              onPressed: busy || objects(draft['photos']).length >= 4
                  ? null
                  : _photos,
              child: Text(tr(context, 'profile.travelStagePhotos')),
            ),
            for (final a in objects(draft['photos']))
              ListTile(
                title: Text(a['name'].toString()),
                trailing: IconButton(
                  icon: const AppIcon(LucideIcons.x),
                  onPressed: busy
                      ? null
                      : () => change(
                          'photos',
                          objects(draft['photos'])
                              .where((v) => v['storageRef'] != a['storageRef'])
                              .toList(),
                        ),
                ),
              ),
          ],
          if (failed)
            Text(
              tr(
                context,
                submitted
                    ? 'profile.travelRecapRetry'
                    : 'profile.tripWriteFailed',
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (busy) const LinearProgressIndicator(),
          FilledButton(
            onPressed: busy ? null : _save,
            child: Text(
              tr(
                context,
                kind == 'recaps' ? 'profile.travelPublishRecap' : 'common.save',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
