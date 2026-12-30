part of 'travel_screen.dart';

/// Trip access for the other features. The editors, request bodies and drafts
/// stay in this library so there is one way to write a trip.
class TravelTrips {
  TravelTrips(this.api) : _epoch = api.generation;

  final Api api;
  final int _epoch;

  /// Random id for a record that the app creates.
  static String newId() => _id();

  bool get _current => api.generation == _epoch;
  String get _mine => '$_base/passports/${_enc(api.user['username'])}';
  String _stages(Json trip) => '$_base/me/trips/${_enc(trip['id'])}/stages';

  Future<List<Json>> trips() => _all('$_mine/trips', 'trips');
  Future<List<Json>> stages(Json trip) => _all(_stages(trip), 'stages');
  Future<List<Json>> notes() => _all('$_mine/journal', 'notes');

  Future<List<Json>> _all(String path, String key) async {
    final rows = <Json>[];
    final seen = <String>{};
    String? cursor;
    do {
      final page = object(
        await api.request(
          'GET',
          cursor == null ? path : '$path?after=${_enc(cursor)}',
        ),
      );
      rows.addAll(objects(page[key]));
      cursor = page['nextCursor'] as String?;
    } while (cursor != null && cursor.isNotEmpty && seen.add(cursor));
    return rows;
  }

  Future<bool> create(BuildContext context) => createTravelTrip(context, api);

  Future<void> openAll(BuildContext context) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            backgroundColor: context.sovo.bg,
            appBar: SkyAppBar(
              scene: SkyScene.explore,
              title: tr(context, 'profile.travelTrips'),
            ),
            body: _TravelList(
              api: api,
              kind: 'trips',
              path: '$_mine/trips',
              writePath: '$_base/me/trips',
            ),
          ),
        ),
      );

  /// Returns true when the caller must reload: saved, or changed elsewhere.
  Future<bool> editStage(BuildContext context, Json trip, Json stage) =>
      _edit(context, 'stages', _stages(trip), stage, trip);

  Future<bool> editNote(BuildContext context, Json trip, Json note) =>
      _edit(context, 'notes', '$_base/me/journal', note, trip);

  Future<void> deleteStage(Json trip, Json stage) =>
      api.request('DELETE', '${_stages(trip)}/${_enc(stage['id'])}');

  Future<bool> _edit(
    BuildContext context,
    String kind,
    String path,
    Json item,
    Json trip,
  ) async {
    final account = api.chatStateStorageKey;
    final draftKey = item['id'] != null || account == null
        ? null
        : 'travel:$account:$path:draft';
    final initial = <String, dynamic>{};
    if (draftKey != null) {
      try {
        final saved = await api.storage.read(key: draftKey);
        if (saved != null) initial.addAll(object(jsonDecode(saved)));
      } catch (_) {}
    }
    if (!context.mounted || !_current) return false;
    initial.addAll(item);
    initial['id'] ??= _id();
    var conflict = false;
    final editor = _TravelEditor(
      api: api,
      kind: kind,
      initial: initial,
      trip: trip,
      draftKey: draftKey,
      save: (body) async {
        if (!_current) return false;
        try {
          // Notes carry their version in the query, stages in the body.
          final version = kind == 'notes' && item['updatedAt'] != null
              ? '?version=${_enc(item['updatedAt'])}'
              : '';
          await api.request(
            'PUT',
            '$path/${_enc(initial['id'])}$version',
            body,
          );
          return _current;
        } on ApiError catch (error) {
          conflict = error.status == 409;
          return false;
        }
      },
    );
    final saved = kind == 'stages'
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
    if (saved != true && conflict && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'travelHub.conflict'))),
      );
    }
    return _current && (saved == true || conflict);
  }
}
