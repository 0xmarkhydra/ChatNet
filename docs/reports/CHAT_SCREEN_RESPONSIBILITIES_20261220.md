# chat_screen.dart: what is still in it (FIX-005)

Checked on refactor/solid, 20/12/2026. `mobile/lib/chat_screen.dart` had 4,134 non-blank lines before this pass and has 4115 after forwarding moved out. Eighteen part files under `features/chat/presentation/screens/` already hold 4,060 lines (timeline loading, settings, composer state, translation, folders, pins, message actions, base state, rendering, navigation, search, drafts, topics, inbox loading, history cache, friendship, rail, mentions).

## What is left in the file

| Group | Members | Lines |
|---|---|---|
| Lifecycle and shared state | createState, visibility getters, didChangeMetrics, didChangeAppLifecycleState, initState, didUpdateWidget, dispose, build | ~380 |
| Room menus | _showMentionProfile, _roomActions, _pinnedPanel, _showConversationExtras, _manageFolders | ~460 |
| Message actions UI | _edit, _forwardMessage (sheet only; sending moved to ChatRepository.forwardMessage) | ~190 |
| Starting chats | _newDirect, _newChat, _createGroupChannel | ~110 |
| Channel admin | _editChannelField, _deleteChannel, _topicGroupHeader, _clearConversationHistory | ~290 |
| Inbox widgets | _mobileInboxHeaderSlot, _mobileConversationRail (473), _mobileChannelList, _conversationList (205) | ~750 |
| Conversation pane widgets | _messageSearchPanel, _conversationPane (391), _messageTimeline (306), _friendBar, _messageBubble (266), _attachments | ~1,430 |
| Composer widgets | _showQuickReplies (216), _composer (308) | ~520 |

All of this is UI building. Transport is already outside the file: inbox, read acknowledgements (SOCCO-149) and forwarding (SOCCO-159) go through `ChatRepository`; sending, retry and outbox are in `chat_screen_message_actions.dart` with `ChatLocalState`.

## Why the rest has not moved yet

The big builders still carry Vietnamese text and Material `Icons`. The mobile policy counts moved legacy copy and icons as new findings, so every move must localize its strings in all five locales and switch to `AppIcon`/Lucide in the same commit. That is how the 15 grown files were handled in Phase 5.

## Suggested order

1. `_messageBubble` and `_attachments` into `features/chat/presentation/widgets/` as widgets with explicit inputs (most reused, easiest to test).
2. `_composer` and `_showQuickReplies` next to `chat_screen_composer.dart`.
3. `_mobileConversationRail` and `_conversationList` into the inbox feature.
4. Room menus and channel admin into sheets under `features/chat/presentation/sheets/`.

Each step should keep `flutter test` at 100% and the mobile policy at 0 new findings.
