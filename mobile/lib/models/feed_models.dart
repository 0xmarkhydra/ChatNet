import 'json_readers.dart';
import 'media_attachment.dart';

enum PostVisibility { public, friends, private }

class FeedReaction {
  const FeedReaction({required this.emoji, required this.count});
  final String emoji;
  final int count;

  factory FeedReaction.fromJson(JsonMap json) => FeedReaction(
    emoji: requiredField<String>(json, 'emoji'),
    count: requiredField<int>(json, 'count'),
  );
  FeedReaction copyWith({String? emoji, int? count}) =>
      FeedReaction(emoji: emoji ?? this.emoji, count: count ?? this.count);
  JsonMap toJson() => {'emoji': emoji, 'count': count};
}

class FeedComment {
  const FeedComment({
    required this.id,
    required this.author,
    required this.content,
    required this.createdAt,
    this.parentId,
    this.authorDisplayName,
    this.updatedAt,
    this.liked,
    this.likes,
    this.replyCount,
    this.threadReplyCount,
    this.attachments,
  });

  final int id;
  final String author;
  final String content;
  final String createdAt;
  final int? parentId;
  final String? authorDisplayName;
  final String? updatedAt;
  final bool? liked;
  final int? likes;
  final int? replyCount;
  final int? threadReplyCount;
  final List<MediaAttachment>? attachments;

  factory FeedComment.fromJson(JsonMap json) => FeedComment(
    id: requiredField<int>(json, 'id'),
    author: requiredField<String>(json, 'author'),
    content: requiredField<String>(json, 'content'),
    createdAt: requiredField<String>(json, 'createdAt'),
    parentId: optionalField<int>(json, 'parentId'),
    authorDisplayName: optionalField<String>(json, 'authorDisplayName'),
    updatedAt: optionalField<String>(json, 'updatedAt'),
    liked: optionalField<bool>(json, 'liked'),
    likes: optionalField<int>(json, 'likes'),
    replyCount: optionalField<int>(json, 'replyCount'),
    threadReplyCount: optionalField<int>(json, 'threadReplyCount'),
    attachments: optionalObjects(json, 'attachments', MediaAttachment.fromJson),
  );

  FeedComment copyWith({
    int? id,
    String? author,
    String? content,
    String? createdAt,
    Object? parentId = absent,
    Object? authorDisplayName = absent,
    Object? updatedAt = absent,
    Object? liked = absent,
    Object? likes = absent,
    Object? replyCount = absent,
    Object? threadReplyCount = absent,
    Object? attachments = absent,
  }) => FeedComment(
    id: id ?? this.id,
    author: author ?? this.author,
    content: content ?? this.content,
    createdAt: createdAt ?? this.createdAt,
    parentId: identical(parentId, absent) ? this.parentId : parentId as int?,
    authorDisplayName: identical(authorDisplayName, absent)
        ? this.authorDisplayName
        : authorDisplayName as String?,
    updatedAt: identical(updatedAt, absent)
        ? this.updatedAt
        : updatedAt as String?,
    liked: identical(liked, absent) ? this.liked : liked as bool?,
    likes: identical(likes, absent) ? this.likes : likes as int?,
    replyCount: identical(replyCount, absent)
        ? this.replyCount
        : replyCount as int?,
    threadReplyCount: identical(threadReplyCount, absent)
        ? this.threadReplyCount
        : threadReplyCount as int?,
    attachments: identical(attachments, absent)
        ? this.attachments
        : attachments as List<MediaAttachment>?,
  );

  JsonMap toJson() => {
    'id': id,
    'author': author,
    'content': content,
    'createdAt': createdAt,
    if (parentId != null) 'parentId': parentId,
    if (authorDisplayName != null) 'authorDisplayName': authorDisplayName,
    if (updatedAt != null) 'updatedAt': updatedAt,
    if (liked != null) 'liked': liked,
    if (likes != null) 'likes': likes,
    if (replyCount != null) 'replyCount': replyCount,
    if (threadReplyCount != null) 'threadReplyCount': threadReplyCount,
    if (attachments != null)
      'attachments': attachments!.map((item) => item.toJson()).toList(),
  };
}

enum CommentSortOrder { newest, oldest, engagement }

class FeedCommentPage {
  const FeedCommentPage({
    required this.items,
    required this.totalCount,
    required this.hasMore,
    this.rootCount,
    this.nextCursor,
    this.focused,
  });

  final List<FeedComment> items;
  final int totalCount;
  final bool hasMore;
  final int? rootCount;
  final String? nextCursor;
  final FeedComment? focused;

  factory FeedCommentPage.fromJson(JsonMap json) {
    final hasMore = requiredField<bool>(json, 'hasMore');
    final cursor = optionalField<String>(json, 'nextCursor');
    if (hasMore && (cursor == null || cursor.isEmpty)) {
      throw const FormatException('Missing comment page cursor');
    }
    return FeedCommentPage(
      items: requiredObjects(json, 'items', FeedComment.fromJson),
      totalCount: requiredField<int>(json, 'totalCount'),
      hasMore: hasMore,
      rootCount: optionalField<int>(json, 'rootCount'),
      nextCursor: cursor,
      focused: json['focused'] == null
          ? null
          : FeedComment.fromJson(jsonMap(json['focused'])),
    );
  }
}

class FeedPost {
  const FeedPost({
    required this.id,
    required this.author,
    required this.content,
    required this.likes,
    required this.liked,
    required this.comments,
    this.commentCount,
    required this.createdAt,
    this.authorDisplayName,
    this.myReaction,
    this.reactions,
    this.attachments,
    this.visibility,
    this.publishLocation,
    this.background,
    this.updatedAt,
    this.saved,
    this.repostKind,
    this.originalPost,
    this.repostCount,
    this.myRepostId,
    this.topics,
    this.topic,
    this.topicKey,
    this.communityId,
    this.communityName,
  });

  final int id;
  final String author;
  final String content;
  final int likes;
  final bool liked;
  final List<FeedComment> comments;
  final int? commentCount;
  final String createdAt;
  final String? authorDisplayName;
  final String? myReaction;
  final List<FeedReaction>? reactions;
  final List<MediaAttachment>? attachments;
  final PostVisibility? visibility;
  final JsonMap? publishLocation;
  final String? background;
  final String? updatedAt;
  final bool? saved;
  final String? repostKind;
  final JsonMap? originalPost;
  final int? repostCount;
  final int? myRepostId;
  final List<String>? topics;
  final String? topic;
  final String? topicKey;
  final int? communityId;
  final String? communityName;

  factory FeedPost.fromJson(JsonMap json) => FeedPost(
    id: requiredField<int>(json, 'id'),
    author: requiredField<String>(json, 'author'),
    content: requiredField<String>(json, 'content'),
    likes: requiredField<int>(json, 'likes'),
    liked: requiredField<bool>(json, 'liked'),
    comments: requiredObjects(json, 'comments', FeedComment.fromJson),
    commentCount: optionalField<int>(json, 'commentCount'),
    createdAt: requiredField<String>(json, 'createdAt'),
    authorDisplayName: optionalField<String>(json, 'authorDisplayName'),
    myReaction: optionalField<String>(json, 'myReaction'),
    reactions: optionalObjects(json, 'reactions', FeedReaction.fromJson),
    attachments: optionalObjects(json, 'attachments', MediaAttachment.fromJson),
    visibility: optionalEnumField(
      json,
      'visibility',
      PostVisibility.values,
      (value) => value.name,
    ),
    publishLocation: json['publishLocation'] == null
        ? null
        : jsonMap(json['publishLocation']),
    background: optionalField<String>(json, 'background'),
    updatedAt: optionalField<String>(json, 'updatedAt'),
    saved: optionalField<bool>(json, 'saved'),
    repostKind: optionalField<String>(json, 'repostKind'),
    originalPost: json['originalPost'] == null
        ? null
        : jsonMap(json['originalPost']),
    repostCount: optionalField<int>(json, 'repostCount'),
    myRepostId: optionalField<int>(json, 'myRepostId'),
    topics: (json['topics'] as List?)?.whereType<String>().toList(),
    topic: optionalField<String>(json, 'topic'),
    topicKey: optionalField<String>(json, 'topicKey'),
    communityId: optionalField<int>(json, 'communityId'),
    communityName: optionalField<String>(json, 'communityName'),
  );

  FeedPost copyWith({
    int? id,
    String? author,
    String? content,
    int? likes,
    bool? liked,
    List<FeedComment>? comments,
    Object? commentCount = absent,
    String? createdAt,
    Object? authorDisplayName = absent,
    Object? myReaction = absent,
    Object? reactions = absent,
    Object? attachments = absent,
    Object? visibility = absent,
    Object? publishLocation = absent,
    Object? background = absent,
    Object? updatedAt = absent,
    Object? saved = absent,
    Object? repostKind = absent,
    Object? originalPost = absent,
    Object? repostCount = absent,
    Object? myRepostId = absent,
  }) => FeedPost(
    id: id ?? this.id,
    topics: topics,
    topic: topic,
    topicKey: topicKey,
    communityId: communityId,
    communityName: communityName,
    author: author ?? this.author,
    content: content ?? this.content,
    likes: likes ?? this.likes,
    liked: liked ?? this.liked,
    comments: comments ?? this.comments,
    commentCount: identical(commentCount, absent)
        ? this.commentCount
        : commentCount as int?,
    createdAt: createdAt ?? this.createdAt,
    authorDisplayName: identical(authorDisplayName, absent)
        ? this.authorDisplayName
        : authorDisplayName as String?,
    myReaction: identical(myReaction, absent)
        ? this.myReaction
        : myReaction as String?,
    reactions: identical(reactions, absent)
        ? this.reactions
        : reactions as List<FeedReaction>?,
    attachments: identical(attachments, absent)
        ? this.attachments
        : attachments as List<MediaAttachment>?,
    visibility: identical(visibility, absent)
        ? this.visibility
        : visibility as PostVisibility?,
    publishLocation: identical(publishLocation, absent)
        ? this.publishLocation
        : publishLocation as JsonMap?,
    background: identical(background, absent)
        ? this.background
        : background as String?,
    updatedAt: identical(updatedAt, absent)
        ? this.updatedAt
        : updatedAt as String?,
    saved: identical(saved, absent) ? this.saved : saved as bool?,
    repostKind: identical(repostKind, absent)
        ? this.repostKind
        : repostKind as String?,
    originalPost: identical(originalPost, absent)
        ? this.originalPost
        : originalPost as JsonMap?,
    repostCount: identical(repostCount, absent)
        ? this.repostCount
        : repostCount as int?,
    myRepostId: identical(myRepostId, absent)
        ? this.myRepostId
        : myRepostId as int?,
  );

  JsonMap toJson() => {
    'id': id,
    'author': author,
    'content': content,
    'likes': likes,
    'liked': liked,
    'comments': comments.map((item) => item.toJson()).toList(),
    if (commentCount != null) 'commentCount': commentCount,
    'createdAt': createdAt,
    if (authorDisplayName != null) 'authorDisplayName': authorDisplayName,
    if (myReaction != null) 'myReaction': myReaction,
    if (reactions != null)
      'reactions': reactions!.map((item) => item.toJson()).toList(),
    if (attachments != null)
      'attachments': attachments!.map((item) => item.toJson()).toList(),
    if (visibility != null) 'visibility': visibility!.name,
    if (publishLocation != null) 'publishLocation': publishLocation,
    if (background != null) 'background': background,
    if (updatedAt != null) 'updatedAt': updatedAt,
    if (saved != null) 'saved': saved,
    if (repostKind != null) 'repostKind': repostKind,
    if (originalPost != null) 'originalPost': originalPost,
    if (repostCount != null) 'repostCount': repostCount,
    if (myRepostId != null) 'myRepostId': myRepostId,
    if (topics != null) 'topics': topics,
    if (topic != null) 'topic': topic,
    if (topicKey != null) 'topicKey': topicKey,
    if (communityId != null) 'communityId': communityId,
    if (communityName != null) 'communityName': communityName,
  };
}

/// Story music wire metadata. Streaming URLs are resolved separately and never
/// stored in the Story payload.
class StoryMusic {
  const StoryMusic({
    required this.provider,
    required this.trackId,
    required this.title,
    required this.artist,
    required this.start,
    required this.duration,
  });

  final String provider, trackId, title, artist;
  final double start, duration;

  factory StoryMusic.fromJson(JsonMap json) => StoryMusic(
    provider: requiredField<String>(json, 'provider'),
    trackId: requiredField<String>(json, 'trackId'),
    title: requiredField<String>(json, 'title'),
    artist: requiredField<String>(json, 'artist'),
    start: requiredField<num>(json, 'start').toDouble(),
    duration: requiredField<num>(json, 'duration').toDouble(),
  );

  bool get playable =>
      provider == 'jamendo' &&
      RegExp(r'^[0-9]{1,20}$').hasMatch(trackId) &&
      start.isFinite &&
      start >= 0 &&
      duration.isFinite &&
      duration >= 5 &&
      duration <= 15 &&
      start + duration <= 86400 &&
      title.trim().isNotEmpty &&
      title.runes.length <= 200 &&
      artist.runes.length <= 200 &&
      !title.contains('\u0000') &&
      !artist.contains('\u0000');

  JsonMap toJson() => {
    'provider': provider,
    'trackId': trackId,
    'title': title,
    'artist': artist,
    'start': start,
    'duration': duration,
  };
}

class Story {
  const Story({
    required this.id,
    required this.author,
    required this.createdAt,
    required this.expiresAt,
    this.attachment,
    this.text,
    this.background,
    this.authorDisplayName,
    this.music,
    this.title,
  });

  final int id;
  final String author;
  final MediaAttachment? attachment;
  final String? text;
  final String? background;
  final String createdAt;
  final String expiresAt;
  final String? authorDisplayName;
  final StoryMusic? music;
  final String? title;

  factory Story.fromJson(JsonMap json) => Story(
    id: requiredField<int>(json, 'id'),
    author: requiredField<String>(json, 'author'),
    attachment: json['attachment'] == null
        ? null
        : MediaAttachment.fromJson(jsonMap(json['attachment'])),
    text: optionalField<String>(json, 'text'),
    background: optionalField<String>(json, 'background'),
    createdAt: requiredField<String>(json, 'createdAt'),
    expiresAt: requiredField<String>(json, 'expiresAt'),
    authorDisplayName: optionalField<String>(json, 'authorDisplayName'),
    music: json['music'] == null
        ? null
        : StoryMusic.fromJson(jsonMap(json['music'])),
    title: optionalField<String>(json, 'title'),
  );

  Story copyWith({
    int? id,
    String? author,
    Object? attachment = absent,
    Object? text = absent,
    Object? background = absent,
    String? createdAt,
    String? expiresAt,
    Object? authorDisplayName = absent,
    Object? music = absent,
    Object? title = absent,
  }) => Story(
    id: id ?? this.id,
    author: author ?? this.author,
    attachment: identical(attachment, absent)
        ? this.attachment
        : attachment as MediaAttachment?,
    text: identical(text, absent) ? this.text : text as String?,
    background: identical(background, absent)
        ? this.background
        : background as String?,
    createdAt: createdAt ?? this.createdAt,
    expiresAt: expiresAt ?? this.expiresAt,
    authorDisplayName: identical(authorDisplayName, absent)
        ? this.authorDisplayName
        : authorDisplayName as String?,
    music: identical(music, absent) ? this.music : music as StoryMusic?,
    title: identical(title, absent) ? this.title : title as String?,
  );

  JsonMap toJson() => {
    'id': id,
    'author': author,
    if (attachment != null) 'attachment': attachment!.toJson(),
    if (text != null) 'text': text,
    if (background != null) 'background': background,
    'createdAt': createdAt,
    'expiresAt': expiresAt,
    if (authorDisplayName != null) 'authorDisplayName': authorDisplayName,
    if (music != null) 'music': music!.toJson(),
    if (title != null) 'title': title,
  };
}
