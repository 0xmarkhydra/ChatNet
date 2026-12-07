import 'dart:convert';
import '../../../api.dart';

class StoryTextDraft {
  const StoryTextDraft({
    required this.text,
    required this.background,
    this.unconfirmed = false,
  });
  final String text, background;
  final bool unconfirmed;
  bool get valid =>
      text.trim().isNotEmpty &&
      text.runes.length <= 200 &&
      const {'berry', 'indigo', 'teal', 'sunset'}.contains(background);
  Json toJson() => {
    'text': text,
    'background': background,
    'unconfirmed': unconfirmed,
  };
  factory StoryTextDraft.fromJson(Json value) => StoryTextDraft(
    text: value['text'] as String,
    background: value['background'] as String,
    unconfirmed: value['unconfirmed'] == true,
  );
}

/// Never restore a draft across sessions. A persisted unconfirmed write must not
/// be automatically submitted again without a server idempotency contract.
class StoryTextDraftStore {
  StoryTextDraftStore(this.api)
    : _generation = api.generation,
      _key = api.chatStateStorageKey == null
          ? null
          : '${api.chatStateStorageKey}.storyTextDraft';
  final Api api;
  final int _generation;
  final String? _key;
  StoryTextDraft? _memory;

  bool get current => api.generation == _generation;

  Future<StoryTextDraft?> load() async {
    if (!current) return null;
    final key = _key;
    if (key == null) return _memory;
    final raw = await api.storage.read(key: key);
    if (!current || raw == null) return null;
    final draft = StoryTextDraft.fromJson(object(jsonDecode(raw)));
    return draft.valid ? draft : null;
  }

  Future<void> save(StoryTextDraft draft) async {
    if (!current || !draft.valid) {
      throw StateError('Invalid story draft or session');
    }
    final key = _key;
    if (key != null) {
      await api.storage.write(key: key, value: jsonEncode(draft.toJson()));
    }
    if (!current) throw StateError('Session changed');
    _memory = draft;
  }

  Future<void> clear() async {
    if (!current) return;
    final key = _key;
    if (key != null) await api.storage.delete(key: key);
    _memory = null;
  }
}
