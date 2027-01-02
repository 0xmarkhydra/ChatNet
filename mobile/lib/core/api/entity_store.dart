typedef EntityRow = Map<String, dynamic>;

void _check(bool ok) {
  if (!ok) throw const FormatException('Invalid entity response');
}

EntityRow _record(Object? value) {
  if (value is EntityRow) return value;
  throw const FormatException('Invalid entity object');
}

int _number(Object? value) {
  if (value is int && value > 0 && value <= 9007199254740991) return value;
  throw const FormatException('Invalid entity number');
}

List<int> _ids(Object? value) {
  if (value is! List) throw const FormatException('Invalid entity list');
  final ids = value.map(_number).toList();
  _check(ids.toSet().length == ids.length);
  return ids;
}

String _name(String name) {
  _check(RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(name));
  return name;
}

// Unversioned viewer snapshots must not overwrite live entities.
List<dynamic> readSnapshot(Object? value, String kind, String list) {
  if (value is List) return value;
  final data = _record(value);
  final rows = _record(_record(data['object'])[kind]);
  final order = _ids(_record(data['has'])['$kind:$list']);
  _check(rows.length == order.length);
  return order.map((id) {
    final row = _record(rows['$id']);
    _check(row['id'] == id);
    return row;
  }).toList();
}

class EntityStore {
  var _rows = <String, EntityRow>{};
  var _deleted = <String, int>{};
  var _lists = <String, List<int>>{};
  var _revisions = <String, int>{};
  final _generations = <String, int>{};
  final _listeners = <void Function()>{};
  bool _closed = false;

  EntityRow? get(String kind, int id) => _rows['$kind:$id'];
  List<EntityRow?> getMany(String kind, Iterable<int> ids) =>
      ids.map((id) => get(kind, id)).toList();
  List<int>? getList(String key) => _lists[key];
  int? getRevision(String key) => _revisions[key];
  bool get isClosed => _closed;
  int beginList(String key) {
    _check(!_closed);
    return _generations.update(key, (value) => value + 1, ifAbsent: () => 1);
  }

  bool applyListResponse(String key, int generation, Object? value) {
    if (_closed || _generations[key] != generation) return false;
    applyResponse(value);
    return true;
  }

  void Function() watch(void Function() notify) {
    _check(!_closed);
    _listeners.add(notify);
    return () => _listeners.remove(notify);
  }

  void dispose() {
    _closed = true;
    _rows.clear();
    _deleted.clear();
    _lists.clear();
    _revisions.clear();
    _generations.clear();
    _listeners.clear();
  }

  void applyResponse(Object? value) {
    _check(!_closed);
    final data = _record(value);
    _check(
      !data.containsKey('schema') || data['schema'] == 'chatnet.entities.v1',
    );
    _check(
      !data.containsKey('error') &&
          ['has', 'object', 'changes', 'removed'].any(data.containsKey),
    );
    var rows = _rows, deleted = _deleted, lists = _lists;
    var revisions = _revisions;
    final stale = <String>{};
    // Copy on first write so late validation cannot mutate live state.
    Map<String, EntityRow> writeRows() =>
        identical(rows, _rows) ? (rows = {...rows}) : rows;
    Map<String, int> writeDeleted() =>
        identical(deleted, _deleted) ? (deleted = {...deleted}) : deleted;
    Map<String, List<int>> writeLists() =>
        identical(lists, _lists) ? (lists = {...lists}) : lists;
    Map<String, int> writeRevisions() => identical(revisions, _revisions)
        ? (revisions = {...revisions})
        : revisions;
    final incomingRevisions = _record(
      _record(data['meta'] ?? <String, dynamic>{})['revisions'] ??
          <String, dynamic>{},
    );
    for (final item in incomingRevisions.entries) {
      final revision = item.value;
      _check(revision is int && revision >= 0 && revision <= 9007199254740991);
      final value = revision as int;
      if (value < (revisions[item.key] ?? 0)) {
        stale.add(item.key);
      } else if (_record(data['has'] ?? <String, dynamic>{})
              .containsKey(item.key) ||
          (_record(data['changes'] ?? <String, dynamic>{})
                  .containsKey(item.key) &&
              lists.containsKey(item.key))) {
        // An unknown list cannot apply a delta or advance its revision.
        writeRevisions()[item.key] = value;
      }
    }
    EntityRow section(String key) =>
        data.containsKey(key) ? _record(data[key]) : {};
    for (final group in section('object').entries) {
      for (final item in _record(group.value).entries) {
        final row = _record(item.value);
        final id = _number(row['id']), version = _number(row['version']);
        _check(item.key == '$id');
        final ref = '${_name(group.key)}:$id';
        if (version <= (rows[ref]?['version'] ?? deleted[ref] ?? 0)) continue;
        if (deleted.containsKey(ref)) writeDeleted().remove(ref);
        writeRows()[ref] = Map.unmodifiable(row);
      }
    }
    final has = section('has');
    for (final item in has.entries) {
      final next = _ids(item.value);
      if (!stale.contains(item.key)) {
        writeLists()[item.key] = List.unmodifiable(next);
      }
    }
    final changes = section('changes');
    for (final item in changes.entries) {
      final delta = _record(item.value);
      _check(delta.length == 1 && !has.containsKey(item.key));
      final op = delta.keys.single;
      _check(['append', 'prepend', 'remove'].contains(op));
      final incoming = _ids(delta.values.single).toSet();
      final current = lists[item.key];
      if (current == null || stale.contains(item.key) || incoming.isEmpty) {
        continue;
      }
      writeLists()[item.key] = List.unmodifiable(switch (op) {
        'remove' => current.where((id) => !incoming.contains(id)),
        'append' => {...current, ...incoming},
        _ => {...incoming, ...current},
      });
    }
    var acceptedRemoval = false;
    final removed = section('removed');
    for (final group in removed.entries) {
      final items = group.value;
      if (items is! List) throw const FormatException('Invalid deletions');
      for (final item in items) {
        final row = _record(item);
        final id = _number(row['id']), version = _number(row['version']);
        final ref = '${_name(group.key)}:$id';
        if (version <= (deleted[ref] ?? rows[ref]?['version'] ?? 0)) continue;
        acceptedRemoval = true;
        if (rows.containsKey(ref)) writeRows().remove(ref);
        writeDeleted()[ref] = version;
      }
    }
    // Only a changed membership or an accepted tombstone can invalidate lists.
    if (!identical(lists, _lists) || acceptedRemoval) {
      for (final item in lists.entries) {
        final kind = _name(item.key.split(':').first);
        _check(item.key.length > kind.length + 1);
        List<int>? kept;
        final list = item.value;
        for (var i = 0; i < list.length; i++) {
          final id = list[i], ref = '$kind:$id';
          if (deleted.isNotEmpty && deleted.containsKey(ref)) {
            kept ??= list.sublist(0, i);
          } else {
            _check(rows.containsKey(ref));
            kept?.add(id);
          }
        }
        if (kept != null) writeLists()[item.key] = List.unmodifiable(kept);
      }
    }
    _rows = rows;
    _deleted = deleted;
    _lists = lists;
    _revisions = revisions;
    for (final notify in _listeners.toList()) {
      notify();
    }
  }
}

enum EntityAction { getList, get, getMany, create, update, remove, sync }

class EntityClient {
  EntityClient(this.store, this._request);

  final EntityStore store;
  final Future<Object?> Function(EntityAction, EntityRow) _request;

  Future<Object?> remote(EntityAction action, EntityRow input) async {
    _check(!store._closed);
    final response = await _request(action, input);
    store.applyResponse(response);
    return response;
  }

  Future<Object?> getList(EntityRow query) =>
      remote(EntityAction.getList, query);
  Future<Object?> get(int id) => remote(EntityAction.get, {'id': _number(id)});
  Future<Object?> getMany(List<int> ids) =>
      remote(EntityAction.getMany, {'ids': _ids(ids)});
  Future<Object?> create(EntityRow data) =>
      remote(EntityAction.create, {'data': data});
  Future<Object?> update(int id, EntityRow data) =>
      remote(EntityAction.update, {'id': _number(id), 'data': data});
  Future<Object?> remove(int id) =>
      remote(EntityAction.remove, {'id': _number(id)});
  Future<Object?> sync(String cursor) =>
      remote(EntityAction.sync, {'cursor': cursor});
}
