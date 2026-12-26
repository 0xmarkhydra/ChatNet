import '../../../core/utils/post_extras.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../api.dart';
import '../../../localization.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/sovo_font.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../public_post_location.dart';
import 'journey_page.dart';
import 'journey_widgets.dart';
import 'trip_cover_art.dart';
import 'trip_cover_tint.dart';
import 'trip_route_map.dart';
import 'trip_story_recap.dart';
import 'journey_data.dart' show upcomingJourneyStages;

part 'travel_trip_access.dart';
part 'travel_trip_editor.dart';
part 'travel_trip_views.dart';

const _base = '/api/feed/travel';
String _id() {
  final random = Random.secure();
  final b = List<int>.generate(16, (_) => random.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final s = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

String _today() => DateTime.now().toIso8601String().substring(0, 10);
String _enc(Object? value) => Uri.encodeComponent(value.toString());

class TravelScreen extends StatelessWidget {
  const TravelScreen({
    super.key,
    required this.api,
    this.onOpenPost,
    this.onCheckIn,
    this.showInvitations = false,
  });
  final Api api;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onCheckIn;
  final bool showInvitations;
  @override
  Widget build(BuildContext context) {
    final name = _enc(api.user['username']);
    return JourneyPage(
      key: ValueKey((api.generation, name)),
      api: api,
      onOpenPost: onOpenPost,
      onCheckIn: onCheckIn,
      showInvitations: showInvitations,
      onOpenTrip: (context, trip, stageId) => _openTravelTrip(
        context,
        api,
        trip,
        onOpenPost,
        focusStageId: stageId,
      ),
      onCreateTrip: (context) => createTravelTrip(context, api),
      tripsSection: (revision, coverTripId, coverUrl) => _TravelList(
        key: ValueKey(('trips', revision)),
        api: api,
        kind: 'trips',
        path: '$_base/passports/$name/trips',
        writePath: '$_base/me/trips',
        onOpenPost: onOpenPost,
        coverTripId: coverTripId,
        coverUrl: coverUrl,
      ),
      section: (kind) {
        final path = kind == 'notes' ? 'journal' : kind;
        return _TravelList(
          key: ValueKey(kind),
          api: api,
          kind: kind,
          path: kind == 'invitations'
              ? '$_base/me/invitations'
              : '$_base/passports/$name/$path',
          writePath: '$_base/me/$path',
          onOpenPost: onOpenPost,
        );
      },
    );
  }
}

/// Opens a trip's detail page, scrolled to [focusStageId] when given. Used by
/// Travel Mode to jump straight to today's plan.
Future<void> openTravelTrip(
  BuildContext context,
  Api api,
  Json trip, {
  Object? focusStageId,
  Object? heroTag,
}) => _openTravelTrip(
  context,
  api,
  trip,
  null,
  focusStageId: focusStageId,
  heroTag: heroTag,
);

Future<void> _openTravelTrip(
  BuildContext context,
  Api api,
  Json row,
  ValueChanged<int>? onOpenPost, {
  Object? focusStageId,
  Object? heroTag,
}) async {
  final theme = Theme.of(context);
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => Theme(
        data: theme,
        child: _TripDetail(
          api: api,
          initial: row,
          onOpenPost: onOpenPost,
          focusStageId: focusStageId,
          heroTag: heroTag,
        ),
      ),
    ),
  );
}

/// Opens the trip form; true when a trip was saved.
Future<bool> createTravelTrip(BuildContext context, Api api) async {
  final epoch = api.generation;
  final accountKey = api.chatStateStorageKey;
  final name = _enc(api.user['username']);
  final draftKey = accountKey == null
      ? null
      : 'travel:$accountKey:$_base/passports/$name/trips:draft';
  final initial = <String, dynamic>{};
  if (draftKey != null) {
    try {
      final saved = await api.storage.read(key: draftKey);
      if (saved != null) initial.addAll(object(jsonDecode(saved)));
    } catch (_) {}
  }
  if (!context.mounted || api.generation != epoch) return false;
  final id = (initial['id'] ?? _id()).toString();
  initial['id'] = id;
  final theme = Theme.of(context);
  final result = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (editorContext) => Theme(
        data: theme,
        child: _TravelEditor(
          api: api,
          kind: 'trips',
          initial: initial,
          draftKey: draftKey,
          creatingTrip: true,
          save: (body) async {
            if (api.generation != epoch) return false;
            try {
              await api.request('PUT', '$_base/me/trips/${_enc(id)}', body);
              return api.generation == epoch;
            } catch (_) {
              if (editorContext.mounted && api.generation == epoch) {
                ScaffoldMessenger.of(editorContext).showSnackBar(
                  SnackBar(
                    content: Text(tr(editorContext, 'profile.tripWriteFailed')),
                  ),
                );
              }
              return false;
            }
          },
        ),
      ),
    ),
  );
  return result == true && api.generation == epoch;
}

class _TravelList extends StatefulWidget {
  const _TravelList({
    super.key,
    required this.api,
    required this.kind,
    required this.path,
    required this.writePath,
    this.onOpenPost,
    this.trip,
    this.focusStageId,
    this.coverTripId,
    this.coverUrl,
    this.onStagesLoaded,
    this.shared = false,
  });
  final Api api;
  final String kind, path, writePath;
  final ValueChanged<int>? onOpenPost;
  final Json? trip;
  final Object? focusStageId;
  final String? coverTripId, coverUrl;
  final ValueChanged<List<Json>>? onStagesLoaded;
  final bool shared;
  @override
  State<_TravelList> createState() => _TravelListState();
}

class _TravelListState extends State<_TravelList> {
  List<Json> rows = [];
  String? cursor;
  bool busy = true, failed = false, writing = false, offline = false;
  int revision = 0;
  _TripFilter? tripFilter;
  void filterTrips(_TripFilter value) => setState(() => tripFilter = value);
  final stageDayKeys = <String, GlobalKey>{};
  bool showPastStages = false;
  void _setStageState(VoidCallback update) => setState(update);
  late final int epoch = widget.api.generation;
  String? get _cacheKey => widget.api.chatStateStorageKey == null
      ? null
      : 'travel:${widget.api.chatStateStorageKey}:${widget.path}';
  bool get _cacheable =>
      !widget.shared && ['collections', 'items'].contains(widget.kind);
  bool get _current => mounted && widget.api.generation == epoch;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (more && (busy || cursor == null)) return;
    final rev = ++revision;
    setState(() {
      busy = true;
      failed = false;
      offline = false;
    });
    try {
      final data = await widget.api.request(
        'GET',
        widget.path + (more ? '?after=${_enc(cursor)}' : ''),
      );
      if (!_current || rev != revision) return;
      final list = widget.kind == 'recaps'
          ? (data as List).map((id) => <String, dynamic>{'id': id}).toList()
          : data is List
          ? objects(data)
          : objects(object(data)[widget.kind]);
      final next = data is Map ? data['nextCursor'] as String? : null;
      setState(() {
        rows = more ? [...rows, ...list] : list;
        cursor = next;
        busy = false;
      });
      widget.onStagesLoaded?.call(rows);
      final key = _cacheKey;
      if (_cacheable && key != null)
        try {
          await widget.api.storage.write(
            key: key,
            value: jsonEncode(rows.take(100).toList()),
          );
        } catch (_) {}
    } catch (error) {
      if (!_current || rev != revision) return;
      List<Json>? copy;
      final key = _cacheKey;
      // Never use cached shared data or fall back on permission denial.
      if (_cacheable &&
          key != null &&
          (error is! ApiError || error.status == null))
        try {
          final raw = await widget.api.storage.read(key: key);
          if (raw != null && raw.length < 256000)
            copy = objects(jsonDecode(raw));
        } catch (_) {}
      if (!_current || rev != revision) return;
      setState(() {
        if (!more) rows = copy ?? [];
        busy = false;
        failed = true;
        offline = copy != null;
      });
      widget.onStagesLoaded?.call(rows);
    }
  }

  Future<bool> _write(String method, String path, [Json? body]) async {
    if (writing || !_current) return false;
    setState(() => writing = true);
    try {
      await widget.api.request(method, path, body);
      if (!_current) return false;
      await _load();
      return true;
    } catch (_) {
      if (mounted && _current)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'profile.tripWriteFailed'))),
        );
      return false;
    } finally {
      if (_current) setState(() => writing = false);
    }
  }

  Future<void> _remove(
    String path, [
    String titleKey = 'profile.travelRemove',
  ]) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, titleKey)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, 'common.confirm')),
          ),
        ],
      ),
    );
    if (yes == true && _current) await _write('DELETE', path);
  }

  Future<void> _edit([Json? item]) async {
    final kind = widget.kind;
    final key = _cacheKey;
    final draftKey = key == null || widget.shared ? null : '$key:draft';
    Json? initial = item;
    if (initial == null && draftKey != null)
      try {
        final raw = await widget.api.storage.read(key: draftKey);
        if (raw != null) initial = object(jsonDecode(raw));
      } catch (_) {}
    if (!mounted || !_current) return;
    final draft = <String, dynamic>{...?initial};
    draft['id'] ??= _id();
    final editor = _TravelEditor(
      api: widget.api,
      kind: kind,
      initial: draft,
      trip: widget.trip,
      shared: widget.shared,
      draftKey: draftKey,
      save: (body) async {
        final id = _enc(draft['id']);
        return _write('PUT', '${widget.writePath}/$id', body);
      },
    );
    final ok = kind == 'stages' && !widget.shared
        ? await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            // The stage editor draws its own handle.
            showDragHandle: false,
            clipBehavior: Clip.antiAlias,
            backgroundColor: context.sovo.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            builder: (_) =>
                FractionallySizedBox(heightFactor: .92, child: editor),
          )
        : await Navigator.of(
            context,
          ).push<bool>(MaterialPageRoute(builder: (_) => editor));
    if (ok == true && _current) await _load();
  }

  void _open(Json row) {
    final id = _enc(row['id']);
    final name = _enc(widget.api.user['username']);
    if (widget.kind == 'collections') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: SkyAppBar(
              scene: SkyScene.explore,
              title: row['title'].toString(),
            ),
            body: _TravelList(
              api: widget.api,
              kind: 'items',
              path: '$_base/passports/$name/collections/$id/items',
              writePath: '$_base/me/collections/$id/items',
              onOpenPost: widget.onOpenPost,
            ),
          ),
        ),
      );
    } else if (widget.kind == 'trips') {
      _openListedTrip(row);
    } else if (widget.kind == 'invitations' && row['accepted'] == true) {
      final owner = _enc(row['owner']);
      final path = '$_base/shared/$owner/$id/stages';
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: SkyAppBar(
              scene: SkyScene.explore,
              title: row['title'].toString(),
            ),
            body: _TravelList(
              api: widget.api,
              kind: 'stages',
              path: path,
              writePath: path,
              shared: true,
              onOpenPost: widget.onOpenPost,
            ),
          ),
        ),
      );
    } else {
      final postId = widget.kind == 'recaps' ? row['id'] : row['postId'];
      if (postId is int) {
        widget.onOpenPost?.call(postId);
      }
    }
  }

  Future<void> _invite() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'profile.travelInvite')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr(ctx, 'profile.travelInviteHint')),
            TextField(
              controller: ctrl,
              maxLength: 64,
              decoration: InputDecoration(
                labelText: tr(ctx, 'profile.username'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(tr(ctx, 'profile.travelInvite')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty && _current)
      await _write('PUT', '${widget.writePath}/${_enc(name)}', {});
  }

  Future<void> _recap() async {
    final trip = widget.trip!;
    final cache = _cacheKey;
    final draftKey = cache == null ? null : '$cache:draft';
    Json initial = {
      'id': _id(),
      'content': '${trip['title']}\n${trip['destination']}',
    };
    if (draftKey != null) {
      try {
        final raw = await widget.api.storage.read(key: draftKey);
        if (raw != null) initial = object(jsonDecode(raw));
      } catch (_) {}
    }
    if (!mounted || !_current) return;
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _TravelEditor(
          api: widget.api,
          kind: 'recaps',
          initial: initial,
          trip: trip,
          draftKey: draftKey,
          save: (body) async {
            try {
              final result = await widget.api.publishTravelRecap(
                body,
                initial['id'].toString(),
              );
              return object(result)['id'] is int;
            } catch (_) {
              if (mounted && _current) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(tr(context, 'profile.tripWriteFailed')),
                  ),
                );
              }
              return false;
            }
          },
        ),
      ),
    );
    if (result == true && _current) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    if (kind == 'trips') return _buildTrips();
    if (kind == 'stages' && !widget.shared) return _buildStages();
    final editable = ['collections', 'notes', 'stages'].contains(kind);
    final add =
        !widget.shared &&
        [
          'trips',
          'collections',
          'notes',
          'stages',
          'items',
          'members',
          'recaps',
        ].contains(kind);
    return Column(
      children: [
        if (add)
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: writing
                  ? null
                  : kind == 'members'
                  ? _invite
                  : kind == 'recaps'
                  ? _recap
                  : () => _edit(),
              icon: const AppIcon(LucideIcons.plus),
              label: Text(
                tr(
                  context,
                  kind == 'members'
                      ? 'profile.travelInvite'
                      : kind == 'recaps'
                      ? 'profile.travelPublishRecap'
                      : kind == 'collections'
                      ? 'profile.travelCreateCollection'
                      : kind == 'trips'
                      ? 'profile.addTrip'
                      : kind == 'stages'
                      ? 'profile.travelAddStage'
                      : 'profile.travelWrite',
                ),
              ),
            ),
          ),
        if (offline) Text(tr(context, 'profile.travelOffline')),
        if (failed)
          TextButton(
            onPressed: busy ? null : () => _load(),
            child: Text(tr(context, 'common.retry')),
          ),
        if (busy) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                if (rows.isEmpty && !busy && !failed)
                  Center(child: Text(tr(context, 'profile.travelNoResults'))),
                for (final row in [
                  if (widget.focusStageId != null)
                    ...rows.where((row) => row['id'] == widget.focusStageId),
                  ...rows.where(
                    (row) =>
                        widget.focusStageId == null ||
                        row['id'] != widget.focusStageId,
                  ),
                ])
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              ((kind == 'stages' &&
                                          (row['placeName'] ?? '')
                                              .toString()
                                              .trim()
                                              .isNotEmpty)
                                      ? row['placeName']
                                      : row['title'] ??
                                            row['note'] ??
                                            row['placeName'] ??
                                            row['username'] ??
                                            row['id'])
                                  .toString(),
                            ),
                            subtitle: Text(
                              [
                                    row['day'],
                                    row['destination'],
                                    row['startDate'],
                                    row['endDate'],
                                    row['owner'],
                                    if (kind == 'stages' &&
                                        (row['placeName'] ?? '')
                                            .toString()
                                            .trim()
                                            .isNotEmpty)
                                      row['note'],
                                  ]
                                  .whereType<String>()
                                  .where((s) => s.trim().isNotEmpty)
                                  .join(' · '),
                            ),
                            onTap: () => _open(row),
                          ),
                          if (row['photos'] is List)
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final a in objects(row['photos']))
                                  if (a['url'] is String)
                                    Image.network(
                                      a['url'],
                                      width: 80,
                                      height: 80,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const AppIcon(LucideIcons.imageOff),
                                    ),
                              ],
                            ),
                          if (row['postId'] is int)
                            TextButton(
                              onPressed: () =>
                                  widget.onOpenPost?.call(row['postId'] as int),
                              child: Text(
                                tr(context, 'profile.travelOpenPost'),
                              ),
                            ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              if (editable)
                                TextButton(
                                  onPressed: writing ? null : () => _edit(row),
                                  child: Text(tr(context, 'common.edit')),
                                ),
                              if (!widget.shared &&
                                  [
                                    'trips',
                                    'collections',
                                    'notes',
                                    'stages',
                                    'items',
                                    'members',
                                  ].contains(kind))
                                TextButton(
                                  onPressed: writing
                                      ? null
                                      : () => _remove(
                                          '${widget.writePath}/${_enc(kind == 'members' ? row['username'] : row['id'])}',
                                          switch (kind) {
                                            'members' => 'profile.travelRevoke',
                                            'trips' =>
                                              'profile.travelTripDelete',
                                            'stages' =>
                                              'profile.travelStopDelete',
                                            'collections' =>
                                              'profile.travelCollectionDelete',
                                            'items' =>
                                              'profile.travelItemDelete',
                                            _ => 'profile.travelRemove',
                                          },
                                        ),
                                  child: Text(
                                    tr(context, switch (kind) {
                                      'members' => 'profile.travelRevoke',
                                      'trips' => 'profile.travelTripDelete',
                                      'stages' => 'profile.travelStopDelete',
                                      'collections' =>
                                        'profile.travelCollectionDelete',
                                      'items' => 'profile.travelItemDelete',
                                      _ => 'profile.travelRemove',
                                    }),
                                  ),
                                ),
                              if (kind == 'invitations' &&
                                  row['accepted'] != true)
                                FilledButton(
                                  onPressed: writing
                                      ? null
                                      : () => _write(
                                          'PUT',
                                          '${widget.writePath}/${_enc(row['owner'])}/${_enc(row['id'])}',
                                          {},
                                        ),
                                  child: Text(
                                    tr(context, 'profile.travelAccept'),
                                  ),
                                ),
                              if (kind == 'invitations')
                                TextButton(
                                  onPressed: writing
                                      ? null
                                      : () => _remove(
                                          '${widget.writePath}/${_enc(row['owner'])}/${_enc(row['id'])}',
                                        ),
                                  child: Text(
                                    tr(context, 'profile.travelDecline'),
                                  ),
                                ),
                              if (kind == 'members')
                                Text(
                                  tr(
                                    context,
                                    row['accepted'] == true
                                        ? 'profile.travelAccepted'
                                        : 'profile.travelPending',
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (cursor != null && !offline)
                  OutlinedButton(
                    onPressed: busy ? null : () => _load(more: true),
                    child: Text(tr(context, 'profile.travelViewAll')),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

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
