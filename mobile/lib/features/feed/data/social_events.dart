import '../../../api.dart';

/// Server access for one social event and its group chat.
class SocialEvents {
  const SocialEvents(this.api);

  final Api api;

  Future<Json> event(int id) async =>
      object(await api.request('GET', '/api/feed/events/$id'));

  Future<void> rsvp(int id, String status) =>
      api.request('POST', '/api/feed/events/$id/rsvp', {'status': status});

  /// The chat room, or null when the viewer is not a member of it.
  Future<Json?> room(int id) async {
    for (final row in objects(await api.request('GET', '/api/conversations'))) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  /// Joins the group chat. Null while an admin still has to approve it.
  Future<int?> joinGroup(int eventId) async {
    final result = object(
      await api.request('POST', '/api/group-invites/event/$eventId/join'),
    );
    if (result['status'] != 'member') return null;
    return (result['conversationId'] as num).toInt();
  }
}

/// Moves the viewer's response, and the counts with it, to [status].
void applyEventRsvp(Json event, String status) {
  void add(String key, int delta) =>
      event[key] = ((event[key] as num?)?.toInt() ?? 0) + delta;
  const counts = {'going': 'goingCount', 'interested': 'interestedCount'};
  if (counts[event['myRsvp']] case final key?) add(key, -1);
  if (counts[status] case final key?) add(key, 1);
  event['myRsvp'] = status;
}

/// Message key for a response that the server did not save.
String eventRsvpErrorKey(Object error) =>
    error is ApiError &&
        error.status == 409 &&
        error.message == 'event already started'
    ? 'events.rsvpStarted'
    : 'events.rsvpFailed';
