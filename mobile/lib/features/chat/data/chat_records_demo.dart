import '../../../api.dart';
import '../../../demo.dart';

/// Demo answers for the routes in `chat_records.dart`.
class ChatRecordsDemo {
  ChatRecordsDemo(this.api);

  final DemoApi api;
  final _translation = <int, Json>{};

  /// Saved messages live beside the demo rooms under an id no room has.
  static const _savedRoom = 0;

  List<Json> get _saved => api.messages.putIfAbsent(_savedRoom, () {
    final note = api.user['demoNote'];
    return [if (note is String) _savedRow(note, 'note')];
  });

  Json _savedRow(String text, String kind, {Object? source}) => {
    'id': ++api.serial,
    'conversationId': _savedRoom,
    'senderId': api.user['id'],
    'text': text,
    'savedKind': kind,
    'savedSourceId': ?source,
    'createdAt': DateTime.now().toIso8601String(),
  };

  /// Null when the path belongs to another part of the demo.
  ({Object? value})? handle(String method, Uri uri, Json data) {
    final parts = uri.pathSegments;
    if (parts.length < 3 || parts[1] != 'conversations') return null;
    if (parts[2] == 'saved') return _savedRoute(method, parts);
    final id = int.tryParse(parts[2]);
    if (id == null || parts.length < 4) return null;
    if (id == _savedRoom && parts[3] == 'messages') {
      if (method == 'POST') {
        final row = _savedRow('${data['text']}', 'note');
        _saved.add(row);
        return (value: row);
      }
      final kind = uri.queryParameters['kind'];
      return (
        value: [
          for (final row in _saved.reversed)
            if (row['deleted'] != true &&
                (kind == null || row['savedKind'] == kind))
              {...row},
        ],
      );
    }
    final room = api.rooms.where((item) => item['id'] == id).firstOrNull;
    if (room == null) return null;
    switch (parts.skip(3).toList()) {
      case ['archive']:
        room['archived'] = method == 'PUT';
        return (value: {'conversationId': id, 'archived': room['archived']});
      case ['report']:
        return (value: {'ok': true});
      case ['members', final member, 'nickname']:
        for (final row in api.groupMembers[id] ?? const <Json>[]) {
          if ('${row['id']}' == member) row['nickname'] = data['nickname'];
        }
        return (value: null);
      case ['translation-settings']:
        if (method == 'PUT') _translation[id] = {...data};
        return (
          value: {
            'mode': 'account',
            'targetLanguage': null,
            ...?_translation[id],
          },
        );
      default:
        return null;
    }
  }

  ({Object? value})? _savedRoute(String method, List<String> parts) {
    switch (parts.skip(3).toList()) {
      case []:
        return (value: {'id': _savedRoom, 'type': 'saved'});
      case ['source', final id]:
        final source = api.messages.values
            .expand((rows) => rows)
            .where((row) => '${row['id']}' == id)
            .firstOrNull;
        if (source == null) throw const ApiError('message not found', 404);
        final files = objects(source['attachments']);
        final row = _savedRow(
          '${source['text'] ?? ''}',
          files.isEmpty ? 'note' : 'file',
          source: source['id'],
        )..['attachments'] = files;
        _saved.add(row);
        return (value: row);
      case ['messages', final id, 'source']:
        final source = _saved
            .where((row) => '${row['id']}' == id)
            .firstOrNull?['savedSourceId'];
        for (final entry in api.messages.entries) {
          if (entry.key != _savedRoom &&
              entry.value.any((row) => row['id'] == source)) {
            return (value: {'conversationId': entry.key, 'messageId': source});
          }
        }
        throw const ApiError('message not found', 404);
      default:
        return null;
    }
  }
}
