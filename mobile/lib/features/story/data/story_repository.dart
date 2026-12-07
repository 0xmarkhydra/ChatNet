import '../../../api.dart';
import '../../../models/feed_models.dart';
import '../../../models/media_attachment.dart';

/// Owns Story transport; no retry of an unconfirmed publish or delete.
class StoryRepository {
  const StoryRepository(this.api);
  final Api api;

  Future<List<Story>> list() async {
    final result = objects(
      await api.request('GET', '/api/stories?includeText=true'),
    );
    return List.unmodifiable(result.map(Story.fromJson));
  }

  Future<List<Story>> highlights(String username) async {
    final query = Uri.encodeQueryComponent(username);
    final result = objects(
      await api.request('GET', '/api/stories/highlights?username=$query'),
    );
    return List.unmodifiable(result.map(Story.fromJson));
  }

  Future<Story> publishText(String text, String background) async =>
      Story.fromJson(
        object(
          await api.request('POST', '/api/stories', {
            'text': text.trim(),
            'background': background,
          }),
        ),
      );

  Future<Story> publishMedia(
    MediaAttachment attachment, {
    StoryMusic? music,
  }) async {
    if (music != null && !music.playable) {
      throw const FormatException('Invalid Story music');
    }
    return Story.fromJson(
      object(
        await api.request('POST', '/api/stories', {
          'attachment': attachment.toUploadRequestJson(),
          if (music != null) 'music': music.toJson(),
        }),
      ),
    );
  }

  Future<void> delete(int id) async {
    await api.request('DELETE', '/api/stories/$id');
  }
}
