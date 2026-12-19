part of '../../../../chat_screen.dart';

/// Friend status of the open direct conversation and its friend actions.
mixin _ChatFriendship on _ChatScreenBase {
  @override
  Json? friendConnection;

  Future<List<dynamic>>? _friendSnapshot;

  int? _friendSnapshotEpoch;

  int _friendSnapshotRevision = 0;

  @override
  void _invalidateFriendSnapshot() {
    _friendSnapshot = null;
    _friendSnapshotRevision++;
  }

  @override
  bool friendLoading = false;

  bool friendActionBusy = false;

  @override
  String friendError = '';

  @override
  Future<void> _refreshFriendConnection(Json conversation) async {
    final otherId = (conversation['otherUserId'] as num?)?.toInt();
    if (conversation['type'] != 'direct' || otherId == null) return;
    final api = widget.api;
    final epoch = api.generation;
    if (_friendSnapshotEpoch != epoch) {
      _invalidateFriendSnapshot();
      _friendSnapshotEpoch = epoch;
    }
    // Both endpoints return account-wide lists; share even in-flight reads.
    final snapshot = _friendSnapshot ??= Future.wait<dynamic>([
      api.request('GET', '/api/friends'),
      api.request('GET', '/api/friends/requests'),
    ]);
    final revision = _friendSnapshotRevision;
    bool current() =>
        mounted &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        revision == _friendSnapshotRevision &&
        active?['id'] == conversation['id'];
    try {
      final values = await snapshot;
      final accepted = objects(
        values[0],
      ).where((item) => item['id'] == otherId).firstOrNull;
      final pending = objects(
        values[1],
      ).where((item) => item['id'] == otherId).firstOrNull;
      if (!current() || !identical(snapshot, _friendSnapshot)) return;
      setState(() {
        friendConnection = accepted ?? pending;
        friendLoading = false;
        friendError = '';
      });
    } catch (_) {
      if (identical(snapshot, _friendSnapshot)) _friendSnapshot = null;
      if (!current()) return;
      setState(() {
        friendLoading = false;
        friendError = 'Chưa tải được trạng thái kết bạn.';
      });
    }
  }

  String get _friendRelationship {
    if (friendConnection?['status'] == 'accepted') return 'accepted';
    if (friendConnection?['direction'] == 'incoming') return 'incoming';
    if (friendConnection?['direction'] == 'outgoing') return 'outgoing';
    return 'none';
  }

  Future<void> _friendAction({bool decline = false}) async {
    final room = active;
    final otherId = (room?['otherUserId'] as num?)?.toInt();
    if (room == null || otherId == null || friendActionBusy) return;
    final relationship = _friendRelationship;
    final api = widget.api;
    final epoch = api.generation;
    bool current() =>
        mounted && identical(api, widget.api) && api.generation == epoch;
    setState(() => friendActionBusy = true);
    try {
      if (decline || relationship == 'outgoing') {
        await widget.api.request(
          'DELETE',
          '/api/friends/$otherId?direction=$relationship',
        );
      } else if (relationship == 'incoming') {
        await widget.api.request('POST', '/api/friends/$otherId/accept');
      } else {
        await widget.api.request('POST', '/api/friends/$otherId');
      }
    } catch (value) {
      if (current()) _show(value.toString());
    } finally {
      if (current()) {
        _invalidateFriendSnapshot();
        if (active?['type'] == 'direct') {
          await _refreshFriendConnection(active!);
        }
        if (current()) setState(() => friendActionBusy = false);
      }
    }
  }
}
