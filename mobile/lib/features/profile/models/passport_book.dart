import 'dart:math' as math;

typedef PassportVisit = ({String code, DateTime? firstVisitedAt});

/// What the 3D passport shows, read from the owner's passport response.
class PassportBook {
  const PassportBook({
    required this.provinces,
    required this.countries,
    required this.provincesVisited,
    required this.provincesTotal,
    required this.countriesCount,
    required this.partial,
    required this.available,
  });

  factory PassportBook.fromResponse(Map<String, dynamic> response) {
    final status = response['geographyStatus'];
    final available = status == 'ready' || status == 'partial';
    int? count(String key) {
      final value = response[key];
      return available && value is int && value >= 0 ? value : null;
    }

    List<PassportVisit> visits(String key) => [
      if (available && response[key] is List)
        for (final item in response[key] as List)
          if (item case {'code': final String code})
            (
              code: code,
              firstVisitedAt: DateTime.tryParse('${item['firstVisitedAt']}'),
            ),
    ];
    return PassportBook(
      provinces: visits('provinces'),
      countries: visits('countries'),
      provincesVisited: count('provincesVisited'),
      provincesTotal: count('provincesTotal'),
      countriesCount: count('countriesCount'),
      partial: status == 'partial',
      available: available,
    );
  }

  final List<PassportVisit> provinces;
  final List<PassportVisit> countries;
  final int? provincesVisited;
  final int? provincesTotal;
  final int? countriesCount;
  final bool partial;
  final bool available;
}

/// One slice of a turning page: where it starts and how far it has turned.
typedef PageSlice = ({double x, double z, double angle});

/// How far the spine edge of a paper page runs ahead of its free edge.
const _curl = math.pi / 4;

/// Slices of a leaf at [progress] (0 right, 1 left). One slice is a stiff cover.
List<PageSlice> leafSlices(double progress, double width, int count) {
  final lead = count > 1 ? _curl * math.sin(math.pi * progress) : 0.0;
  final step = width / count;
  var x = 0.0, z = 0.0;
  return [
    for (var i = 0; i < count; i++)
      () {
        final angle =
            math.pi * progress +
            lead -
            (count > 1 ? 2 * lead * i / (count - 1) : 0);
        final slice = (x: x, z: z, angle: angle);
        x += step * math.cos(angle);
        z += step * math.sin(angle);
        return slice;
      }(),
  ];
}

/// Free rotation of the closed book, as a unit quaternion.
class BookAttitude {
  const BookAttitude(this.x, this.y, this.z, this.w);
  static const rest = BookAttitude(0, 0, 0, 1);

  final double x, y, z, w;

  /// Turns the book in the direction of a finger move.
  BookAttitude dragged(double dx, double dy) {
    final distance = math.sqrt(dx * dx + dy * dy);
    if (distance == 0) return this;
    final half = distance / 180;
    final s = math.sin(half) / distance;
    final ax = -dy * s, ay = dx * s, aw = math.cos(half);
    return BookAttitude(
      aw * x + ax * w + ay * z,
      aw * y - ax * z + ay * w,
      aw * z + ax * y - ay * x,
      aw * w - ax * x - ay * y,
    );
  }

  /// The same axis with only [share] of the angle, by the shortest way.
  BookAttitude scaled(double share) {
    final sign = w < 0 ? -1.0 : 1.0;
    final half = math.acos(math.min(1, w * sign));
    if (half < 1e-4) return rest;
    final s = math.sin(half * share) / math.sin(half) * sign;
    return BookAttitude(x * s, y * s, z * s, math.cos(half * share));
  }
}

typedef BookVector = ({double x, double y, double z});

/// The lamp above the desk, as the faces of the book see it. y points down.
abstract final class BookLight {
  static const BookVector _lamp = (x: -.4, y: -.4, z: .82);

  /// A mirror facing this way sends the lamp straight to the viewer.
  static const BookVector _glint = (x: -.21, y: -.21, z: .955);

  /// How far the reflection moves over a face when the face turns.
  static const _travel = 2.2;

  static double _dot(BookVector a, BookVector b) =>
      a.x * b.x + a.y * b.y + a.z * b.z;

  /// Brightness of a surface compared to one lying flat on the desk: 0 is
  /// equal, -1 is unlit and 1 faces the lamp.
  static double brightness(BookVector normal) {
    final light = math.max(0.0, _dot(normal, _lamp));
    return light < _lamp.z
        ? light / _lamp.z - 1
        : (light - _lamp.z) / (1 - _lamp.z);
  }

  /// Place of the lamp's reflection on a face, from -1 to 1 like an alignment.
  /// Null when nothing is reflected.
  static ({double x, double y})? reflection(
    BookVector across,
    BookVector down,
    BookVector normal,
    double ratio,
  ) {
    final depth = _dot(_glint, normal);
    if (depth < .1) return null;
    return (
      x: 2 * _travel * _dot(_glint, across) / depth,
      y: 2 * _travel * _dot(_glint, down) / depth / ratio,
    );
  }

  /// Shade of a paper page whose surface has turned by [angle]. A steep part
  /// also gets less light from the room.
  static double paperShade(double angle, {required bool back}) {
    final sign = back ? -1.0 : 1.0;
    final light = brightness((
      x: -math.sin(angle) * sign,
      y: 0,
      z: math.cos(angle) * sign,
    ));
    return math.max(0, -light) * .36 + math.sin(angle).abs() * .12;
  }
}
