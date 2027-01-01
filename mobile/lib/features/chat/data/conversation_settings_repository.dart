import '../../../api.dart';

class ConversationSettingsRepository {
  const ConversationSettingsRepository(this.api);

  final Api api;

  Future<void> setPinned(int id, bool pinned) async {
    await api.request(pinned ? 'PUT' : 'DELETE', '/api/conversations/$id/pin');
  }

  Future<Json> notifications(int id) async => object(
    await api.request('GET', '/api/conversations/$id/notification-settings'),
  );

  Future<Json> setNotifications(
    int id, {
    required bool messages,
    required bool mentions,
    int? muteMinutes,
  }) async => object(
    await api.request('PUT', '/api/conversations/$id/notification-settings', {
      'messageNotifications': messages,
      'mentionNotifications': mentions,
      'muteMinutes': ?muteMinutes,
    }),
  );
}
