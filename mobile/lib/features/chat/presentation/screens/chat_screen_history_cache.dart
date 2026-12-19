part of '../../../../chat_screen.dart';

/// Short-lived caches for recent message history and group topic lists.
mixin _ChatHistoryCache on _ChatScreenBase {
  // Bounded, session/room/channel/language-scoped history, revalidated on open.
  @override
  final recentHistory = <String, ({DateTime at, List<Json> rows})>{};

  @override
  int historyCacheRevision = 0;

  @override
  String _historyKey(Json room, int channel, String language) =>
      '${widget.api.generation}:${widget.api.user['id']}:${room['id']}:$channel:$language';

  @override
  void _rememberHistory(
    Json room,
    int channel,
    String language,
    List<Json> rows,
  ) {
    final key = _historyKey(room, channel, language);
    recentHistory.remove(key);
    recentHistory[key] = (
      at: DateTime.now(),
      rows: rows.reversed
          .take(200)
          .toList()
          .reversed
          .map((row) => Map<String, dynamic>.from(row))
          .toList(),
    );
    while (recentHistory.length > 10) {
      recentHistory.remove(recentHistory.keys.first);
    }
  }

  @override
  List<Json>? _warmHistory(Json room, int channel) {
    if (room['blockedByMe'] == true ||
        room['blockedByOther'] == true ||
        ((room['unreadCount'] as num?)?.toInt() ?? 0) > 0) {
      return null;
    }
    final key = _historyKey(room, channel, targetLanguage);
    final cached = recentHistory.remove(key);
    if (cached == null ||
        DateTime.now().difference(cached.at) > const Duration(seconds: 30)) {
      return null;
    }
    recentHistory[key] = cached;
    return cached.rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  final channelWarm = <String, ({DateTime at, List<Json> rows})>{};

  final channelRequests = <String, Future<List<Json>>>{};

  int channelCacheRevision = 0;

  String _channelKey(dynamic roomId) =>
      '${widget.api.generation}:${widget.api.user['id']}:$roomId';

  @override
  void _invalidateChannelWarm() {
    channelCacheRevision++;
    channelWarm.clear();
    channelRequests.clear();
  }

  @override
  List<Json>? _takeWarmChannels(dynamic roomId) {
    final value = channelWarm.remove(_channelKey(roomId));
    if (value == null ||
        DateTime.now().difference(value.at) > const Duration(seconds: 3)) {
      return null;
    }
    return value.rows;
  }

  @override
  Future<List<Json>> _requestChannels(
    dynamic roomId, {
    bool warm = false,
  }) async {
    final key = _channelKey(roomId);
    final pending = channelRequests[key];
    if (pending != null) return pending;
    final revision = channelCacheRevision;
    final future = widget.api
        .request('GET', '/api/conversations/$roomId/channels')
        .then(objects);
    channelRequests[key] = future;
    try {
      final rows = await future;
      if (mounted &&
          warm &&
          revision == channelCacheRevision &&
          key == _channelKey(roomId) &&
          pickerGroup?['id'] != roomId) {
        channelWarm[key] = (at: DateTime.now(), rows: rows);
        while (channelWarm.length > 4) {
          channelWarm.remove(channelWarm.keys.first);
        }
      }
      return rows;
    } finally {
      if (identical(channelRequests[key], future)) channelRequests.remove(key);
    }
  }

  @override
  Future<void> _warmRecentGroup() async {
    if (active != null ||
        pickerGroup != null ||
        channelRequests.isNotEmpty ||
        channelWarm.isNotEmpty) {
      return;
    }
    final group = conversations
        .where((room) => room['type'] == 'group' && room['hasTopics'] == true)
        .firstOrNull;
    if (group == null) return;
    try {
      await _requestChannels(group['id'], warm: true);
    } catch (_) {
      /* best effort */
    }
  }
}
