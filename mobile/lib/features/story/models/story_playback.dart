import '../../../models/feed_models.dart';

Duration storyVisualDuration({required bool hasMedia, StoryMusic? music}) =>
    music != null && music.playable
    ? Duration(milliseconds: (music.duration * 1000).round())
    : Duration(seconds: hasMedia ? 5 : 15);

Uri storyShareUri(
  int id, {
  String? highlightOwner,
  String origin = 'https://chat.codelocal.cloud',
}) {
  if (id <= 0 || id > 9007199254740991) throw ArgumentError.value(id);
  final base = Uri.parse(origin);
  if (base.scheme != 'https' || base.host.isEmpty || base.userInfo.isNotEmpty) {
    throw ArgumentError.value(origin);
  }
  if (highlightOwner != null &&
      (highlightOwner.isEmpty ||
          highlightOwner.trim() != highlightOwner ||
          RegExp(r'[\\/\x00-\x1f]').hasMatch(highlightOwner))) {
    throw ArgumentError.value(highlightOwner);
  }
  return Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
    pathSegments: [
      'stories',
      if (highlightOwner != null) ...['highlights', highlightOwner],
      '$id',
    ],
  );
}
