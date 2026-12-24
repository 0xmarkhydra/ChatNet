import 'dart:convert';

import '../../../api.dart';
import '../../../data/chat_local_state.dart';

/// Messages whose content the server keeps apart from the text.
const structuredMessageKinds = {
  'contact_card',
  'trip_card',
  'location',
  'live_location',
};

bool isStructuredMessage(Json message) =>
    structuredMessageKinds.contains(message['kind']);

/// Server access for the tools around a conversation: saved messages, archive,
/// nicknames, translation, reports and the cards sent from the "+" menu.
class ChatRecords {
  const ChatRecords(this.api);

  final Api api;

  static const _rooms = '/api/conversations';

  // Archive ----------------------------------------------------------------

  Future<List<Json>> archived({int limit = 100}) async =>
      objects(await api.request('GET', '$_rooms?archived=true&limit=$limit'));

  Future<void> setArchived(Object roomId, bool archived) =>
      api.request(archived ? 'PUT' : 'DELETE', '$_rooms/$roomId/archive');

  Future<Json?> conversation(int roomId) async =>
      objects(await api.request('GET', '$_rooms?id=$roomId')).firstOrNull;

  // Groups and reports -----------------------------------------------------

  Future<List<Json>> members(Object roomId) async =>
      objects(await api.request('GET', '$_rooms/$roomId/members'));

  Future<void> setNickname(Object roomId, Object userId, String nickname) =>
      api.request('PUT', '$_rooms/$roomId/members/$userId/nickname', {
        'nickname': nickname,
      });

  Future<void> reportGroup(Object roomId, String reason, String details) =>
      api.request('POST', '$_rooms/$roomId/report', {
        'reason': reason,
        'details': details,
      });

  /// The message report has one text field, at most 500 characters.
  Future<void> reportMessage(Object messageId, String reason, String details) {
    final text = details.isEmpty ? reason : '$reason: $details';
    return api.request('POST', '/api/messages/$messageId/report', {
      'reason': String.fromCharCodes(text.runes.take(500)),
    });
  }

  // Translation ------------------------------------------------------------

  Future<Json> translation(Object roomId) async =>
      object(await api.request('GET', '$_rooms/$roomId/translation-settings'));

  Future<Json> saveTranslation(
    Object roomId, {
    required String mode,
    String? target,
  }) async => object(
    await api.request('PUT', '$_rooms/$roomId/translation-settings', {
      'mode': mode,
      'targetLanguage': target,
    }),
  );

  // Shared content ---------------------------------------------------------

  Future<Json> sharedStats(Object roomId, int channelId) async {
    // The server wants a zone name. Whole hours have one; the sign is reversed.
    final offset = DateTime.now().timeZoneOffset;
    final hours = offset.inHours;
    final zone = offset.inMinutes % 60 != 0 || hours == 0
        ? 'UTC'
        : 'Etc/GMT${hours > 0 ? '-' : '+'}${hours.abs()}';
    return object(
      await api.request(
        'GET',
        '$_rooms/$roomId/shared/stats?channelId=$channelId&timeZone=${Uri.encodeQueryComponent(zone)}',
      ),
    );
  }

  // Saved messages ---------------------------------------------------------

  Future<Json> savedRoom() async =>
      object(await api.request('GET', '$_rooms/saved'));

  Future<List<Json>> savedMessages(
    Object roomId, {
    String kind = '',
    Object? before,
  }) async => objects(
    await api.request(
      'GET',
      '$_rooms/$roomId/messages?limit=50${kind.isEmpty ? '' : '&kind=$kind'}${before == null ? '' : '&before=$before'}',
    ),
  );

  Future<void> addNote(Object roomId, String text, String clientId) =>
      api.request('POST', '$_rooms/$roomId/messages', {
        'text': text,
        'clientId': clientId,
      });

  Future<void> deleteMessage(Object messageId) =>
      api.request('DELETE', '/api/messages/$messageId');

  Future<void> saveMessage(Object messageId) =>
      api.request('POST', '$_rooms/saved/source/$messageId', {});

  /// Where a saved copy came from, or null when it is no longer reachable.
  Future<Json?> savedSource(Object savedId) async {
    try {
      return object(
        await api.request('GET', '$_rooms/saved/messages/$savedId/source'),
      );
    } on ApiError catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  /// Moves notes that older versions kept only on this device to the server.
  /// The server takes 4000 bytes per note, so a longer one arrives in numbered
  /// parts, the first part on top of the list.
  Future<void> importDeviceNotes() async {
    if (api.isDemo) return;
    final key = 'sovo.saved.${api.user['id']}';
    final raw = await api.storage.read(key: key);
    if (raw == null) return;
    final notes = List<String>.from(jsonDecode(raw) as List);
    final sent = <Json>[];
    // The newest note is first on the device, so send them from the end.
    for (final (index, note) in notes.reversed.indexed) {
      final text = note.trim();
      if (text.isEmpty) continue;
      final parts = _noteParts(text);
      for (var part = parts.length; part > 0; part--) {
        // The server skips an id it already has, so a retry adds no copies.
        final id = 'device-$index-${_digest(text)}';
        sent.add({
          'id': parts.length == 1 ? id : '$id-$part',
          'text': parts.length == 1
              ? text
              : '($part/${parts.length}) ${parts[part - 1]}',
          'kind': 'note',
        });
      }
    }
    // A request may hold 512 KB, and escaping can double the size of a note.
    for (var start = 0; start < sent.length; start += 50) {
      await api.request('POST', '$_rooms/saved/import', {
        'items': sent.skip(start).take(50).toList(),
      });
    }
    await api.storage.delete(key: key);
  }

  /// Splits at a space where possible, and never inside a character.
  static List<String> _noteParts(String text) {
    if (utf8.encode(text).length <= 4000) return [text];
    // Leaves room for the part number.
    const limit = 3950;
    final parts = <String>[], runes = text.runes.toList();
    var start = 0;
    while (start < runes.length) {
      var end = start, size = 0, space = start;
      while (end < runes.length) {
        final char = String.fromCharCode(runes[end]);
        size += utf8.encode(char).length;
        if (size > limit) break;
        end++;
        if (char.trim().isEmpty) space = end;
      }
      if (end < runes.length && space > start) end = space;
      final part = String.fromCharCodes(runes, start, end).trim();
      if (part.isNotEmpty) parts.add(part);
      start = end;
    }
    return parts;
  }

  static String _digest(String text) => utf8
      .encode(text)
      .fold(0, (hash, byte) => (hash * 31 + byte) & 0xffffffff)
      .toRadixString(16);

  // Cards ------------------------------------------------------------------

  Future<Json> sendContact(int roomId, String username) async {
    final friend = objects(
      await api.request('GET', '/api/friends'),
    ).where((row) => row['username'] == username).firstOrNull;
    if (friend == null) throw const ApiError('contact unavailable', 404);
    return _card(roomId, 'contact-cards', {'userId': friend['id']});
  }

  Future<Json> sendTrip(int roomId, Json trip) => _card(roomId, 'trip-cards', {
    'ownerId': trip['ownerId'] ?? api.user['id'],
    'tripId': trip['id'],
  });

  /// [minutes] is 0 for one position, or 15, 60 or 480 to keep sharing.
  Future<Json> sendLocation(
    int roomId,
    double latitude,
    double longitude, {
    int minutes = 0,
  }) => _card(roomId, 'locations', {
    'kind': minutes == 0 ? 'location' : 'live_location',
    'latitude': latitude,
    'longitude': longitude,
    'durationMinutes': minutes,
  });

  Future<Json> _card(int roomId, String kind, Json body) async => object(
    await api.request('POST', '$_rooms/$roomId/$kind', {
      ...body,
      'clientId': ChatLocalState.clientId(),
    }),
  );

  Future<Json> card(Json message) async {
    final path = switch (message['kind']) {
      'contact_card' => 'contact-card',
      'trip_card' => 'trip-card',
      _ => 'location',
    };
    return object(
      await api.request('GET', '/api/messages/${message['id']}/$path'),
    );
  }

  Future<void> updateLocation(int id, double latitude, double longitude) =>
      api.request('PUT', '/api/messages/$id/location', {
        'latitude': latitude,
        'longitude': longitude,
      });

  Future<void> stopLocation(int id) =>
      api.request('DELETE', '/api/messages/$id/location');
}
