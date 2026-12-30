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
part 'travel_trip_stage_views.dart';
part 'travel_trip_detail.dart';
part 'travel_stage_editor.dart';
part 'travel_editor.dart';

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
