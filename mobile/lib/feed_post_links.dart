/// Shared permalink contract with the React/PWA client.
const _publicHost = 'chat.codelocal.cloud';
const _maxSafeId = 9007199254740991;

bool _validName(String name) =>
    name.isNotEmpty &&
    name.length <= 254 &&
    name.trim() == name &&
    name != '.' &&
    name != '..' &&
    !RegExp(r'[\\/\x00-\x1f]').hasMatch(name);

int? _parseId(String value) {
  if (!RegExp(r'^[1-9][0-9]*$').hasMatch(value)) return null;
  final id = int.tryParse(value);
  return id != null && id <= _maxSafeId ? id : null;
}

class FeedPostLink {
  const FeedPostLink(
    this.postId, {
    this.commentId,
    this.username,
    this.media = false,
  });
  final int postId;
  final int? commentId;
  final String? username;
  final bool media;
}

Uri postShareUri(
  int id, {
  String origin = 'https://chat.codelocal.cloud',
  String? username,
  int? commentId,
  bool media = false,
}) {
  if (_parseId(id.toString()) == null ||
      (commentId != null && _parseId(commentId.toString()) == null) ||
      (media && commentId != null)) {
    throw ArgumentError('Invalid post link target');
  }
  final base = Uri.parse(origin);
  if (base.scheme != 'https' || base.host.isEmpty || base.userInfo.isNotEmpty) {
    throw ArgumentError.value(origin, 'origin', 'HTTPS origin required');
  }
  final target = commentId == null ? '$id' : 'c$id-$commentId';
  return base.removeFragment().replace(
    pathSegments: [
      if (username != null && _validName(username)) ...[
        username,
        'post',
      ] else ...[
        'feed',
        'posts',
      ],
      target,
      if (media) 'media',
    ],
    queryParameters: {'ref': 'share'},
  );
}

FeedPostLink? feedPostLinkFromUri(Uri uri) {
  if (uri.scheme != 'https' ||
      uri.host != _publicHost ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443) {
    return null;
  }
  final parts = [...uri.pathSegments];
  if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
  if ((parts.isEmpty && uri.queryParameters['tab'] == 'feed') ||
      (parts.length == 1 && parts.first == 'feed')) {
    final id = _parseId(uri.queryParameters['post'] ?? '');
    return id == null ? null : FeedPostLink(id);
  }
  if (parts.length < 3) return null;
  String? username;
  if (parts[0] == 'feed' && parts[1] == 'posts') {
    username = null;
  } else if (parts[1] == 'post' && _validName(parts[0])) {
    username = parts[0];
  } else {
    return null;
  }
  final comment = RegExp(
    r'^c([1-9][0-9]*)-([1-9][0-9]*)$',
  ).firstMatch(parts[2]);
  if (comment != null && parts.length == 3) {
    final postId = _parseId(comment.group(1)!);
    final commentId = _parseId(comment.group(2)!);
    return postId == null || commentId == null
        ? null
        : FeedPostLink(postId, commentId: commentId, username: username);
  }
  final id = _parseId(parts[2]);
  if (id == null) return null;
  if (parts.length == 3) return FeedPostLink(id, username: username);
  if (parts.length == 4 && parts[3] == 'media') {
    return FeedPostLink(id, username: username, media: true);
  }
  if (parts.length == 5 && parts[3] == 'comment') {
    final commentId = _parseId(parts[4]);
    if (commentId != null) {
      return FeedPostLink(id, username: username, commentId: commentId);
    }
  }
  return null;
}

int? postIdFromSharedUri(Uri uri) => feedPostLinkFromUri(uri)?.postId;

bool _trustedDiscoverRoute(Uri uri) {
  return uri.path == '/discover' &&
      ((!uri.hasAuthority && !uri.hasScheme) ||
          (uri.scheme == 'https' &&
              uri.host == _publicHost &&
              uri.userInfo.isEmpty &&
              uri.port == 443));
}

String? placeFromSharedUri(Uri uri) {
  if (!_trustedDiscoverRoute(uri) || uri.queryParameters['tab'] != 'places') {
    return null;
  }
  final ids = uri.queryParametersAll['place'];
  if (ids == null || ids.length != 1) return null;
  return RegExp(r'^(vn-[0-9]{2}|wd-Q[0-9]{1,20})$').hasMatch(ids.single)
      ? ids.single
      : null;
}

String? topicFromSharedUri(Uri uri) {
  if (!_trustedDiscoverRoute(uri) || uri.queryParameters['tab'] != 'topics') {
    return null;
  }
  final values = uri.queryParametersAll['topic'];
  if (values == null || values.length != 1) return null;
  final name = values.single.trim();
  if (name.isEmpty ||
      name.runes.length > 80 ||
      name.contains(RegExp(r'[\x00-\x1f]'))) {
    return null;
  }
  return name;
}
