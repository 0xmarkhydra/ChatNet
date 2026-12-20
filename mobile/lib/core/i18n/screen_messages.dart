import 'screen_messages/en.dart';
import 'screen_messages/ja.dart';
import 'screen_messages/ko.dart';
import 'screen_messages/vi.dart';
import 'screen_messages/zh.dart';

/// Copy for screens added in the Sovo redesign. Kept local (like the media
/// controls) so the legacy server bundle stays under its 160-entry limit.
const screenMessages = <String, Map<String, String>>{
  'vi': screenMessagesVi,
  'en': screenMessagesEn,
  'zh': screenMessagesZh,
  'ja': screenMessagesJa,
  'ko': screenMessagesKo,
};
