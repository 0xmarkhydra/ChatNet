import '../../../api.dart';
import '../../../public_post_location.dart';

const travelRoot = '/api/feed/travel';

List<Json> checkIns(List<Json> posts) => posts
    .where(
      (p) =>
          (p['repostKind'] ?? '') == '' &&
          p['originalPost'] == null &&
          p['communityId'] == null &&
          namedPostCheckIn(p).isNotEmpty,
    )
    .toList();

String placeName(Json post) => checkInDisplayName(namedPostCheckIn(post));
List<Json> memories(List<Json> posts, List<Json> album) {
  final result = <Json>[];
  for (final p in posts) {
    String? place;
    for (final m in objects(p['attachments'])) {
      if (!_isMemoryMedia(m)) continue;
      result.add({
        ...m,
        'place': place ??= placeName(p),
        'postId': p['id'],
        'createdAt': p['createdAt'],
      });
    }
  }
  for (final item in album) {
    final media = item['media'];
    if (media is! Json || !_isMemoryMedia(media)) continue;
    result.add({
      ...media,
      'place': item['place'],
      'memoryId': item['id'],
      'createdAt': item['createdAt'],
    });
  }
  return result;
}

bool _isMemoryMedia(Json media) =>
    (media['kind'] == 'image' || media['kind'] == 'video') &&
    (media['url'] ?? '').toString().trim().isNotEmpty;

class JourneyAlbum {
  const JourneyAlbum(this.key, this.place, this.date, this.media);
  final String key, place;
  final DateTime? date;
  final List<Json> media;

  Json get cover => media.firstWhere(
    (item) => item['kind'] == 'image',
    orElse: () => media.first,
  );
}

List<JourneyAlbum> journeyAlbums(List<Json> media) {
  final groups = <String, JourneyAlbum>{};
  for (final item in media) {
    final post = item['postId'];
    final memory = item['memoryId'];
    if (post == null && memory == null) continue;
    // Saved uploads have individual IDs, not an album ID. Keep their identity.
    final key = post != null ? 'post:$post' : 'memory:$memory';
    (groups[key] ??= JourneyAlbum(
      key,
      (item['place'] ?? '').toString().trim(),
      DateTime.tryParse((item['createdAt'] ?? '').toString()),
      [],
    )).media.add(item);
  }
  final albums = groups.values.toList();
  final oldest = DateTime.fromMillisecondsSinceEpoch(0);
  return albums..sort((a, b) {
    final order = (b.date ?? oldest).compareTo(a.date ?? oldest);
    return order == 0 ? a.key.compareTo(b.key) : order;
  });
}

List<Json> upcomingJourneyStages(List<Json> stages, String today) {
  return stages.where((stage) {
    final day = stage['day'];
    return day is String && day.compareTo(today) >= 0;
  }).toList()..sort((a, b) {
    final day = (a['day'] as String).compareTo(b['day'] as String);
    return day == 0
        ? (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString())
        : day;
  });
}

class JourneyData {
  JourneyData(this.api)
    : epoch = api.generation,
      name = Uri.encodeComponent(api.user['username'].toString());
  final Api api;
  final int epoch;
  final String name;
  final pages = <String, Json>{};
  final errors = <String>{};
  final cursors = <String, String>{};
  Json get passport => pages['passport'] ?? {};
  List<Json> rows(String key) => objects(pages[key]?[key]);
  List<Json> get places => checkIns(rows('posts'));
  List<Json> mediaFor(List<Json> places) => memories(places, rows('items'));
  String? stagesTrip;
  List<Json> stages = const [];

  Future<void> fetchStages(String? trip) async {
    if (stagesTrip != trip) stages = const [];
    stagesTrip = trip;
    if (trip == null) {
      errors.remove('stages');
      return;
    }
    if (api.generation != epoch) return;
    try {
      final path = '$travelRoot/me/trips/${Uri.encodeComponent(trip)}/stages';
      final entries = <Json>[];
      final seen = <String>{};
      String? cursor;
      do {
        final page = object(
          await api.request(
            'GET',
            cursor == null
                ? path
                : '$path?after=${Uri.encodeQueryComponent(cursor)}',
          ),
        );
        if (api.generation != epoch || stagesTrip != trip) return;
        entries.addAll(objects(page['stages']));
        cursor = page['nextCursor'] as String?;
      } while (cursor != null && cursor.isNotEmpty && seen.add(cursor));
      stages = entries;
      errors.remove('stages');
    } catch (_) {
      if (api.generation == epoch && stagesTrip == trip) {
        stages = const [];
        errors.add('stages');
      }
    }
  }

  String get base => '$travelRoot/passports/$name';
  Map<String, String> get urls => {
    'passport': base,
    'posts': '/api/posts?scope=mine&limit=30',
    'items': '$travelRoot/me/memories',
    'notes': '$base/journal',
    'years': '$travelRoot/me/annual',
    'trips': '$base/trips?limit=20',
    'catalog': '$travelRoot/catalog',
  };
  Future<void> fetch(String key, {bool more = false}) async {
    if (api.generation != epoch) return;
    final cursor = more ? cursors[key] : null;
    var path = urls[key]!;
    if (cursor != null) {
      path +=
          '${path.contains('?') ? '&' : '?'}${key == 'posts' ? 'before' : 'after'}=${Uri.encodeQueryComponent(cursor)}';
    }
    try {
      final raw = await api.request('GET', path);
      if (api.generation != epoch) return;
      final page = key == 'posts'
          ? <String, dynamic>{key: objects(raw)}
          : object(raw);
      if (key == 'passport' && page['isOwner'] != true) {
        throw const FormatException();
      }
      if (!['passport', 'catalog'].contains(key)) {
        final list = objects(page[key]);
        final next = key == 'posts'
            ? (list.length == 30 ? list.last['id'] : null)
            : page['nextCursor'];
        final ids = <Object?>{};
        pages[key] = {
          key: [
            for (final item in [if (more) ...rows(key), ...list])
              if (item['id'] == null || ids.add(item['id'])) item,
          ],
        };
        cursors.remove(key);
        if (next != null &&
            next.toString().isNotEmpty &&
            next.toString() != cursor) {
          cursors[key] = next.toString();
        }
      } else {
        pages[key] = page;
      }
      errors.remove(key);
    } catch (_) {
      errors.add(key);
    }
  }
}
