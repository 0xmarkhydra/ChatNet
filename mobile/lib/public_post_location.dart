import 'core/utils/post_extras.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core/theme/sovo_colors.dart';
import 'localization.dart';

class PublicPostLocationPermissionDenied implements Exception {
  const PublicPostLocationPermissionDenied();

  @override
  String toString() => 'Bạn cần cấp quyền vị trí để đăng bài công khai.';
}

Future<Map<String, dynamic>> capturePublicPostLocation() async {
  if (!kIsWeb) {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const PublicPostLocationPermissionDenied();
    }
  }
  final completer = Completer<Map<String, dynamic>>();
  Position? best;
  StreamSubscription<Position>? subscription;
  Timer? deadline;
  Timer? improvement;
  void finish([Object? error]) {
    if (completer.isCompleted) return;
    deadline?.cancel();
    improvement?.cancel();
    unawaited(subscription?.cancel());
    final position = best;
    if (error != null) {
      completer.completeError(error);
    } else if (position == null) {
      completer.completeError(
        Exception(
          'Không xác định được vị trí. Hãy bật dịch vụ vị trí, Wi-Fi hoặc dữ liệu di động và thử lại.',
        ),
      );
    } else {
      completer.complete({
        'latitude': position.latitude,
        'longitude': position.longitude,
        'accuracy': position.accuracy,
        'capturedAt': position.timestamp.toUtc().toIso8601String(),
      });
    }
  }

  void accept(Position position) {
    if (completer.isCompleted) return;
    final age = DateTime.now().difference(position.timestamp);
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180 ||
        !position.accuracy.isFinite ||
        position.accuracy <= 0 ||
        position.accuracy > 20040000 ||
        position.isMocked ||
        age > const Duration(minutes: 2) ||
        age < const Duration(seconds: -15)) {
      return;
    }
    if (best == null || position.accuracy < best!.accuracy) best = position;
    if (best!.accuracy <= 10) {
      finish();
    } else {
      improvement ??= Timer(const Duration(seconds: 5), finish);
    }
  }

  void handleError(Object error) {
    if (error is PermissionDeniedException) {
      finish(const PublicPostLocationPermissionDenied());
    }
  }

  deadline = Timer(const Duration(seconds: 20), finish);
  try {
    subscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best),
    ).listen(accept, onError: handleError);
  } catch (error) {
    handleError(error);
  }
  if (!completer.isCompleted) {
    unawaited(() async {
      try {
        accept(
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 20),
            ),
          ),
        );
      } catch (error) {
        handleError(error);
      }
    }());
  }
  return resolvePublishPlace(await completer.future);
}

String locationPlaceName(Map<dynamic, dynamic> data, num accuracy) {
  final keys = accuracy > 50000
      ? ['principalSubdivision', 'countryName']
      : accuracy > 10000
      ? ['city', 'principalSubdivision', 'countryName']
      : ['locality', 'city', 'principalSubdivision', 'countryName'];
  final names = <String>{};
  for (final key in keys) {
    final value = data[key];
    if (value is String && value.trim().isNotEmpty) names.add(value.trim());
  }
  return String.fromCharCodes(names.take(2).join(', ').runes.take(160));
}

Future<Map<String, dynamic>> resolvePublishPlace(
  Map<String, dynamic> location,
) async {
  final client = http.Client();
  try {
    final response = await client
        .get(
          Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
            'latitude': location['latitude'].toString(),
            'longitude': location['longitude'].toString(),
            'localityLanguage': 'vi',
          }),
        )
        .timeout(const Duration(milliseconds: 3500));
    if (response.statusCode != 200) return location;
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map) return location;
    final name = locationPlaceName(data, location['accuracy'] as num);
    return name.isEmpty ? location : {...location, 'placeName': name};
  } catch (_) {
    return location;
  } finally {
    client.close();
  }
}

class MapCheckIn {
  const MapCheckIn(this.name, this.latitude, this.longitude);
  final String name;
  final double latitude, longitude;
}

final _pinSuffix = RegExp(r' \[map:(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)\]$');
MapCheckIn? parseMapCheckIn(String value) {
  final match = _pinSuffix.firstMatch(value);
  if (match == null) return null;
  final lat = double.tryParse(match.group(1)!),
      lon = double.tryParse(match.group(2)!);
  if (lat == null ||
      lon == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      lat.abs() > 90 ||
      lon.abs() > 180) {
    return null;
  }
  final name = value.substring(0, match.start).trim();
  return MapCheckIn(name.isEmpty ? 'Vị trí đã chọn' : name, lat, lon);
}

String formatMapCheckIn(MapCheckIn pin) {
  if (!pin.latitude.isFinite ||
      !pin.longitude.isFinite ||
      pin.latitude.abs() > 90 ||
      pin.longitude.abs() > 180) {
    return '';
  }
  final name = String.fromCharCodes(
    pin.name.replaceAll(RegExp(r'[\r\n]+'), ' ').trim().runes.take(120),
  );
  return '${name.isEmpty ? 'Vị trí đã chọn' : name} [map:${pin.latitude.toStringAsFixed(6)},${pin.longitude.toStringAsFixed(6)}]';
}

String checkInDisplayName(String value) =>
    parseMapCheckIn(value)?.name ?? value;
String checkInMapQuery(String value) {
  final pin = parseMapCheckIn(value);
  return pin == null ? value : '${pin.latitude},${pin.longitude}';
}

String namedPostCheckIn(Map<String, dynamic> post) {
  return PostExtras.parse(post['content']?.toString() ?? '').location;
}

String postContentWithoutLocation(Map<String, dynamic> post) {
  final content = post['content']?.toString() ?? '';
  final extras = PostExtras.parse(content);
  // Preserve an explicitly entered extra check-in on a GPS-tagged public post.
  if (extras.location.isNotEmpty &&
      post['visibility'] == 'public' &&
      post['publishLocation'] is Map) {
    return [
      '📍 ${checkInDisplayName(extras.location)}',
      if (extras.caption.isNotEmpty) extras.caption,
    ].join('\n');
  }
  return extras.caption;
}

class PublicPostLocationLink extends StatelessWidget {
  const PublicPostLocationLink({
    super.key,
    required this.post,
    this.checkInOnly = false,
  });
  final Map<String, dynamic> post;

  /// Shows the typed check-in even when the post also has a GPS location.
  final bool checkInOnly;

  @override
  Widget build(BuildContext context) {
    final location = post['publishLocation'];
    String label, query, tooltip;
    if (checkInOnly || post['visibility'] != 'public' || location is! Map) {
      final value = namedPostCheckIn(post);
      label = checkInDisplayName(value);
      if (label.isEmpty) return const SizedBox.shrink();
      query = checkInMapQuery(value);
      tooltip = parseMapCheckIn(value) == null
          ? 'Mở bản đồ theo tên địa điểm'
          : 'Mở vị trí đã ghim trên bản đồ';
    } else {
      final latitude = location['latitude'];
      final longitude = location['longitude'];
      final accuracy = location['accuracy'];
      if (latitude is! num ||
          longitude is! num ||
          accuracy is! num ||
          !latitude.isFinite ||
          !longitude.isFinite ||
          !accuracy.isFinite) {
        return const SizedBox.shrink();
      }
      final name = location['placeName'];
      label = name is String && name.trim().isNotEmpty
          ? name.trim()
          : '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';
      query = '$latitude,$longitude';
      tooltip = 'Sai số ±${accuracy.ceil()} m · Mở bản đồ';
    }

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: AppIcon(
              LucideIcons.mapPin,
              size: 14,
              color: context.sovo.text2,
            ),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Tooltip(
              message: '$label · $tooltip',
              child: Semantics(
                link: true,
                child: Material(
                  color: context.sovo.surface2,
                  borderRadius: BorderRadius.circular(6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    key: ValueKey(
                      checkInOnly
                          ? 'post-check-in-link'
                          : 'post-location-name-link',
                    ),
                    onTap: () => launchUrl(
                      Uri.https('www.google.com', '/maps/search/', {
                        'api': '1',
                        'query': query,
                      }),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        checkInOnly
                            ? '${tr(context, 'feed.checkInShort')} · $label'
                            : label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.sovo.text2,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
