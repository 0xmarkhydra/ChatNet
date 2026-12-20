part of '../../../../feed_screen.dart';

/// Uploads and publishing of posts and stories.
mixin _FeedPublishing on _FeedScreenBase {
  Future<Json?> _pickAndUpload(
    String scope, {
    bool multiple = false,
    PlatformFile? selectedFile,
  }) async {
    if (uploading || posting) return null;
    setState(() => uploading = true);
    try {
      final picked = selectedFile != null
          ? <PlatformFile>[selectedFile]
          : multiple
          ? await FilePicker.pickFiles(type: FileType.media)
          : <PlatformFile>[];
      if (!multiple && selectedFile == null) {
        final file = await FilePicker.pickFile(type: FileType.media);
        if (file != null) picked.add(file);
      }
      if (picked.isEmpty || !mounted) return null;
      Json? first;
      for (final file in picked.take(scope == 'feed' ? 12 : 1)) {
        final bytes = await file.readAsBytes();
        final uploaded = await widget.api.upload(
          scope,
          file.name,
          lookupMimeType(file.name, headerBytes: bytes) ??
              'application/octet-stream',
          bytes,
        );
        if (!mounted) return first;
        first ??= uploaded;
        if (scope == 'feed') attachments.add(uploaded);
      }
      if (mounted) setState(() {});
      return first;
    } catch (value) {
      _show(value.toString());
      return null;
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<bool> _createPost() async {
    final text = postController.text.trim();
    final content = [
      if (checkInLocation.trim().isNotEmpty) '📍 ${checkInLocation.trim()}',
      if (taggedUsernames.isNotEmpty)
        '👥 Cùng với ${taggedUsernames.map((name) => '@$name').join(', ')}',
      if (feelingLine.isNotEmpty) feelingLine,
      if (text.isNotEmpty) text,
    ].join('\n');
    if (posting || uploading || (content.isEmpty && attachments.isEmpty)) {
      return false;
    }
    if (content.runes.length > 5000) {
      _show('Nội dung bài viết vượt quá 5.000 ký tự.');
      return false;
    }
    final topics = postTopic == null ? null : List<String>.of(postTopic!);
    if (topics != null &&
        (topics.isEmpty ||
            topics.length > 5 ||
            topics.any(
              (name) => name.trim().isEmpty || name.runes.length > 80,
            ))) {
      _show('Vui lòng chọn ít nhất một chủ đề hợp lệ.');
      return false;
    }
    final visibility = topics == null ? postVisibility : 'public';
    final place = selectedPlace;
    final placeId =
        visibility == 'public' &&
            place != null &&
            place['name'] == checkInLocation
        ? place['id']
        : null;
    final payloadAttachments = List<Json>.of(attachments);
    final background = postBackground;
    setState(() => posting = true);
    try {
      final location = visibility == 'public'
          ? await capturePublicPostLocation()
          : null;
      if (!mounted) return false;
      final post = object(
        await widget.api.request('POST', '/api/posts', {
          'content': content,
          'attachments': payloadAttachments,
          'visibility': visibility,
          'background': background,
          'topics': ?topics,
          'placeId': ?placeId,
          'publishLocation': ?location,
        }),
      );
      if (!mounted) return false;
      setState(() {
        posts = [post, ...posts];
        if (activeCommunity != null &&
            post['communityId'] == activeCommunity?['id']) {
          communityPosts = [post, ...communityPosts];
        }
        postTopic = null;
        postController.clear();
        attachments = [];
        postBackground = '';
        checkInLocation = '';
        selectedPlace = null;
        feelingLine = '';
        taggedUsernames = [];
      });
      return true;
    } on PublicPostLocationPermissionDenied {
      rethrow;
    } catch (value) {
      _show(value.toString());
      return false;
    } finally {
      if (mounted) setState(() => posting = false);
    }
  }

  Future<bool> _publishMediaStory(PlatformFile file) async {
    final media = await _pickAndUpload('story', selectedFile: file);
    if (!mounted) return false;
    if (media == null) return false;
    try {
      final story = object(
        await widget.api.request('POST', '/api/stories', {'attachment': media}),
      );
      if (mounted) {
        setState(() => stories = [story, ...stories]);
        ref.invalidate(storiesProvider);
      }
      return true;
    } catch (error) {
      _show('Không đăng được Story: $error');
      return false;
    }
  }

  Future<bool> _publishTextStory(String text, String background) async {
    try {
      final story = object(
        await widget.api.request('POST', '/api/stories', {
          'text': text.trim(),
          'background': background,
        }),
      );
      if (mounted) {
        setState(() => stories = [story, ...stories]);
        ref.invalidate(storiesProvider);
      }
      return true;
    } catch (error) {
      _show('Không đăng được Story dạng văn bản: $error');
      return false;
    }
  }

  @override
  Future<void> _createStory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FeedStoryCreateSheet(
          onCreateMedia: _publishMediaStory,
          onCreateText: _publishTextStory,
        ),
      ),
    );
  }
}
