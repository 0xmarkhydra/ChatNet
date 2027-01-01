import '../../../api.dart';
import '../../../core/api/entity_store.dart';
import '../../../models/models.dart';

const _list = 'contact:all';
const _presenceTtlMs = 60000;
typedef _Presence = ({bool online, int? offlineSince, int expiresAt});

/// Keeps Contacts in the session store. Presence is short-lived and separate.
class LiveContactsRepository {
  LiveContactsRepository(this.api, this.store, {DateTime Function()? now})
    : _generation = api.generation,
      _now = now ?? DateTime.now;

  final Api api;
  final EntityStore store;
  final int _generation;
  final DateTime Function() _now;
  final _presence = <int, _Presence>{};
  int _pendingRevision = 0;
  Future<bool>? _flight;

  bool get isCurrent => api.generation == _generation && !store.isClosed;
  bool get hasSnapshot => isCurrent && store.getRevision(_list) != null;

  _Presence? _presenceFor(int id, int now) {
    final value = _presence[id];
    if (value != null && value.expiresAt <= now) {
      _presence.remove(id);
      return null;
    }
    return value;
  }

  ({bool online, int? offlineSince}) presenceFor(int id) {
    final value = isCurrent
        ? _presenceFor(id, _now().millisecondsSinceEpoch)
        : null;
    return (online: value?.online == true, offlineSince: value?.offlineSince);
  }

  void expirePresence() {
    final now = _now().millisecondsSinceEpoch;
    _presence.removeWhere((_, value) => value.expiresAt <= now);
  }

  // The caller supplies the existing, already-filtered directory projection.
  void renewPresence(Map<int, ({bool online, int? offlineSince})> values) {
    if (!hasSnapshot) return;
    final expiresAt = _now().millisecondsSinceEpoch + _presenceTtlMs;
    for (final entry in values.entries) {
      if (entry.key <= 0 || entry.key > 9007199254740991) continue;
      final since = entry.value.offlineSince;
      _presence[entry.key] = (
        online: entry.value.online,
        offlineSince: since != null && since >= 0 && since <= 9007199254740991
            ? since
            : null,
        expiresAt: expiresAt,
      );
    }
  }

  Duration? get timeUntilPresenceExpiry {
    final expiresAt = nextPresenceExpiry;
    if (expiresAt == null) return null;
    final remaining = expiresAt - _now().millisecondsSinceEpoch;
    return Duration(milliseconds: remaining > 0 ? remaining : 0);
  }

  int? get nextPresenceExpiry {
    int? next;
    for (final value in _presence.values) {
      if (next == null || value.expiresAt < next) next = value.expiresAt;
    }
    return next;
  }

  bool _apply(Json data, [int? generation]) {
    if (!isCurrent) return false;
    final revision = (data['meta'] as Json?)?['revisions']?[_list];
    if (data['schema'] != 'chatnet.entities.v1' ||
        revision is! int ||
        revision < 0 ||
        revision < (store.getRevision(_list) ?? 0)) {
      return false;
    }
    if (generation == null) {
      store.applyResponse(data);
    } else if (!store.applyListResponse(_list, generation, data)) {
      return false;
    }
    final removed = (data['removed'] as Json?)?['contact'];
    if (removed is List) {
      for (final item in removed) {
        if (item is Json) _presence.remove(item['id']);
      }
    }
    final state = data['state'];
    if (state is Json) {
      final now = _now().millisecondsSinceEpoch;
      for (final entry in state.entries) {
        if (!entry.key.startsWith('presence:')) continue;
        final id = int.tryParse(entry.key.substring('presence:'.length));
        final value = entry.value;
        if (id == null ||
            id <= 0 ||
            id > 9007199254740991 ||
            value is! Json ||
            value['online'] is! bool) {
          continue;
        }
        // Older pilot payloads without an expiry get a bounded compatibility TTL.
        final rawExpiry = value['expiresAt'];
        final advertised = !value.containsKey('expiresAt')
            ? now + _presenceTtlMs
            : rawExpiry is String
            ? DateTime.tryParse(rawExpiry)?.millisecondsSinceEpoch
            : null;
        if (advertised == null) continue;
        final expiresAt = advertised < now + _presenceTtlMs
            ? advertised
            : now + _presenceTtlMs;
        if (expiresAt <= now) {
          _presence.remove(id);
        } else {
          final since = value['offlineSince'];
          _presence[id] = (
            online: value['online'] as bool,
            offlineSince:
                since is int && since >= 0 && since <= 9007199254740991
                ? since
                : null,
            expiresAt: expiresAt,
          );
        }
      }
    }
    return true;
  }

  bool receive(Json event) {
    final revision = event['revision'];
    final current = store.getRevision(_list);
    if (!isCurrent || revision is! int || revision < 0) return false;
    if (revision > _pendingRevision) _pendingRevision = revision;
    if (current == null) return false;
    if (revision <= current) return true;
    if (event['type'] != 'contacts.changed' ||
        revision != current + 1 ||
        event['entities'] is! Json) {
      return false;
    }
    final entities = event['entities'] as Json;
    if ((entities['meta'] as Json?)?['revisions']?[_list] != revision) {
      return false;
    }
    try {
      return _apply(entities);
    } on FormatException {
      return false;
    }
  }

  Future<bool> sync() {
    if (_flight != null) return _flight!;
    final future = _sync();
    _flight = future;
    return future.whenComplete(() {
      if (identical(_flight, future)) _flight = null;
    });
  }

  Future<Json?> _page(String query) async {
    try {
      final value = object(
        await api.request('GET', '/api/v1/entities/contacts?sync=1&$query'),
      );
      final meta = value['meta'];
      if (value['schema'] != 'chatnet.entities.v1' ||
          meta is! Json ||
          meta['revisions'] is! Json ||
          (meta['revisions'] as Json)[_list] is! int) {
        throw const FormatException('Invalid contacts response');
      }
      return value;
    } on ApiError catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  Future<bool> _snapshot(int generation) async {
    var page = await _page('limit=100');
    // Stop obsolete snapshots before reading another page or applying data.
    if (page == null || !isCurrent) return false;
    final meta = page['meta'] as Json;
    final revision = (meta['revisions'] as Json)[_list];
    final combined = <String, dynamic>{
      'schema': 'chatnet.entities.v1',
      'object': <String, dynamic>{
        'user': <String, dynamic>{},
        'contact': <String, dynamic>{},
      },
      'has': <String, dynamic>{_list: <int>[]},
      'state': <String, dynamic>{},
      'meta': meta,
    };
    final cursors = <String>{};
    while (true) {
      final pageMeta = page!['meta'] as Json;
      if ((pageMeta['revisions'] as Json)[_list] != revision) {
        throw const ApiError('Contacts changed', 400);
      }
      final first = cursors.isEmpty;
      final has = page['has'] as Json?, changes = page['changes'] as Json?;
      final change = changes?[_list];
      final ids = first
          ? (has?[_list])
          : (change is Json ? change['append'] : null);
      if (ids is! List ||
          (first
              ? changes?.containsKey(_list) == true
              : has?.containsKey(_list) == true ||
                    change is! Json ||
                    change.length != 1)) {
        throw const FormatException('Invalid contacts page');
      }
      ((combined['has'] as Json)[_list] as List<int>).addAll(ids.cast<int>());
      final objects = page['object'] as Json;
      for (final kind in ['user', 'contact']) {
        ((combined['object'] as Json)[kind] as Json).addAll(
          objects[kind] as Json,
        );
      }
      if (page['state'] is Json) {
        (combined['state'] as Json).addAll(page['state'] as Json);
      }
      if (pageMeta['hasMore'] != true) break;
      final cursor = pageMeta['nextCursor'];
      if (cursor is! String || !cursors.add(cursor)) {
        throw const FormatException('Invalid contacts cursor');
      }
      page = await _page(
        'limit=100&cursor=${Uri.encodeQueryComponent(cursor)}',
      );
      if (page == null || !isCurrent) return false;
    }
    final next = ((combined['has'] as Json)[_list] as List<int>).toSet();
    final removed = (store.getList(_list) ?? const <int>[])
        .where((id) => !next.contains(id))
        .map((id) => {'id': id, 'version': (revision as int) + 1})
        .toList();
    if (removed.isNotEmpty) combined['removed'] = {'contact': removed};
    return _apply(combined, generation);
  }

  Future<bool> _sync() async {
    if (!isCurrent || api.isDemo) return false;
    final generation = store.beginList(_list);
    final revision = store.getRevision(_list);
    try {
      if (revision == null) {
        if (!await _snapshot(generation)) return false;
      } else {
        final delta = await _page('since=$revision');
        if (delta == null) return false;
        if (!_apply(delta, generation) &&
            (store.getRevision(_list) ?? -1) <
                (delta['meta']['revisions'][_list] as int)) {
          return false;
        }
      }
    } on ApiError catch (error) {
      if (error.status != 400 || !isCurrent) rethrow;
      if (!await _snapshot(generation)) return false;
    }
    // One catch-up per newly observed target. If a newer event arrives while
    // that read is pending, catch up again only if the store is still behind.
    // An unchanged/stagnant response cannot create an automatic retry loop.
    var requestedRevision = -1;
    while (isCurrent) {
      final current = store.getRevision(_list);
      final target = _pendingRevision;
      if (current == null || target <= current || target <= requestedRevision) {
        break;
      }
      requestedRevision = target;
      final delta = await _page('since=$current');
      if (delta == null || !isCurrent) break;
      _apply(delta, generation);
    }
    return isCurrent;
  }

  ({List<FriendConnection> friends, Map<int, Json> metadata}) project() {
    final friends = <FriendConnection>[];
    final metadata = <int, Json>{};
    final now = _now().millisecondsSinceEpoch;
    for (final id in store.getList(_list) ?? const <int>[]) {
      final user = store.get('user', id), contact = store.get('contact', id);
      if (user == null || contact == null) {
        throw const FormatException('Missing contact');
      }
      final presence = _presenceFor(id, now);
      friends.add(
        FriendConnection.fromJson({
          ...user,
          'status': 'accepted',
          'online': presence?.online == true,
          'offlineSince': presence?.offlineSince,
          'updatedAt': contact['updatedAt'],
          'favorite': contact['favorite'],
        }),
      );
      metadata[id] = {...contact};
    }
    return (friends: friends, metadata: metadata);
  }
}
