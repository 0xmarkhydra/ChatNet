import 'dart:convert';

import 'package:geolocator/geolocator.dart';

import '../../../api.dart';

typedef GeoPoint = ({double latitude, double longitude});

/// Countries in the emergency catalogue of the server.
const emergencyCountries = ['VN', 'JP', 'KR', 'TH', 'SG', 'AU', 'US'];

const maxTrustedContacts = 3;

/// The device position, or null when it is off, denied or too slow.
Future<GeoPoint?> devicePoint() async {
  try {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final value = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 10),
      ),
    );
    if (!value.latitude.isFinite || !value.longitude.isFinite) return null;
    return (latitude: value.latitude, longitude: value.longitude);
  } catch (_) {
    return null;
  }
}

/// Server access for emergency numbers, trusted contacts and safety alerts.
class SafetyRecords {
  const SafetyRecords(this.api);

  final Api api;

  static const _location = '/api/chat/trusted-location';

  /// Emergency numbers matter most without a network, so keep the last copy.
  Future<List<Json>> emergency(String country) async {
    final key = 'travel:emergency:$country';
    try {
      final data = object(
        await api.request('GET', '/api/feed/travel/emergency/$country'),
      );
      final contacts = objects(data['contacts']);
      try {
        await api.storage.write(key: key, value: jsonEncode(contacts));
      } catch (_) {
        // The numbers still show; only the offline copy is missing.
      }
      return contacts;
    } catch (_) {
      final saved = await api.storage.read(key: key);
      if (saved == null) rethrow;
      return objects(jsonDecode(saved));
    }
  }

  Future<({List<Json> outgoing, List<Json> incoming})> contacts() async {
    final data = object(
      await api.request('GET', '/api/users/trusted-contacts'),
    );
    return (
      outgoing: objects(data['outgoing']),
      incoming: objects(data['incoming']),
    );
  }

  Future<List<Json>> friends() async =>
      objects(await api.request('GET', '/api/friends'));

  Json _permissions(bool safety, bool location) => {
    'receiveSafety': safety,
    'receiveEmergencyLocation': location,
  };

  Future<void> invite(
    Object id, {
    required bool safety,
    required bool location,
  }) => api.request(
    'PUT',
    '/api/users/$id/trusted-contact',
    _permissions(safety, location),
  );

  Future<void> accept(Json invitation) => api.request(
    'POST',
    '/api/users/${invitation['ownerId']}/trusted-contact/accept',
    {
      ..._permissions(
        invitation['requestedSafety'] == true,
        invitation['requestedLocation'] == true,
      ),
      'version': invitation['version'],
    },
  );

  /// Declines an invitation or stops being someone's trusted contact.
  Future<void> decline(Json invitation) => api.request(
    'POST',
    '/api/users/${invitation['ownerId']}/trusted-contact/decline',
  );

  Future<void> remove(Json contact) => api.request(
    'DELETE',
    '/api/users/${contact['contactId']}/trusted-contact',
  );

  Future<Json> sharing() async => object(await api.request('GET', _location));

  Future<Json> startSharing(GeoPoint point) async => object(
    await api.request('POST', _location, {
      'latitude': point.latitude,
      'longitude': point.longitude,
      'durationMinutes': 120,
    }),
  );

  Future<void> updateSharing(GeoPoint point) => api.request('PUT', _location, {
    'latitude': point.latitude,
    'longitude': point.longitude,
  });

  Future<void> stopSharing() => api.request('DELETE', _location);

  Future<Json> locationOf(Object ownerId) async =>
      object(await api.request('GET', '$_location/$ownerId'));

  /// [body] must stay the same on a retry: the server matches it by clientId.
  Future<Json> sendAlert(Json body) async =>
      object(await api.request('POST', '/api/chat/safety-alerts', body));

  Future<Json> alert(Object id) async =>
      object(await api.request('GET', '/api/chat/safety-alerts/$id'));
}
