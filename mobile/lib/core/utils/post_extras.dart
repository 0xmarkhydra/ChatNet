/// Post extras stored as readable lines at the start of `content`; mirrors
/// frontend/src/features/feed/utils/postExtras.ts and postTrip.ts.
library;

const postFeelingLines = {
  '😊 Đang cảm thấy vui vẻ': 'happy',
  '🥰 Đang cảm thấy hạnh phúc': 'loved',
  '🤩 Đang cảm thấy hào hứng': 'excited',
  '😌 Đang cảm thấy bình yên': 'peaceful',
  '🙏 Đang cảm thấy biết ơn': 'grateful',
  '😍 Đang cảm thấy yêu đời': 'lovely',
  '😔 Đang cảm thấy buồn': 'sad',
  '😟 Đang cảm thấy lo lắng': 'anxious',
  '😴 Đang cảm thấy mệt mỏi': 'tired',
};

final _rating = RegExp(r'^(?:[1-4](?:\.5)?|5)$');
final _username = RegExp(r'^@[\p{L}\p{N}_.-]+$', unicode: true);
final _dates = RegExp(r'^(\d{4}-\d{2}-\d{2})–(\d{4}-\d{2}-\d{2})$');

String _oneLine(String value, int limit) {
  final line = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return String.fromCharCodes(line.runes.take(limit));
}

enum TripStatus { past, ongoing, upcoming }

class PostTrip {
  const PostTrip({
    required this.title,
    this.destination = '',
    this.start,
    this.end,
    this.lookingForCompanion = false,
  });

  final String title, destination;
  final DateTime? start, end;
  final bool lookingForCompanion;

  int get days => start == null ? 0 : end!.difference(start!).inDays + 1;

  /// Compared with the viewer's local calendar day.
  TripStatus? status([DateTime? now]) {
    if (days == 0) return null;
    final local = now ?? DateTime.now();
    final today = DateTime.utc(local.year, local.month, local.day);
    if (today.isBefore(start!)) return TripStatus.upcoming;
    return today.isAfter(end!) ? TripStatus.past : TripStatus.ongoing;
  }

  static PostTrip? parse(String line) {
    final parts = [
      for (final part in line.trim().split(' · '))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    final companion = parts.length > 1 && parts.last == '🤝';
    if (companion) parts.removeLast();
    final dates = parts.length > 1 ? _dates.firstMatch(parts.last) : null;
    if (dates != null) parts.removeLast();
    if (parts.isEmpty) return null;
    var start = _day(dates?.group(1));
    var end = _day(dates?.group(2));
    if (start == null || end == null || end.isBefore(start)) {
      start = end = null;
    }
    return PostTrip(
      title: parts.first,
      destination: parts.skip(1).join(' · '),
      start: start,
      end: end,
      lookingForCompanion: companion,
    );
  }

  static DateTime? _day(String? value) =>
      value == null ? null : DateTime.tryParse('${value}T00:00:00Z');
}

class PostExtras {
  const PostExtras._({
    required this.caption,
    required this.location,
    required this.taggedUsernames,
    required this.feelingId,
    required this.rating,
    required this.tip,
    required this.trip,
    required this.headerLines,
  });

  final String caption, location, feelingId, rating, tip;
  final List<String> taggedUsernames;
  final PostTrip? trip;

  /// The raw extra lines except the check-in, kept so an edit cannot drop them.
  final List<String> headerLines;

  static PostExtras parse(String content) {
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    var location = '', feelingId = '', rating = '', tip = '', trip = '';
    var tagged = const <String>[];
    final header = <String>[];
    var index = 0;
    for (; index < lines.length; index++) {
      final line = lines[index].trim();
      String after(String prefix) => line.substring(prefix.length).trim();
      if (line.startsWith('📍 ') && location.isEmpty) {
        location = after('📍 ');
        continue;
      }
      if (line.startsWith('👥 Cùng với ') && tagged.isEmpty) {
        final names = [
          for (final value in after('👥 Cùng với ').split(','))
            if (_username.hasMatch(value.trim())) value.trim().substring(1),
        ];
        if (names.isEmpty) break;
        tagged = names;
      } else if (line.startsWith('⭐ ') &&
          rating.isEmpty &&
          _rating.hasMatch(after('⭐ ').replaceFirst(RegExp(r'/5$'), ''))) {
        rating = after('⭐ ').replaceFirst(RegExp(r'/5$'), '');
      } else if (line.startsWith('💸 ')) {
        // Cost lines from earlier drafts are hidden but still preserved.
      } else if (line.startsWith('🧳 ') && trip.isEmpty) {
        trip = _oneLine(after('🧳 '), 220);
      } else if (line.startsWith('💡 ') && tip.isEmpty) {
        tip = _oneLine(after('💡 '), 300);
      } else if (postFeelingLines.containsKey(line) && feelingId.isEmpty) {
        feelingId = postFeelingLines[line]!;
      } else {
        break;
      }
      header.add(line);
    }
    return PostExtras._(
      caption: index == 0 ? content : lines.skip(index).join('\n').trim(),
      location: location,
      taggedUsernames: tagged,
      feelingId: feelingId,
      rating: rating,
      tip: tip,
      trip: trip.isEmpty ? null : PostTrip.parse(trip),
      headerLines: header,
    );
  }
}

/// One-line stand-in for lists and search results that cannot show the blocks.
String postPreviewText(Object? content) {
  final extras = PostExtras.parse(content?.toString() ?? '');
  for (final value in [
    extras.caption,
    extras.trip?.title ?? '',
    extras.tip,
    extras.location.replaceFirst(RegExp(r'\s*\[map:[^\]]*\]$'), ''),
  ]) {
    if (value.trim().isNotEmpty) return value;
  }
  return '';
}
