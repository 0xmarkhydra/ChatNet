import 'control_messages/en.dart';
import 'control_messages/ja.dart';
import 'control_messages/ko.dart';
import 'control_messages/vi.dart';
import 'control_messages/zh.dart';

// These controls use local translations to avoid enlarging the legacy server
// bundle, which already exceeds the backend's 160-entry limit.
const localControlMessages = <String, Map<String, String>>{
  'vi': controlMessagesVi,
  'en': controlMessagesEn,
  'zh': controlMessagesZh,
  'ja': controlMessagesJa,
  'ko': controlMessagesKo,
};
