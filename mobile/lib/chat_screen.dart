import 'features/chat/presentation/inbox_stories_strip.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'core/widgets/mobile_subtab_bar.dart';
import 'core/widgets/app_icon.dart';
import 'core/theme/soco_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'data/chat_local_state.dart';
import 'data/chatnet_repositories.dart';
import 'features/chat/data/story_reply_reference_repository.dart';
import 'features/chat/models/story_reply_reference.dart';
import 'features/chat/presentation/widgets/pending_message_delivery.dart';
import 'features/chat/presentation/widgets/story_reply_card.dart';
import 'features/chat/presentation/widgets/message_actions_sheet.dart';
import 'features/chat/presentation/widgets/message_reaction_badge.dart';
import 'features/chat/presentation/widgets/message_reply_preview.dart';
import 'features/chat/presentation/widgets/message_pin_badge.dart';
import 'features/chat/models/message_reaction.dart';
import 'features/chat/presentation/widgets/story_reply_preview_scope.dart';
import 'feed_story_create_sheet.dart' show storyBackgrounds;
import 'feed_story_viewer.dart';
import 'feed_visitor_profile.dart';
import 'presentation/mobile_avatar_channel_split.dart';
import 'presentation/mobile_channel_picker.dart';
import 'presentation/mobile_header_search.dart';
import 'presentation/mobile_header_menu.dart';
import 'presentation/mobile_reverse_scroll_region.dart';
import 'presentation/mobile_edge_back.dart';
import 'presentation/conversation_avatar.dart';
import 'presentation/chat_information_sheet.dart';
import 'features/chat/presentation/widgets/chat_wallpaper_sheet.dart';
import 'features/chat/presentation/widgets/composer_reply_preview.dart';
import 'features/chat/presentation/widgets/composer_mention_suggestions.dart';
import 'features/chat/presentation/widgets/pending_composer_attachment.dart';
import 'presentation/conversation_photo_editor.dart';
import 'presentation/chat_rich_actions.dart';
import 'presentation/chat_rich_media.dart';
import 'presentation/contact_metadata_editor.dart';
import 'presentation/conversation_list_presenter.dart';
import 'models/navigation_models.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';

import 'api.dart';
import 'chat_mentions.dart';
import 'chat_mention_text.dart';
import 'call_surface.dart';
import 'group_tools.dart';
import 'language_picker.dart';
import 'localization.dart';
import 'media_viewer.dart';
import 'reaction_participants_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

part 'features/chat/presentation/screens/chat_screen_base.dart';
part 'features/chat/presentation/screens/chat_screen_translation.dart';
part 'features/chat/presentation/screens/chat_screen_history_cache.dart';
part 'features/chat/presentation/screens/chat_screen_pins.dart';
part 'features/chat/presentation/screens/chat_screen_message_search.dart';
part 'features/chat/presentation/screens/chat_screen_mentions.dart';
part 'features/chat/presentation/screens/chat_screen_friendship.dart';
part 'features/chat/presentation/screens/chat_screen_folders.dart';
part 'features/chat/presentation/screens/chat_screen_topics.dart';
part 'features/chat/presentation/screens/chat_screen_conversation_settings.dart';
part 'features/chat/presentation/screens/chat_screen_composer.dart';
part 'features/chat/presentation/screens/chat_screen_message_actions.dart';
part 'features/chat/presentation/screens/chat_screen_timeline_loading.dart';
part 'features/chat/presentation/screens/chat_screen_inbox.dart';
part 'features/chat/presentation/screens/chat_screen_rail.dart';
part 'features/chat/presentation/screens/chat_screen_message_rendering.dart';
part 'features/chat/presentation/screens/chat_screen_drafts.dart';
part 'features/chat/presentation/screens/chat_screen_navigation.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.api,
    required this.query,
    required this.onConversationChanged,
    this.requestedConversation,
    this.openConversationRequest = 0,
    this.createRequest = 0,
    this.folderMenuRequest = 0,
    this.createFolderRequest = 0,
    this.mobileChromeHidden = false,
    this.mobileHeaderSearching = false,
    this.mobileInboxHeaderBuilder,
    this.resetRequest = 0,
    this.visible = true,
    this.onUnreadChanged,
    this.onMobileScroll,
    this.onMobileReverseScroll,
    this.onSearchRequested,
    this.onSearchScopeChanged,
    this.onTopicPickerChanged,
    this.onOpenStories,
  });

  final Api api;
  final String query;
  final ValueChanged<bool> onConversationChanged;
  final Json? requestedConversation;
  final int openConversationRequest;
  final int createRequest;
  final int folderMenuRequest;
  final int createFolderRequest;
  final bool mobileChromeHidden;
  final bool mobileHeaderSearching;
  final Widget Function(VoidCallback? restorePicker)? mobileInboxHeaderBuilder;
  final int resetRequest;
  final bool visible;
  final VoidCallback? onSearchRequested;
  final VoidCallback? onSearchScopeChanged;
  final ValueChanged<bool>? onTopicPickerChanged;
  final VoidCallback? onOpenStories;
  final ValueChanged<int>? onUnreadChanged;

  /// Forward only the visible inbox/channel scrollers to the shared chrome.
  final void Function(ScrollNotification, String)? onMobileScroll;

  /// Direct upward content scroll gesture; also fires at the list boundary.
  final VoidCallback? onMobileReverseScroll;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends _ChatScreenBase
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        _ChatTranslation,
        _ChatHistoryCache,
        _ChatPins,
        _ChatMessageSearch,
        _ChatMentions,
        _ChatFriendship,
        _ChatFolders,
        _ChatTopics,
        _ChatConversationSettings,
        _ChatComposer,
        _ChatMessageActions,
        _ChatTimelineLoading,
        _ChatInbox,
        _ChatRail,
        _ChatMessageRendering,
        _ChatDrafts,
        _ChatNavigation {
  @override
  final messageController = TextEditingController();
  @override
  final messageFocus = FocusNode();
  @override
  final scrollController = ScrollController(keepScrollOffset: false);
  @override
  final showLatest = ValueNotifier<bool>(false);
  @override
  int messageLoadGeneration = 0;
  @override
  bool hasOlderMessages = false;
  @override
  bool olderLoading = false;
  @override
  bool get appForeground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  @override
  bool get chatVisible =>
      widget.visible &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
  @override
  late ChatLocalState localChat;
  @override
  bool localReady = false;
  @override
  StreamSubscription<Json?>? outboxChanges;
  @override
  Timer? draftTimer;
  Timer? retryTimer;
  @override
  Timer? reconcileTimer;
  @override
  @override
  bool reconciling = false;
  @override
  final pendingEvents = <Json>[];

  bool _keyboardVisible = false;

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final visible = View.of(context).viewInsets.bottom > 0;
    if (visible != _keyboardVisible) {
      setState(() {
        _keyboardVisible = visible;
        if (!visible) _composerToolsExpanded = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _queueRealtime(const {'type': 'reconnect'});
      unawaited(_drainOutbox());
    } else if (localReady) {
      _captureDraft();
      unawaited(_persistDraft());
    }
  }

  @override
  bool initialTimelinePending = true;
  @override
  int? unreadMessageId;
  int? get _timelineAnchor => _pinJumpAnchor ?? unreadMessageId;
  @override
  int? messageGapBefore;
  @override
  bool gapLoading = false;
  @override
  bool get centeredTimeline =>
      !searchingMessages &&
      _timelineAnchor != null &&
      messages.any((m) => m['id'] == _timelineAnchor);
  static const unreadCenterKey = ValueKey('unread-timeline-center');
  @override
  final avatarScrollController = ScrollController();
  @override
  final conversationListScrollController = ScrollController();
  @override
  List<Json> conversations = [];
  @override
  int conversationOffset = 0;
  @override
  bool hasMoreConversations = false;
  @override
  bool conversationLoadingMore = false;
  @override
  DateTime? lastGroupPrefetch;
  @override
  bool groupPrefetchBusy = false;
  @override
  List<Json> messages = [];

  @override
  List<Json> pendingAttachments = [];
  @override
  List<Json> channels = [];

  @override
  Json? generalChannel;

  @override
  bool notificationBusy = false;
  @override
  Json? active;
  @override
  Json? pickerGroup;
  // Shared moving boundary: 1 = full avatar list; 0 = compact avatar dock.
  @override
  late final AnimationController railSplitController;
  bool get railIsExpanded => railSplitController.value > .5;
  @override
  int railNavigationGeneration = 0;
  @override
  int selectedChannelId = 0;
  @override
  bool channelsLoading = false;
  @override
  ChatListFilter roomFilter = ChatListFilter.all;
  @override
  Json? replyingTo;
  @override
  bool loading = true;
  @override
  bool uploading = false;
  @override
  bool get conversationBlocked =>
      active?['blockedByMe'] == true || active?['blockedByOther'] == true;
  @override
  String appLocale = 'auto';

  @override
  String error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    localChat = ChatLocalState.shared(widget.api);
    widget.api.legacyChatScopeUpgrades.addListener(_onLegacyChatScopeReady);
    unawaited(_initLocal());
    if (!widget.api.isDemo) {
      retryTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (appForeground) unawaited(_drainOutbox());
      });
    }
    railSplitController = AnimationController(
      vsync: this,
      value: 1,
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 260),
    );
    _refresh();
    unawaited(_refreshFolders());
    scrollController.addListener(_syncMessageScroll);
    avatarScrollController.addListener(_checkConversationScroll);
    conversationListScrollController.addListener(_checkConversationScroll);
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.api, widget.api)) {
      oldWidget.api.legacyChatScopeUpgrades.removeListener(
        _onLegacyChatScopeReady,
      );
      widget.api.legacyChatScopeUpgrades.addListener(_onLegacyChatScopeReady);
      draftTimer?.cancel();
      _legacyRebindPending = false;
      _legacyRebindLoading = false;
      _preserveUnboundComposer = false;
      _persistEditsAfterLegacyRebind = false;
      _legacyRebindEdits.clear();
      recentHistory.clear();
      _invalidateFriendSnapshot();
      _pendingReactions.clear();
      _resetPinPresentation();
      pinnedMessages = [];
      _pinJumpAnchor = null;
      _pinJumpRevision++;
      _pinJumpLoading = false;
      _composerToolsExpanded = false;
      _composerMenuOpen = false;
      _friendSnapshotEpoch = null;
      friendConnection = null;
      friendActionBusy = false;
      _invalidateChannelWarm();
      readAcknowledged.clear();
      localChat = ChatLocalState.shared(widget.api);
      localReady = false;
      messageController.clear();
      pendingAttachments = [];
      replyingTo = null;
      unawaited(_initLocal());
      _folderRevision++;
      _folderPageRevision++;
      _folderLoading = false;
      _folderHasMore = false;
      _folderIds = null;
      _folderError = '';
      _folderCategories = [];
      _inboxUnread = 0;
      _railCategoryId = null;

      roomFilter = ChatListFilter.all;
      unawaited(_refreshFolders());
    }
    if (widget.visible && !oldWidget.visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _queueRealtime(const {'type': 'reconnect'});
      });
    }
    final requested = widget.requestedConversation;
    if (requested != null &&
        (widget.openConversationRequest != oldWidget.openConversationRequest ||
            !identical(requested, oldWidget.requestedConversation)) &&
        requested['id'] != active?['id']) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.requestedConversation == requested) {
          if (requested['type'] == 'group') {
            _openRoom(requested);
          } else {
            _loadMessages(requested);
          }
        }
      });
    }
    if (widget.resetRequest != oldWidget.resetRequest) {
      _cancelGroupSwitch();
      railNavigationGeneration++;
      railExpandedTarget = true;
      railSplitController.value = 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _closeConversation();
        setState(() {
          pickerGroup = null;
          channels = [];
          channelSearchController.clear();
        });
      });
    }
    if (widget.createFolderRequest != oldWidget.createFolderRequest ||
        widget.folderMenuRequest != oldWidget.folderMenuRequest) {
      final createOnly =
          widget.createFolderRequest != oldWidget.createFolderRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.visible) {
          unawaited(_manageFolders(createOnly: createOnly));
        }
      });
    }
    if (widget.createRequest != oldWidget.createRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _newChat();
      });
    }
  }

  void _showMentionProfile(MentionCandidate member) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 5, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UserAvatar(
                name: member.displayName,
                username: member.username,
                size: 64,
                online: member.online,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(height: 12),
              Text(
                member.displayName,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '@${member.username}',
                style: const TextStyle(color: socoMuted),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const Icon(Icons.chat_bubble_outline_rounded),
                title: const Text('Nhắn tin'),
                onTap: () async {
                  Navigator.pop(sheet);
                  try {
                    final room = object(
                      await widget.api.request(
                        'POST',
                        '/api/conversations/direct',
                        {'username': member.username},
                      ),
                    );
                    if (!mounted) return;
                    await _refresh();
                    await _openRoom(room);
                  } catch (error) {
                    _show(error.toString());
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _roomActions(Json room) async {
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final hasUnread =
        room['manualUnread'] == true ||
        ((room['unreadCount'] as num?) ?? 0) > 0;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            ListTile(
              leading: ConversationAvatarView(
                room: room,
                size: 42,
                fetchProfileImage: !widget.api.isDemo,
              ),
              title: Text(room['name']?.toString() ?? 'Cuộc trò chuyện'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              title: const Text('Mở cuộc trò chuyện'),
              onTap: () {
                Navigator.pop(sheetContext);
                _openRoom(room);
              },
            ),
            ListTile(
              enabled: !notificationBusy,
              leading: Icon(
                room['muted'] == true
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
              ),
              title: Text(
                room['muted'] == true
                    ? 'Bật thông báo hội thoại'
                    : 'Tắt thông báo hội thoại',
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                if (room['muted'] == true) {
                  _toggleConversationNotifications(room);
                } else {
                  _chooseMuteDuration(room);
                }
              },
            ),
            ListTile(
              leading: Icon(
                hasUnread
                    ? Icons.mark_email_read_outlined
                    : Icons.mark_email_unread_outlined,
              ),
              title: Text(hasUnread ? 'Đánh dấu đã đọc' : 'Đánh dấu chưa đọc'),
              onTap: () {
                Navigator.pop(sheetContext);
                _setReadState(room, !hasUnread);
              },
            ),
            ListTile(
              enabled: !pinBusy,
              leading: Icon(
                pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
              ),
              title: Text(pinned ? 'Bỏ ghim hội thoại' : 'Ghim hội thoại'),
              onTap: () {
                Navigator.pop(sheetContext);
                _toggleConversationPin(room);
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Chuyển vào thư mục'),
              onTap: () {
                Navigator.pop(sheetContext);
                _moveConversationToFolder(room);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _pinnedPanel(double availableHeight) {
    final pins = _channelPins;
    if (pins.isEmpty) return const SizedBox.shrink();
    final visible = pinnedExpanded ? pins : pins.take(1).toList();
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = (availableHeight * .36).clamp(0.0, 223.0).toDouble();
    return Material(
      color: scheme.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          key: const ValueKey('conversation-pinned-panel'),
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            children: [
              if (pins.length > 1)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const ValueKey('conversation-pins-toggle'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () =>
                        setState(() => pinnedExpanded = !pinnedExpanded),
                    child: Text(
                      pinnedExpanded
                          ? tr(context, 'chat.pins.collapse')
                          : tr(
                              context,
                              'chat.pins.expand',
                            ).replaceFirst('{count}', '${pins.length}'),
                    ),
                  ),
                ),
              for (final pin in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: scheme.surface,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      key: ValueKey(
                        'pinned-message-${object(pin['message'])['id']}',
                      ),
                      dense: true,
                      minTileHeight: 60,
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 10,
                        end: 4,
                      ),
                      leading: AppIcon(
                        LucideIcons.pin,
                        color: scheme.primary,
                        size: 19,
                      ),
                      title: Text(
                        object(pin['message'])['text']?.toString().isNotEmpty ==
                                true
                            ? object(pin['message'])['text'].toString()
                            : tr(context, 'chat.pins.attachment'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // Tapping a pin still jumps to the original message.
                      onTap: _pinJumpLoading
                          ? null
                          : () => _jumpToPinnedMessage(object(pin['message'])),
                      trailing: IconButton(
                        tooltip: tr(context, 'chat.pins.unpin'),
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(44),
                        ),
                        onPressed: pinBusy
                            ? null
                            : () => _toggleMessagePin(object(pin['message'])),
                        icon: const AppIcon(LucideIcons.x, size: 19),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Future<void> _edit(Json message) async {
    final originalText = message['text']?.toString() ?? '';
    var draft = originalText;
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sửa tin nhắn'),
        content: TextFormField(
          initialValue: originalText,
          onChanged: (value) => draft = value,
          autofocus: true,
          maxLength: 4000,
          minLines: 1,
          maxLines: 5,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (text == null || text.isEmpty || text == message['text']) return;
    try {
      final updated = object(
        await widget.api.request('PATCH', '/api/messages/${message['id']}', {
          'text': text,
        }),
      );
      _replaceMessage(updated);
    } catch (value) {
      _show(value.toString());
    }
  }

  @override
  Future<void> _forwardMessage(Json message) async {
    var searchQuery = '';
    var busy = false;
    var failure = '';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final needle = searchQuery.trim().toLowerCase();
          final destinations = conversations
              .where(
                (room) =>
                    room['blockedByMe'] != true &&
                    room['blockedByOther'] != true &&
                    (room['name']?.toString() ?? '').toLowerCase().contains(
                      needle,
                    ),
              )
              .toList();

          Future<void> send(Json destination) async {
            if (busy || message['deleted'] == true) return;
            refreshSheet(() {
              busy = true;
              failure = '';
            });
            try {
              final attachments = <Json>[];
              for (final item in objects(message['attachments'])) {
                final bytes = await widget.api.downloadForForward(item);
                final name = item['name']?.toString() ?? 'attachment';
                final type =
                    item['contentType']?.toString() ??
                    lookupMimeType(name, headerBytes: bytes) ??
                    'application/octet-stream';
                attachments.add(
                  await widget.api.upload('chat', name, type, bytes),
                );
              }
              await widget.api.request(
                'POST',
                '/api/conversations/${destination['id']}/messages',
                {
                  'clientId': DateTime.now().microsecondsSinceEpoch.toString(),
                  'text': message['text']?.toString() ?? '',
                  'forwarded': true,
                  'attachments': attachments,
                },
              );
              if (!sheetContext.mounted) return;
              Navigator.pop(sheetContext);
              _show('Đã chuyển tiếp đến ${destination['name']}.');
              unawaited(_refresh());
            } catch (error) {
              if (sheetContext.mounted) {
                refreshSheet(() => failure = error.toString());
              }
            } finally {
              if (sheetContext.mounted) refreshSheet(() => busy = false);
            }
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom
                  .clamp(0.0, MediaQuery.sizeOf(sheetContext).height * .32)
                  .toDouble(),
            ),
            child: SizedBox(
              height:
                  (MediaQuery.sizeOf(sheetContext).height -
                      MediaQuery.viewInsetsOf(sheetContext).bottom
                          .clamp(
                            0.0,
                            MediaQuery.sizeOf(sheetContext).height * .32,
                          )
                          .toDouble()) *
                  .7,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Chuyển tiếp tin nhắn',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: socoNavy,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 3, 18, 12),
                    child: Text(
                      message['text']?.toString().isNotEmpty == true
                          ? message['text'].toString()
                          : 'Tin nhắn có tệp đính kèm',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: socoMuted),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      autofocus: true,
                      onChanged: (value) =>
                          refreshSheet(() => searchQuery = value),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded),
                        hintText: 'Tìm cá nhân hoặc nhóm',
                      ),
                    ),
                  ),
                  if (failure.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        failure,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      itemCount: destinations.length,
                      itemBuilder: (_, index) {
                        final room = destinations[index];
                        return ListTile(
                          enabled: !busy,
                          leading: UserAvatar(
                            name: room['name']?.toString() ?? '',
                            username: room['otherUsername']?.toString(),
                            group: room['type'] == 'group',
                            size: 43,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                          title: Text(
                            room['name']?.toString() ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            room['type'] == 'group' ? 'Nhóm' : 'Cá nhân',
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_rounded,
                            color: socoBlue,
                          ),
                          onTap: () => send(room),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _newDirect() async {
    final controller = TextEditingController();
    final username = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tạo chat riêng'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Username',
            prefixText: '@',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (username == null || username.isEmpty) return;
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': username.replaceFirst('@', ''),
        }),
      );
      await _refresh();
      await _loadMessages(room);
    } catch (value) {
      _show(value.toString());
    }
  }

  Future<void> _newChat() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: const Text('Chat riêng'),
              subtitle: const Text('Nhắn tin trực tiếp bằng username'),
              onTap: () => Navigator.pop(context, 'direct'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: const Text('Tạo nhóm'),
              subtitle: const Text('Chọn bạn bè và bắt đầu trò chuyện nhóm'),
              onTap: () => Navigator.pop(context, 'group'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || type == null) return;
    if (type == 'direct') {
      await _newDirect();
      return;
    }
    final room = await showCreateGroupDialog(context, widget.api);
    if (!mounted || room == null) return;
    await _refresh();
    await _openRoom(room);
  }

  @override
  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Future<void> _manageFolders({bool createOnly = false}) async {
    await _refreshFolders();
    if (!mounted) return;
    final choice = createOnly
        ? -1
        : await showChatChoiceSheet<int>(
            context,
            title: 'Thư mục hội thoại',
            options: [
              const ChatSheetChoice(
                value: -1,
                label: 'Tạo thư mục',
                leading: Icon(Icons.add_rounded, color: socoBlue),
              ),
              for (final category in _folderCategories)
                ChatSheetChoice(
                  value: (category['id'] as num).toInt(),
                  label: category['name'].toString(),
                  leading: const Icon(Icons.folder_outlined, color: socoBlue),
                ),
            ],
          );
    if (!mounted || choice == null) return;
    final category = _folderCategories
        .where((c) => c['id'] == choice)
        .firstOrNull;
    var name = category?['name']?.toString() ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(category == null ? 'Tạo thư mục' : 'Sửa thư mục'),
        content: TextFormField(
          initialValue: name,
          onChanged: (value) => name = value,
          maxLength: 40,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tên thư mục'),
        ),
        actions: [
          if (category != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Xóa'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () {
              if (name.trim().isNotEmpty) {
                Navigator.pop(context, 'save');
              }
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    name = name.trim();
    if (!mounted || result == null) return;
    try {
      if (result == 'delete') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Xóa thư mục?'),
            content: const Text('Các hội thoại vẫn được giữ lại.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Hủy'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Xóa'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        await widget.api.request(
          'DELETE',
          '/api/conversation-categories/$choice',
        );
      } else {
        await widget.api.request(
          category == null ? 'POST' : 'PUT',
          category == null
              ? '/api/conversation-categories'
              : '/api/conversation-categories/$choice',
          {'name': name, 'color': category?['color'] ?? 'blue'},
        );
      }
      await _refreshFolderInbox();
    } catch (error) {
      if (mounted) _show('Không cập nhật được thư mục: $error');
    }
  }

  @override
  Future<void> _editChannelField(Json room, Json channel, String field) async {
    final channelId = (channel['id'] as num?)?.toInt();
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null || channelId == null || channelId == 0) return;
    final name = field == 'name';
    final controller = TextEditingController(
      text: channel[field]?.toString() ?? '',
    );
    final route = DialogRoute<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(name ? 'Đổi tên kênh' : 'Sửa chủ đề kênh'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: name ? 80 : 500,
          decoration: InputDecoration(
            labelText: name ? 'Tên kênh' : 'Chủ đề kênh',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    final value = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    controller.dispose();
    if (value == null ||
        (name && value.isEmpty) ||
        value == channel[field]?.toString()) {
      return;
    }
    try {
      await widget.api
          .request('PATCH', '/api/conversations/$roomId/channels/$channelId', {
            'name': name ? value : channel['name'],
            'description': name ? channel['description'] ?? '' : value,
          });
      await _reloadGroupChannels(roomId);
      _show(name ? 'Đã đổi tên kênh.' : 'Đã sửa chủ đề kênh.');
    } catch (error) {
      _show('Không cập nhật được kênh: $error');
    }
  }

  @override
  Future<void> _deleteChannel(Json room, Json channel) async {
    final roomId = (room['id'] as num?)?.toInt();
    final channelId = (channel['id'] as num?)?.toInt();
    if (roomId == null || channelId == null || channelId == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa kênh?'),
        content: Text(
          'Xóa kênh "${channel['name']}"? Thành viên sẽ không còn thấy kênh này.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa kênh', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.request(
        'DELETE',
        '/api/conversations/$roomId/channels/$channelId',
      );
      if (!mounted) return;
      _invalidateChannelWarm();
      _closeConversation();
      setState(() => selectedChannelId = 0);
      await _reloadGroupChannels(roomId);
      _show('Đã xóa kênh.');
    } catch (error) {
      _show('Không xóa được kênh: $error');
    }
  }

  Widget _topicGroupHeader(Json room) {
    final canCreate =
        _topicPermissionRoom == room['id'] &&
        _topicPermissionEpoch == widget.api.generation &&
        _canCreateTopic;
    return Material(
      color: Colors.white,
      child: Container(
        key: const ValueKey('topic-group-header'),
        constraints: const BoxConstraints(minHeight: 55),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFE8E8E8))),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('topic-group-back'),
              tooltip: tr(context, 'inbox.topicBack'),
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: socoText,
              ),
              onPressed: () {
                if (_topicSearchOpen) {
                  _topicSearchFocus.unfocus();
                  setState(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                } else {
                  _leaveTopicPicker();
                }
              },
              icon: const Icon(Icons.arrow_back_rounded, size: 23),
            ),
            if (_topicSearchOpen)
              Expanded(
                child: MobileHeaderSearchField(
                  inputKey: const ValueKey('mobile-channel-search'),
                  controller: channelSearchController,
                  focusNode: _topicSearchFocus,
                  onChanged: (_) => setState(() {}),
                ),
              )
            else ...[
              ConversationAvatarView(
                room: room,
                size: 40,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () => _openGroupSettings(room),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room['name']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: socoText,
                        ),
                      ),
                      Text(
                        "${room['memberCount'] ?? 0} ${tr(context, 'inbox.topicMembers')}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: socoMuted),
                      ),
                    ],
                  ),
                ),
              ),
              MobileSearchAction(
                key: const ValueKey('channel-search-open'),
                onPressed: () {
                  setState(() => _topicSearchOpen = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _topicSearchOpen) {
                      _topicSearchFocus.requestFocus();
                    }
                  });
                },
              ),
              MobileHeaderMenu(
                key: const ValueKey('topic-group-menu'),
                tooltip: tr(context, 'inbox.topicMenu'),
                title: tr(context, 'inbox.topicMenu'),
                onSelected: (action) {
                  if (action == 'general') _openChannel(0);
                  if (action == 'create' && canCreate) {
                    _createGroupChannel(room);
                  }
                  if (action == 'settings') _openGroupSettings(room);
                },
                items: [
                  MobileHeaderMenuItem(
                    'general',
                    tr(context, 'inbox.topicOpenGeneral'),
                    Icons.forum_outlined,
                  ),
                  if (canCreate)
                    MobileHeaderMenuItem(
                      'create',
                      tr(context, 'inbox.topicCreate'),
                      Icons.add_rounded,
                    ),
                  MobileHeaderMenuItem(
                    'settings',
                    tr(context, 'inbox.topicSettings'),
                    Icons.settings_outlined,
                  ),
                ],
              ),
            ],
            if (_topicSearchOpen)
              IconButton(
                key: const ValueKey('channel-search-close'),
                tooltip: tr(context, 'common.close'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                ),
                onPressed: () {
                  _topicSearchFocus.unfocus();
                  setState(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                },
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Future<void> _createGroupChannel(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    // The dialog owns its controllers so they outlive the closing animation.
    final details = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _CreateChannelDialog(),
    );
    if (details == null || !mounted || !_isGroupSurface(roomId)) return;
    try {
      final created = object(
        await widget.api.request(
          'POST',
          '/api/conversations/$roomId/channels',
          details,
        ),
      );
      final id = (created['id'] as num?)?.toInt();
      _invalidateChannelWarm();
      await _reloadGroupChannels(roomId);
      if (!mounted || !_isGroupSurface(roomId)) return;
      if (id != null) {
        await _loadMessages({
          ...room,
          ...?(active ?? pickerGroup),
          'hasTopics': true,
        }, channelId: id);
      }
      _show('Đã tạo kênh hội thoại.');
    } catch (error) {
      _show('Không tạo được kênh: $error');
    }
  }

  @override
  Future<void> _clearConversationHistory(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa lịch sử trò chuyện?'),
        content: const Text(
          'Toàn bộ tin nhắn trong lịch sử của bạn sẽ bị xóa. '
          'Thao tác này không thể hoàn tác.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Xóa lịch sử',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      recentHistory.clear();
      await widget.api.request('DELETE', '/api/conversations/$roomId/history');
      if (!mounted) return;
      if (active?['id'] == roomId) {
        setState(() {
          messages = [];
          pinnedMessages = [];
          _resetPinPresentation();
          replyingTo = null;
        });
      }
      await _refresh();
      _show('Đã xóa lịch sử trò chuyện.');
    } catch (error) {
      _show('Không xóa được lịch sử trò chuyện: $error');
    }
  }

  @override
  Future<void> _showConversationExtras(Json room, {required bool board}) async {
    if (board) {
      await showGroupActivities(
        context,
        api: widget.api,
        roomId: (room['id'] as num).toInt(),
      );
      return;
    }
    try {
      final data = await widget.api.request(
        'GET',
        board
            ? '/api/conversations/${room['id']}/activities'
            : '/api/contacts/${room['otherUserId']}/common-groups',
      );
      final items = objects(board ? object(data)['activities'] : data);
      if (!mounted) return;
      String filter = 'all';
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => SafeArea(
            child: FractionallySizedBox(
              heightFactor: .72,
              child: Column(
                children: [
                  ChatSheetHeader(
                    title: board ? 'Bảng tin nhóm' : 'Nhóm chung',
                    onClose: () => Navigator.pop(ctx),
                  ),
                  if (board)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          for (final item in {
                            'all': 'Tất cả',
                            'poll': 'Bình chọn',
                            'note': 'Ghi chú',
                            'reminder': 'Nhắc hẹn',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(item.value),
                                selected: filter == item.key,
                                onSelected: (_) =>
                                    update(() => filter = item.key),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child:
                        items
                            .where(
                              (item) =>
                                  filter == 'all' || item['kind'] == filter,
                            )
                            .isEmpty
                        ? EmptyState(
                            icon: board
                                ? Icons.assignment_outlined
                                : Icons.groups_outlined,
                            title: board
                                ? 'Chưa có hoạt động'
                                : 'Không có nhóm chung',
                            description: board
                                ? 'Các bình chọn, ghi chú và nhắc hẹn sẽ hiển thị tại đây.'
                                : 'Những nhóm cả hai cùng tham gia sẽ hiển thị tại đây.',
                          )
                        : ListView(
                            children: [
                              for (final item in items.where(
                                (item) =>
                                    filter == 'all' || item['kind'] == filter,
                              ))
                                ListTile(
                                  leading: board
                                      ? Icon(switch (item['kind']) {
                                          'poll' => Icons.poll_outlined,
                                          'reminder' => Icons.event_outlined,
                                          _ => Icons.description_outlined,
                                        }, color: socoBlue)
                                      : ConversationAvatarView(
                                          room: {...item, 'type': 'group'},
                                          size: 42,
                                          fetchProfileImage: !widget.api.isDemo,
                                        ),
                                  title: Text(
                                    (board ? item['title'] : item['name'])
                                            ?.toString() ??
                                        '',
                                  ),
                                  subtitle: Text(
                                    board
                                        ? (item['body']?.toString() ?? '')
                                        : '${item['memberCount']} thành viên',
                                  ),
                                  trailing: board && item['pinnedAt'] != null
                                      ? const Icon(Icons.push_pin_outlined)
                                      : null,
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) _show('Không tải được dữ liệu: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.api.legacyChatScopeUpgrades.removeListener(_onLegacyChatScopeReady);
    unawaited(outboxChanges?.cancel());
    draftTimer?.cancel();
    retryTimer?.cancel();
    reconcileTimer?.cancel();
    _captureDraft();
    if (localReady &&
        !_legacyRebindPending &&
        !_preserveUnboundComposer &&
        localChat.current) {
      unawaited(localChat.persist().catchError((Object _) {}));
    }
    searchDebounce?.cancel();
    messageController.dispose();
    messageFocus.dispose();
    _topicSearchFocus.dispose();
    channelSearchController.dispose();
    _messageSearchFocus.dispose();
    messageSearchController.dispose();
    scrollController.removeListener(_syncMessageScroll);
    scrollController.dispose();
    showLatest.dispose();
    avatarScrollController.dispose();
    conversationListScrollController.dispose();
    railSplitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<Json>>(realtimeEventProvider, (previous, next) {
      if (next.hasValue && next.value != previous?.value) {
        _queueRealtime(next.value!);
      }
    });
    final topicPicker = _showTopicPickerHeader;
    if (topicPicker != _reportedTopicPicker) {
      _reportedTopicPicker = topicPicker;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _reportedTopicPicker == topicPicker &&
            _showTopicPickerHeader == topicPicker) {
          widget.onTopicPickerChanged?.call(topicPicker);
        }
      });
    }
    if (topicPicker && active == null) {
      final room = pickerGroup!;
      if (_topicPermissionRoom != room['id'] ||
          _topicPermissionEpoch != widget.api.generation) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && pickerGroup?['id'] == room['id']) {
            unawaited(_loadTopicPermission(room));
          }
        });
      }
    }
    final filtered = filterConversations(
      conversations,
      query: topicPicker ? '' : widget.query,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final split = constraints.maxWidth > 760;
        if (!split) {
          final width = constraints.maxWidth;
          const compactRailWidth = 72.0;
          return MobileSwipeBack(
            onBack: _closeConversation,
            conversationKey: active == null
                ? null
                : ValueKey('chat-${active!['id']}-$selectedChannelId'),
            conversation: active == null ? null : _conversationPane(),
            background: Column(
              children: [
                if (topicPicker)
                  _topicGroupHeader(pickerGroup!)
                else if (widget.mobileInboxHeaderBuilder != null) ...[
                  _mobileInboxHeaderSlot(),
                  if (widget.onOpenStories != null &&
                      !widget.mobileChromeHidden)
                    InboxStoriesStrip(onOpen: widget.onOpenStories!),
                ],
                Expanded(
                  child: MobileAvatarChannelSplit(
                    animation: railSplitController,
                    width: width,
                    compactRailWidth: compactRailWidth,
                    showChannels: pickerGroup != null,
                    avatarRail: _mobileConversationRail(filtered),
                    channelPicker: pickerGroup != null
                        ? _mobileChannelList()
                        : null,
                  ),
                ),
              ],
            ),
          );
        }
        return Row(
          children: [
            SizedBox(
              width: split ? 320 : constraints.maxWidth,
              child: _conversationList(filtered),
            ),
            if (split) ...[
              const VerticalDivider(width: 1),
              Expanded(
                child: active == null
                    ? const EmptyState(
                        icon: Icons.forum_outlined,
                        title: 'Kết nối không biên giới',
                        description:
                            'Chọn một cuộc trò chuyện để bắt đầu nhắn tin và dịch AI tự động.',
                      )
                    : _conversationPane(),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _mobileInboxHeaderSlot() {
    final height =
        mobileToolbarHeight + (widget.mobileHeaderSearching ? 0 : 60);
    final hidden = widget.mobileChromeHidden;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 540);
    return AnimatedContainer(
      key: const ValueKey('mobile-header-slot'),
      duration: duration,
      curve: Curves.easeInOutCubic,
      height: hidden ? 0 : height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: height,
          maxHeight: height,
          child: IgnorePointer(
            ignoring: hidden,
            child: ExcludeSemantics(
              excluding: hidden,
              child: AnimatedOpacity(
                duration: duration,
                curve: Curves.easeInOutCubic,
                opacity: hidden ? 0 : 1,
                child: widget.mobileInboxHeaderBuilder!(
                  pickerGroup != null && railExpandedTarget && active == null
                      ? _toggleAvatarSplit
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One-column mobile inbox: the same entry view shown by the PWA.
  /// Groups open the existing channel picker; direct contacts open their chat.
  Widget _mobileConversationRail(List<Json> filtered) {
    final secondaryLabel = Theme.of(context).colorScheme.onSurfaceVariant;
    final compactRail = pickerGroup != null && !railExpandedTarget;
    final folderFiltered = !compactRail && _railCategoryId != null;
    final visible =
        filterConversations(
              filtered,
              filter: compactRail ? ChatListFilter.all : roomFilter,
            )
            .where(
              (room) =>
                  compactRail ||
                  _railCategoryId == null ||
                  (((room['categoryId'] as num?)?.toInt() ?? 0) ==
                          _railCategoryId &&
                      (_folderIds == null || _folderIds!.contains(room['id']))),
            )
            .toList();

    final hiddenFilters =
        compactRail; // Vertical scroll only hides the main chrome.
    final visibleIndices = {
      for (var i = 0; i < visible.length; i++)
        'rail-room-${visible[i]['id']}': i,
    };
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          widget.onMobileScroll?.call(notification, 'chat-inbox');
        }
        return false;
      },
      child: MobileReverseScrollRegion(
        onReverseScroll: widget.onMobileReverseScroll,
        child: Material(
          color: compactRail ? const Color(0xFFF6F6F6) : Colors.white,
          child: Column(
            children: [
              AnimatedContainer(
                key: const ValueKey('mobile-filter-slot'),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 540),
                curve: Curves.easeInOutCubic,
                height: hiddenFilters ? 0 : 46,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minHeight: 46,
                    maxHeight: 46,
                    child: IgnorePointer(
                      ignoring: hiddenFilters,
                      child: ExcludeSemantics(
                        excluding: hiddenFilters,
                        child: AnimatedOpacity(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 540),
                          curve: Curves.easeInOutCubic,
                          opacity: hiddenFilters ? 0 : 1,
                          child: _mobileFolderTabs(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (!compactRail &&
                  _folderError.isNotEmpty &&
                  _railCategoryId != null)
                TextButton(
                  onPressed: () => _loadFolderPage(),
                  child: Text(_folderError),
                ),
              Expanded(
                child:
                    (loading && conversations.isEmpty) ||
                        (folderFiltered && _folderLoading && visible.isEmpty)
                    ? const Center(child: CircularProgressIndicator())
                    : error.isNotEmpty && conversations.isEmpty
                    ? EmptyState(
                        icon: Icons.cloud_off_outlined,
                        title: 'Không tải được hội thoại',
                        description: error,
                        action: FilledButton(
                          onPressed: _refresh,
                          child: const Text('Thử lại'),
                        ),
                      )
                    : GestureDetector(
                        onHorizontalDragEnd: !_showTopicPickerHeader
                            ? (details) =>
                                  _swipeFolder(details.primaryVelocity ?? 0)
                            : null,
                        child: RefreshIndicator(
                          onRefresh: _refreshFolderInbox,
                          child: ListView.builder(
                            key: const ValueKey('mobile-avatar-rail'),
                            controller: avatarScrollController,
                            // Clamp overscroll on both platforms: only the inbox
                            // viewport moves, never its search header or bottom tabs.
                            physics: const ClampingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            // The floating footer overlays the list by 72px.
                            // Reserve its clearance INSIDE the scroller, not as an
                            // additional blank app-shell/footer strip.
                            padding: const EdgeInsets.fromLTRB(0, 4, 0, 104),
                            itemCount:
                                (visible.isEmpty ? 1 : visible.length) +
                                ((folderFiltered
                                        ? _folderHasMore
                                        : hasMoreConversations)
                                    ? 1
                                    : 0),
                            findChildIndexCallback: (key) =>
                                key is ValueKey<String>
                                ? visibleIndices[key.value]
                                : null,
                            itemBuilder: (context, index) {
                              if (visible.isEmpty && index == 0) {
                                return const Padding(
                                  padding: EdgeInsets.only(top: 100),
                                  child: EmptyState(
                                    icon: Icons.forum_outlined,
                                    title: 'Không có hội thoại',
                                    description: 'Thử tìm kiếm theo tên.',
                                  ),
                                );
                              }
                              if (index >= visible.length) {
                                if (compactRail) {
                                  return Align(
                                    alignment: Alignment.centerLeft,
                                    child: SizedBox(
                                      width: 72,
                                      height: 48,
                                      child: IconButton(
                                        tooltip: 'Tải thêm hội thoại',
                                        onPressed: conversationLoadingMore
                                            ? null
                                            : _loadMoreConversations,
                                        icon: const Icon(
                                          Icons.more_horiz_rounded,
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return Center(
                                  child: TextButton(
                                    onPressed:
                                        (folderFiltered
                                            ? _folderLoading
                                            : conversationLoadingMore)
                                        ? null
                                        : folderFiltered
                                        ? () => _loadFolderPage(more: true)
                                        : _loadMoreConversations,
                                    child: Text(
                                      (folderFiltered
                                              ? _folderLoading
                                              : conversationLoadingMore)
                                          ? 'Đang tải thêm…'
                                          : 'Tải thêm hội thoại',
                                    ),
                                  ),
                                );
                              }
                              final room = visible[index];
                              final unread =
                                  (room['unreadCount'] as num?)?.toInt() ?? 0;
                              final pinned =
                                  room['pinnedAt']?.toString().isNotEmpty ==
                                  true;
                              final muted = room['muted'] == true;
                              final selected =
                                  pickerGroup?['id'] == room['id'] ||
                                  active?['id'] == room['id'];
                              final group = room['type'] == 'group';
                              final hasTopics =
                                  group && room['hasTopics'] == true;
                              final general = tr(context, 'inbox.general');
                              final legacyTopic =
                                  room['lastMessageTopic']?.toString() ?? '';
                              final names = room['topicNames'];
                              final topics = [
                                general,
                                if (names is List)
                                  ...names.whereType<String>().where(
                                    (name) => name.trim().isNotEmpty,
                                  )
                                else if (legacyTopic.isNotEmpty &&
                                    legacyTopic != general &&
                                    legacyTopic != 'Thảo luận chung')
                                  legacyTopic,
                              ].join(', ');
                              final sender =
                                  room['lastMessageSenderId'] ==
                                          widget.api.user['id'] &&
                                      room['lastMessageSenderId'] != null
                                  ? tr(context, 'inbox.you')
                                  : room['lastMessageSender']?.toString() ?? '';
                              final raw = room['lastMessage']?.toString() ?? '';
                              final preview = raw.isNotEmpty
                                  ? conversationMessagePreview(raw)
                                  : tr(
                                      context,
                                      group ? 'inbox.group' : 'inbox.start',
                                    );
                              final showBadge =
                                  unread > 0 || room['manualUnread'] == true;
                              // One full-width row in both split states. The shared
                              // viewport clips it without changing its height or avatar.
                              return InkWell(
                                key: ValueKey('rail-room-${room['id']}'),
                                onTap: () => _openRoom(room),
                                onLongPress: () => _roomActions(room),
                                child: Container(
                                  constraints: BoxConstraints(
                                    minHeight: hasTopics ? 73 : 66,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? socoSoftBlue
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          alignment: Alignment.center,
                                          children: [
                                            ConversationAvatarView(
                                              room: room,
                                              size: 48,
                                              fetchProfileImage:
                                                  !widget.api.isDemo,
                                            ),
                                            if (showBadge)
                                              Positioned(
                                                right: -6,
                                                bottom: -3,
                                                child: IgnorePointer(
                                                  child: AnimatedOpacity(
                                                    duration:
                                                        MediaQuery.disableAnimationsOf(
                                                          context,
                                                        )
                                                        ? Duration.zero
                                                        : const Duration(
                                                            milliseconds: 120,
                                                          ),
                                                    opacity: compactRail
                                                        ? 1
                                                        : 0,
                                                    child: _inboxBadge(
                                                      unread,
                                                      muted,
                                                      railBadge: true,
                                                      key: compactRail
                                                          ? ValueKey(
                                                              'rail-unread-${room['id']}',
                                                            )
                                                          : null,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: ExcludeSemantics(
                                          excluding: compactRail,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              LayoutBuilder(
                                                builder: (context, bounds) => Row(
                                                  children: [
                                                    Expanded(
                                                      child: Row(
                                                        children: [
                                                          Flexible(
                                                            child: Text(
                                                              room['name']
                                                                      ?.toString() ??
                                                                  '',
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 15,
                                                                height: 1.2,
                                                                fontWeight:
                                                                    unread > 0
                                                                    ? FontWeight
                                                                          .w700
                                                                    : FontWeight
                                                                          .w600,
                                                                color: socoText,
                                                              ),
                                                            ),
                                                          ),
                                                          if (muted) ...[
                                                            const SizedBox(
                                                              width: 4,
                                                            ),
                                                            const Icon(
                                                              Icons
                                                                  .notifications_off_outlined,
                                                              size: 14,
                                                              color: socoMuted,
                                                            ),
                                                          ],
                                                          if (pinned) ...[
                                                            const SizedBox(
                                                              width: 3,
                                                            ),
                                                            const Icon(
                                                              Icons
                                                                  .push_pin_rounded,
                                                              size: 13,
                                                              color: socoMuted,
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    ConstrainedBox(
                                                      // Large text keeps the timestamp to half the row.
                                                      constraints:
                                                          BoxConstraints(
                                                            maxWidth:
                                                                bounds
                                                                    .maxWidth *
                                                                .5,
                                                          ),
                                                      child: Text(
                                                        conversationPreviewTime(
                                                          room['lastMessageAt'],
                                                          locale:
                                                              UiTranslations.localeOf(
                                                                context,
                                                              ),
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: secondaryLabel,
                                                          fontSize: 12,
                                                          height: 1.2,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              if (hasTopics) ...[
                                                Row(
                                                  children: [
                                                    const Icon(
                                                      Icons.tag_rounded,
                                                      size: 15,
                                                      color: socoMuted,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Expanded(
                                                      child: Text(
                                                        topics,
                                                        key: ValueKey(
                                                          'rail-topic-${room['id']}',
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          height: 1.2,
                                                          color: secondaryLabel,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                              ],
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text.rich(
                                                      TextSpan(
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          height: 1.2,
                                                          color: secondaryLabel,
                                                        ),
                                                        children: [
                                                          if (sender
                                                                  .isNotEmpty &&
                                                              raw.isNotEmpty)
                                                            TextSpan(
                                                              text: '$sender: ',
                                                              style: const TextStyle(
                                                                color: socoText,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                          TextSpan(
                                                            text: preview,
                                                          ),
                                                        ],
                                                      ),
                                                      key: ValueKey(
                                                        'rail-preview-${room['id']}',
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (showBadge) ...[
                                        const SizedBox(width: 6),
                                        _inboxBadge(
                                          unread,
                                          muted,
                                          key: compactRail
                                              ? null
                                              : ValueKey(
                                                  'rail-unread-${room['id']}',
                                                ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mobileChannelList() => NotificationListener<ScrollNotification>(
    onNotification: (notification) {
      if (notification.depth == 0) {
        widget.onMobileScroll?.call(notification, 'chat-channels');
      }
      return false;
    },
    child: MobileReverseScrollRegion(
      onReverseScroll: widget.onMobileReverseScroll,
      child: MobileChannelPicker(
        key: ValueKey(pickerGroup!['id']),
        group: pickerGroup!,
        currentUserId: (widget.api.user['id'] as num?)?.toInt(),
        channels: channels,
        generalChannel: generalChannel,
        searchController: channelSearchController,
        loading: channelsLoading,
        selectedId: selectedChannelId,
        onSearchChanged: () => setState(() {}),
        onSelect: _openChannel,
        canCreate:
            _topicPermissionRoom == pickerGroup?['id'] &&
            _topicPermissionEpoch == widget.api.generation &&
            _canCreateTopic,
        onCreate: () {
          final group = pickerGroup;
          if (group != null) unawaited(_createGroupChannel(group));
        },
      ),
    ),
  );

  Widget _conversationList(List<Json> filtered) {
    return ColoredBox(
      color: Colors.white,
      child: Column(
        children: [
          SectionHeading(
            eyebrow: 'TIN NHẮN',
            title: 'Trò chuyện',
            description:
                '${conversations.length} cuộc trò chuyện · Kết nối không biên giới',
            action: TextButton.icon(
              key: const ValueKey('connect-action'),
              onPressed: _newChat,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF2A58C9),
                backgroundColor: const Color(0xFFEDF3FF),
                minimumSize: const Size(0, 39),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFFDCE6FF)),
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_outward_rounded, size: 15),
              label: const Text(
                'Kết nối',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (loading && conversations.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (error.isNotEmpty && conversations.isEmpty)
            Expanded(
              child: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Chưa kết nối được',
                description: error,
                action: FilledButton(
                  onPressed: _refresh,
                  child: const Text('Thử lại'),
                ),
              ),
            )
          else if (filtered.isEmpty)
            const Expanded(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Không tìm thấy cuộc trò chuyện',
                description: 'Thử tìm bằng tên hoặc nội dung khác.',
              ),
            )
          else
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.builder(
                  controller: conversationListScrollController,
                  padding: const EdgeInsets.fromLTRB(9, 0, 9, 12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final room = filtered[index];
                    final sender =
                        room['lastMessageSenderId'] != null &&
                            room['lastMessageSenderId'] == widget.api.user['id']
                        ? tr(context, 'inbox.you')
                        : room['lastMessageSender']?.toString() ?? '';
                    final selected = active?['id'] == room['id'];
                    final unread = (room['unreadCount'] as num?)?.toInt() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        child: Ink(
                          decoration: BoxDecoration(
                            gradient: selected
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFFEDF3FF),
                                      Color(0xFFF7F5FF),
                                    ],
                                  )
                                : null,
                            border: selected
                                ? const Border(
                                    left: BorderSide(color: socoBlue, width: 3),
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: InkWell(
                            onTap: () => _loadMessages(room),
                            borderRadius: BorderRadius.circular(16),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 72),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                                child: Row(
                                  children: [
                                    ConversationAvatarView(
                                      room: room,
                                      api: widget.api,
                                      size: 52,
                                      fetchProfileImage: !widget.api.isDemo,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Container(
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: Color(0xFFEEF1F8),
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room['name']?.toString() ??
                                                        '',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: socoNavy,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  conversationPreviewTime(
                                                    room['lastMessageAt'],
                                                    locale:
                                                        UiTranslations.localeOf(
                                                          context,
                                                        ),
                                                  ),
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room['lastMessage']
                                                                ?.toString()
                                                                .isNotEmpty ==
                                                            true
                                                        ? '${sender.isNotEmpty ? '$sender: ' : ''}${conversationMessagePreview(room['lastMessage'].toString())}'
                                                        : room['type'] ==
                                                              'group'
                                                        ? '${room['memberCount']} thành viên'
                                                        : 'Bắt đầu trò chuyện',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(
                                                      context,
                                                    ).textTheme.bodySmall,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (unread > 0 ||
                                        room['manualUnread'] == true) ...[
                                      const SizedBox(width: 6),
                                      _inboxBadge(
                                        unread,
                                        room['muted'] == true,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _messageSearchPanel() {
    final participants = <String, String>{};
    for (final message in messages) {
      final id = message['senderId']?.toString() ?? '';
      if (id.isNotEmpty) {
        participants.putIfAbsent(
          id,
          () =>
              message['sender']?.toString() ??
              tr(context, 'chat.find.unknownSender').replaceFirst('{id}', id),
        );
      }
    }
    final scheme = Theme.of(context).colorScheme;
    final filterShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: scheme.outlineVariant),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Material(
                  color: scheme.surfaceContainerLow,
                  shape: filterShape,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        key: const ValueKey('conversation-search-sender'),
                        isExpanded: true,
                        value: searchSenderId,
                        style: TextStyle(color: scheme.onSurface, fontSize: 13),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr(context, 'chat.find.allSenders')),
                          ),
                          for (final entry in participants.entries)
                            DropdownMenuItem<String?>(
                              value: entry.key,
                              child: Text(
                                entry.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          setState(() => searchSenderId = value);
                          _scheduleMessageSearch();
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: OutlinedButton.icon(
                  key: const ValueKey('conversation-search-date'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: scheme.onSurface,
                    backgroundColor: scheme.surfaceContainerLow,
                    side: BorderSide(color: scheme.outlineVariant),
                    shape: filterShape,
                  ),
                  onPressed: () async {
                    final selection = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      initialDateRange: searchDates,
                      helpText: tr(context, 'chat.find.calendarTitle'),
                    );
                    if (selection != null && mounted) {
                      setState(() => searchDates = selection);
                      _scheduleMessageSearch();
                    }
                  },
                  icon: const Icon(Icons.calendar_month_outlined, size: 17),
                  label: Text(
                    searchDates == null
                        ? tr(context, 'chat.find.period')
                        : '${searchDates!.start.day}/${searchDates!.start.month}'
                              ' – ${searchDates!.end.day}/${searchDates!.end.month}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (searchDates != null)
                IconButton(
                  tooltip: tr(context, 'chat.find.clearDates'),
                  onPressed: () {
                    setState(() => searchDates = null);
                    _scheduleMessageSearch();
                  },
                  icon: const Icon(Icons.close_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              tr(
                context,
                'chat.find.count',
              ).replaceFirst('{count}', _filteredMessages().length.toString()),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
            ),
          ),
          if (searchLoading) const LinearProgressIndicator(minHeight: 2),
          if (searchError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                searchError,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ),
          if (searchHasMore)
            TextButton.icon(
              onPressed: searchLoading ? null : _loadMoreMessageSearch,
              icon: const Icon(Icons.expand_more_rounded, size: 17),
              label: Text(tr(context, 'chat.find.loadMore')),
            ),
        ],
      ),
    );
  }

  Widget _conversationPane() {
    final room = active!;
    final visibleMessages = _timelineRows(_filteredMessages());
    final groupSnapshot = room['type'] == 'group'
        ? ref
              .watch(groupActivitySnapshotProvider((room['id'] as num).toInt()))
              .value
        : null;
    final activities = objects(groupSnapshot?['activities']);
    final activityEvents = objects(groupSnapshot?['events']);
    final pinnedActivities = activities
        .where(
          (item) =>
              item['pinnedAt'] != null &&
              item['pinnedAt'].toString().isNotEmpty,
        )
        .toList();
    final selectedChannel = selectedChannelId == 0
        ? null
        : channels.where((item) => item['id'] == selectedChannelId).firstOrNull;
    final activeChannel = selectedChannelId == 0
        ? (room['hasTopics'] == true
              ? tr(context, 'inbox.general')
              : room['name']?.toString() ?? '')
        : selectedChannel?['name']?.toString() ?? 'Kênh';
    final channelTopic =
        selectedChannel?['description']?.toString().trim() ?? '';
    final groupSubtitle = selectedChannelId == 0
        ? '${room['memberCount'] ?? 0} thành viên'
        : channelTopic.isNotEmpty
        ? channelTopic
        : 'Thuộc nhóm ${room['name'] ?? ''}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth <= 760;
        final veryNarrow = constraints.maxWidth <= 360;
        final actionGap = compact ? (veryNarrow ? 2.0 : 3.0) : 6.0;
        return ColoredBox(
          color:
              _ChatConversationSettings._wallpapers[room['wallpaper']] ??
              _ChatConversationSettings._defaultWallpaper,
          child: Column(
            children: [
              Container(
                key: const ValueKey('conversation-header'),
                constraints: BoxConstraints(minHeight: compact ? 58 : 74),
                padding: EdgeInsets.only(
                  left: compact ? SocoTokens.space1 : 14,
                  right: compact ? SocoTokens.space2 : 14,
                ),
                child: searchingMessages
                    ? Row(
                        children: [
                          MobileSearchAction(
                            back: true,
                            onPressed: () {
                              setState(() {
                                searchingMessages = false;
                                messageSearchController.clear();
                                searchSenderId = null;
                                searchDates = null;
                              });
                              _scheduleMessageSearch();
                            },
                          ),
                          Expanded(
                            child: MobileHeaderSearchField(
                              inputKey: const ValueKey(
                                'conversation-message-search',
                              ),
                              controller: messageSearchController,
                              inConversation: compact,
                              focusNode: _messageSearchFocus,
                              onChanged: (_) {
                                setState(() {});
                                _scheduleMessageSearch();
                              },
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          if (compact) ...[
                            IconButton(
                              tooltip: 'Quay lại',
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: socoBlue,
                                fixedSize: const Size.square(SocoTokens.touch),
                                minimumSize: const Size.square(
                                  SocoTokens.touch,
                                ),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: const CircleBorder(),
                              ),
                              onPressed: _closeConversation,
                              // Enlarge the touch target without painting a larger circle.
                              icon: SizedBox.square(
                                dimension: 38,
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    color: socoSoftBlue,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Transform.translate(
                                      offset: const Offset(1, 0),
                                      child: const AppIcon(
                                        LucideIcons.chevronLeft,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          Expanded(
                            child: Tooltip(
                              message: room['type'] == 'group'
                                  ? selectedChannelId == 0
                                        ? 'Thông tin nhóm'
                                        : 'Thông tin kênh'
                                  : 'Thông tin hội thoại',
                              child: InkWell(
                                key: const ValueKey('chat-more-actions'),
                                borderRadius: BorderRadius.circular(
                                  SocoTokens.radiusMd,
                                ),
                                onTap: () => _showConversationInformation(room),
                                child: Row(
                                  children: [
                                    room['type'] == 'group' &&
                                            selectedChannelId != 0
                                        ? UserAvatar(
                                            name: activeChannel,
                                            imageUrl:
                                                selectedChannel?['avatarUrl']
                                                    ?.toString(),
                                            size: compact ? 40 : 42,
                                            group: true,
                                            fetchProfileImage: false,
                                          )
                                        : ConversationAvatarView(
                                            room: room,
                                            api: widget.api,
                                            size: compact ? 40 : 42,
                                            fetchProfileImage:
                                                !widget.api.isDemo,
                                          ),
                                    SizedBox(width: compact ? 10 : 11),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            room['type'] == 'group'
                                                ? activeChannel
                                                : room['name']?.toString() ??
                                                      '',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: socoNavy,
                                              fontSize: compact ? 17 : 16,
                                              height: compact ? 1.2 : null,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            room['type'] == 'group'
                                                ? groupSubtitle
                                                : room['online'] == true
                                                ? (compact
                                                      ? 'Đang hoạt động'
                                                      : '● Đang hoạt động')
                                                : 'Chat riêng',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  fontSize: compact ? 12 : null,
                                                  height: compact ? 1.4 : null,
                                                  fontWeight: compact
                                                      ? FontWeight.w600
                                                      : null,
                                                  color:
                                                      compact &&
                                                          room['type'] !=
                                                              'group' &&
                                                          room['online'] == true
                                                      ? const Color(0xFF16A34A)
                                                      : null,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          _chatAction(
                            tooltip: 'Gọi thoại',
                            compact: compact,
                            veryNarrow: veryNarrow,
                            onPressed: () => showCallSurface(
                              context,
                              api: widget.api,
                              conversation: room,
                              video: false,
                            ),
                            icon: LucideIcons.phone,
                          ),
                          SizedBox(width: actionGap),
                          _chatAction(
                            tooltip: 'Gọi video',
                            compact: compact,
                            veryNarrow: veryNarrow,
                            onPressed: () => showCallSurface(
                              context,
                              api: widget.api,
                              conversation: room,
                              video: true,
                            ),
                            icon: LucideIcons.video,
                          ),
                          SizedBox(width: actionGap),
                          _chatAction(
                            tooltip: room['type'] == 'group'
                                ? 'Cài đặt nhóm'
                                : 'Thông tin hội thoại',
                            compact: compact,
                            veryNarrow: veryNarrow,
                            onPressed: () => _showConversationInformation(room),
                            icon: LucideIcons.ellipsis,
                          ),
                          SizedBox(width: actionGap),
                          if (!compact) ...[
                            _chatAction(
                              tooltip: searchingMessages
                                  ? 'Đóng tìm kiếm'
                                  : 'Tìm tin nhắn',
                              compact: compact,
                              veryNarrow: veryNarrow,
                              onPressed: () {
                                setState(() {
                                  searchingMessages = !searchingMessages;
                                  if (!searchingMessages) {
                                    messageSearchController.clear();
                                    searchSenderId = null;
                                    searchDates = null;
                                  }
                                });
                                _scheduleMessageSearch();
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted && searchingMessages) {
                                    _messageSearchFocus.requestFocus();
                                  }
                                });
                              },
                              icon: searchingMessages
                                  ? LucideIcons.x
                                  : LucideIcons.search,
                            ),
                            SizedBox(width: actionGap),
                            _chatAction(
                              key: const ValueKey('chat-translation-action'),
                              tooltip: tr(
                                context,
                                'chat.translationSettingsTitle',
                              ),
                              compact: compact,
                              veryNarrow: veryNarrow,
                              onPressed: _showTranslationSettings,
                              icon: LucideIcons.languages,
                            ),
                            SizedBox(width: actionGap),
                          ],
                        ],
                      ),
              ),
              if (room['type'] == 'direct' &&
                  (_friendRelationship != 'accepted' || friendError.isNotEmpty))
                _friendBar(),
              if (searchingMessages) _messageSearchPanel(),
              _pinnedPanel(constraints.maxHeight),
              if (pinnedActivities.isNotEmpty)
                Material(
                  color: Colors.white,
                  child: ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.push_pin_outlined,
                      color: socoBlue,
                    ),
                    title: Text(
                      pinnedActivities.first['body']?.toString().isNotEmpty ==
                              true
                          ? pinnedActivities.first['body'].toString()
                          : activityLabel(
                              pinnedActivities.first['kind'].toString(),
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${pinnedActivities.length} hoạt động đã ghim',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showGroupActivities(
                      context,
                      api: widget.api,
                      roomId: (room['id'] as num).toInt(),
                      focusId: (pinnedActivities.first['id'] as num).toInt(),
                    ),
                  ),
                ),
              Expanded(
                child: ColoredBox(
                  color: Colors.transparent,
                  child: loading && visibleMessages.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : visibleMessages.isEmpty && activityEvents.isEmpty
                      ? LayoutBuilder(
                          builder: (context, constraints) =>
                              SingleChildScrollView(
                                primary: false,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: constraints.maxHeight,
                                  ),
                                  child: EmptyState(
                                    icon: searchingMessages
                                        ? Icons.search_off_rounded
                                        : Icons.waving_hand_outlined,
                                    title: searchingMessages
                                        ? 'Không tìm thấy tin nhắn'
                                        : 'Bắt đầu trò chuyện',
                                    description: searchingMessages
                                        ? 'Thử thay đổi từ khóa hoặc bộ lọc.'
                                        : 'Gửi tin nhắn đầu tiên ngay bây giờ.',
                                  ),
                                ),
                              ),
                        )
                      : StoryReplyPreviewScope(
                          ids:
                              visibleMessages
                                  .map(messageStoryReplyId)
                                  .whereType<int>()
                                  .toSet()
                                  .toList()
                                ..sort(),
                          enabled:
                              chatVisible &&
                              room['type'] == 'direct' &&
                              !conversationBlocked,
                          scopeKey:
                              '${widget.api.generation}:${room['id']}:$selectedChannelId:$historyCacheRevision',
                          load: (ids) =>
                              readStoryReplyReferences(widget.api, ids),
                          onOpen: (story) =>
                              _openStoryReference(story, room['id']),
                          child: _messageTimeline(
                            visibleMessages,
                            activities: activities,
                            events: searchingMessages
                                ? const []
                                : activityEvents,
                          ),
                        ),
                ),
              ),
              _composer(availableHeight: constraints.maxHeight),
            ],
          ),
        );
      },
    );
  }

  Widget _messageTimeline(
    List<Json> rows, {
    List<Json> activities = const [],
    List<Json> events = const [],
  }) {
    final byId = {for (final activity in activities) activity['id']: activity};
    final ordered =
        [
          ...events.where((event) => byId.containsKey(event['activityId'])),
          if (!searchingMessages)
            for (final pin in _channelPins)
              if (DateTime.tryParse(pin['pinnedAt']?.toString() ?? '') != null)
                {
                  'kind': 'message.pinned',
                  'createdAt': pin['pinnedAt'],
                  'message': object(pin['message']),
                  'actorId': pin['pinnedById'],
                  'actorUsername': pin['pinnedByUsername'],
                  'actorDisplayName': pin['pinnedByDisplayName'],
                },
        ]..sort(
          (a, b) => (a['createdAt']?.toString() ?? '').compareTo(
            b['createdAt']?.toString() ?? '',
          ),
        );
    final beforeEvents = <dynamic, List<Json>>{};
    var cursor = 0;
    for (final row in rows) {
      final time = DateTime.tryParse(row['createdAt']?.toString() ?? '');
      if (time == null) continue;
      while (cursor < ordered.length) {
        final event = ordered[cursor];
        final stamp = DateTime.tryParse(event['createdAt']?.toString() ?? '');
        if (stamp == null) {
          cursor++;
          continue;
        }
        if (stamp.isAfter(time)) break;
        beforeEvents.putIfAbsent(row['id'], () => []).add(event);
        cursor++;
      }
    }
    final tail = ordered.skip(cursor).toList();
    Widget activityMarker(Json event) {
      if (event['kind'] == 'message.pinned') {
        final message = object(event['message']);
        final actorId = event['actorId'];
        final hasActor =
            actorId != null ||
            (event['actorUsername']?.toString().isNotEmpty ?? false) ||
            (event['actorDisplayName']?.toString().isNotEmpty ?? false);
        final actor = hasActor
            ? _replyAuthor({
                'senderId': actorId,
                'sender': event['actorUsername'],
                'senderDisplayName': event['actorDisplayName'],
              })
            : null;
        final vi = _composerLocale() == 'vi';
        final label = vi
            ? (actor == null
                  ? 'Đã ghim một tin nhắn'
                  : '$actor đã ghim một tin nhắn')
            : (actor == null
                  ? 'A message was pinned'
                  : '$actor pinned a message');
        return Center(
          child: TextButton.icon(
            key: ValueKey('pin-event-${message['id']}'),
            onPressed: _pinJumpLoading
                ? null
                : () => _jumpToPinnedMessage(message),
            style: TextButton.styleFrom(
              foregroundColor: socoMuted,
              textStyle: const TextStyle(fontSize: 12),
            ),
            icon: const Icon(Icons.push_pin_rounded, size: 13),
            label: Text(label, textAlign: TextAlign.center),
          ),
        );
      }
      final activity = byId[event['activityId']]!;
      final label = activityLabel(activity['kind']?.toString() ?? '');
      final verb = event['kind'] == 'created'
          ? 'đã tạo'
          : event['kind'] == 'voted'
          ? 'đã bình chọn trong'
          : 'đã thay đổi bình chọn trong';
      return Center(
        child: TextButton.icon(
          key: ValueKey('group-event-${event['id']}'),
          icon: const Icon(Icons.assignment_outlined, size: 17),
          label: Text(
            '${event['actorName'] ?? ''} $verb $label · ${activity['body'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: () => showGroupActivities(
            context,
            api: widget.api,
            roomId: (active!['id'] as num).toInt(),
            focusId: (activity['id'] as num).toInt(),
          ),
        ),
      );
    }

    Widget tailEvents() =>
        Column(children: [for (final event in tail) activityMarker(event)]);
    final anchor = centeredTimeline
        ? rows.indexWhere((m) => m['id'] == _timelineAnchor)
        : -1;
    final centered = anchor >= 0;
    final indices = {
      for (var i = 0; i < rows.length; i++) _timelineKey(rows[i]): i,
    };
    bool joins(Json? earlier, Json? later) {
      if (earlier == null ||
          later == null ||
          earlier['senderId'] != later['senderId'] ||
          later['replyToMessageId'] != null ||
          later['id'] == messageGapBefore ||
          later['id'] == unreadMessageId ||
          (beforeEvents[later['id']]?.isNotEmpty ?? false)) {
        return false;
      }
      final a = DateTime.tryParse(
        earlier['createdAt']?.toString() ?? '',
      )?.toLocal();
      final b = DateTime.tryParse(
        later['createdAt']?.toString() ?? '',
      )?.toLocal();
      if (a == null || b == null || !DateUtils.isSameDay(a, b)) return false;
      final d = b.difference(a);
      return !d.isNegative && d <= const Duration(minutes: 5);
    }

    String? dateLabel(Json message, Json? previous) {
      final date = DateTime.tryParse(
        message['createdAt']?.toString() ?? '',
      )?.toLocal();
      final prior = DateTime.tryParse(
        previous?['createdAt']?.toString() ?? '',
      )?.toLocal();
      if (date == null || DateUtils.isSameDay(date, prior)) return null;
      final now = DateTime.now();
      if (DateUtils.isSameDay(now, date)) return 'Hôm nay';
      if (DateUtils.isSameDay(
        DateTime(now.year, now.month, now.day - 1),
        date,
      )) {
        return 'Hôm qua';
      }
      return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    }

    Widget row(Json message, {bool marker = false}) {
      final index = indices[_timelineKey(message)]!;
      final previous = index > 0 ? rows[index - 1] : null;
      final next = index + 1 < rows.length ? rows[index + 1] : null;
      final day = dateLabel(message, previous);
      return Column(
        key: ValueKey(_timelineKey(message)),
        children: [
          if (message['id'] == messageGapBefore && !searchingMessages)
            TextButton(
              onPressed: gapLoading ? null : _loadMessageGap,
              child: Text(gapLoading ? 'Đang tải…' : 'Tải tin nhắn ở giữa'),
            ),
          if (day != null) _dayDivider(day),
          for (final event in beforeEvents[message['id']] ?? <Json>[])
            activityMarker(event),
          if (marker)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'Tin nhắn chưa đọc',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),
          _messageBubble(
            message,
            joinsPrevious: joins(previous, message),
            joinsNext: joins(message, next),
          ),
        ],
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: centered
              ? CustomScrollView(
                  key: ValueKey(
                    'timeline-${active?['id']}-$selectedChannelId-$_timelineAnchor',
                  ),
                  controller: scrollController,
                  center: unreadCenterKey,
                  physics: const ClampingScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      sliver: SliverList.builder(
                        itemCount: anchor + 1,
                        findChildIndexCallback: (key) {
                          final index = key is ValueKey
                              ? indices[key.value]
                              : null;
                          return index != null && index < anchor
                              ? anchor - 1 - index
                              : null;
                        },
                        itemBuilder: (_, i) => i == anchor
                            ? _olderControl()
                            : row(rows[anchor - 1 - i]),
                      ),
                    ),
                    SliverPadding(
                      key: unreadCenterKey,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                      sliver: SliverList.builder(
                        itemCount:
                            rows.length - anchor + (tail.isNotEmpty ? 1 : 0),
                        findChildIndexCallback: (key) {
                          final index = key is ValueKey
                              ? indices[key.value]
                              : null;
                          return index != null && index >= anchor
                              ? index - anchor
                              : null;
                        },
                        itemBuilder: (_, i) => i == rows.length - anchor
                            ? tailEvents()
                            : row(
                                rows[anchor + i],
                                marker:
                                    rows[anchor + i]['id'] == unreadMessageId,
                              ),
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  key: ValueKey(
                    'timeline-${active?['id']}-$selectedChannelId-latest',
                  ),
                  controller: scrollController,
                  reverse: true,
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  itemCount: rows.length + 1 + (tail.isNotEmpty ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (tail.isNotEmpty && i == 0) return tailEvents();
                    final index = i - (tail.isNotEmpty ? 1 : 0);
                    return index == rows.length
                        ? _olderControl()
                        : row(rows[rows.length - 1 - index]);
                  },
                  findChildIndexCallback: (key) {
                    if (key is! ValueKey) return null;
                    final index = indices[key.value] ?? -1;
                    return index < 0
                        ? null
                        : rows.length - 1 - index + (tail.isNotEmpty ? 1 : 0);
                  },
                ),
        ),
        Positioned(
          bottom: 12,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<bool>(
            valueListenable: showLatest,
            builder: (_, visible, _) => visible
                ? Center(
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: 'Đến tin nhắn mới nhất',
                        color: socoBlue,
                        onPressed: () => unawaited(_scrollToBottom()),
                        icon: const Icon(Icons.arrow_downward_rounded),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }

  Widget _friendBar() {
    final relationship = _friendRelationship;
    final status = friendError.isNotEmpty
        ? friendError
        : friendLoading
        ? 'Đang tải trạng thái kết bạn...'
        : switch (relationship) {
            'accepted' => 'Hai bạn đã là bạn bè',
            'incoming' => 'Bạn nhận được lời mời kết bạn',
            'outgoing' => 'Đã gửi lời mời kết bạn',
            _ => 'Hai bạn chưa kết bạn',
          };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: socoLine)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            relationship == 'accepted'
                ? Icons.how_to_reg_rounded
                : Icons.person_add_alt_1_rounded,
            size: 17,
            color: socoBlue,
          ),
          Text(
            status,
            style: const TextStyle(
              color: Color(0xFF536483),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (friendError.isNotEmpty)
            TextButton(
              onPressed: friendActionBusy || active == null
                  ? null
                  : () => _refreshFriendConnection(active!),
              child: const Text('Thử lại'),
            )
          else if (!friendLoading && relationship != 'accepted')
            FilledButton.icon(
              onPressed: friendActionBusy ? null : _friendAction,
              icon: Icon(
                relationship == 'outgoing'
                    ? Icons.close_rounded
                    : relationship == 'incoming'
                    ? Icons.check_rounded
                    : Icons.person_add_alt_1_rounded,
                size: 17,
              ),
              label: Text(
                relationship == 'outgoing'
                    ? 'Hủy lời mời'
                    : relationship == 'incoming'
                    ? 'Chấp nhận'
                    : 'Kết bạn',
              ),
            ),
          if (!friendLoading && relationship == 'incoming')
            TextButton(
              onPressed: friendActionBusy
                  ? null
                  : () => _friendAction(decline: true),
              child: const Text('Từ chối'),
            ),
        ],
      ),
    );
  }

  Widget _messageBubble(
    Json message, {
    bool joinsPrevious = false,
    bool joinsNext = false,
  }) {
    final mine = message['senderId'] == widget.api.user['id'];
    final deleted = message['deleted'] == true;
    final pending = message['_outboxRow'] as Json?;
    final failed = pending?['status'] == 'failed';
    final translated = message['translatedText']?.toString() ?? '';
    final showsTranslation = pending == null && _showsTranslation(message);
    final seen = ((message['readByUserIds'] as List?) ?? const []).any(
      (id) => id != widget.api.user['id'],
    );
    final delivery = _deliveryLabel(
      pending != null
          ? (failed ? 'failed' : 'sending')
          : (seen ? 'seen' : 'sent'),
    );
    final reactions = _visibleReactions(message);
    final isPinned = _isMessagePinned(message);
    final rawText = message['text']?.toString().trim() ?? '';
    final gif = !deleted && isGiphyMedia(rawText);
    final storyReplyId = active?['type'] == 'direct'
        ? messageStoryReplyId(message)
        : null;
    final direct = active?['type'] == 'direct';
    final senderName =
        message['senderDisplayName']?.toString() ??
        (direct ? (active?['name']?.toString()) : null) ??
        message['sender']?.toString() ??
        '';
    final senderUsername = direct
        ? ((active?['otherUsername'])?.toString() ??
              message['sender']?.toString())
        : message['sender']?.toString();
    final metadata = [
      if (mine && !deleted && (pending != null || !joinsNext)) delivery,
      if (message['editedAt'] != null) 'Đã sửa',
      if (showsTranslation) 'Đã dịch bằng AI',
    ].join(' · ');
    final showMetadata = metadata.isNotEmpty;
    final deliveryKey = mine && !deleted
        ? ValueKey('chat-delivery-${message['clientId'] ?? message['id']}')
        : null;
    final content = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (message['forwarded'] == true)
          const Padding(
            padding: EdgeInsets.only(bottom: 5, left: 5),
            child: Text(
              'Đã chuyển tiếp 1 tin nhắn',
              style: TextStyle(color: socoMuted, fontSize: 11),
            ),
          ),
        if (!mine &&
            active?['type'] == 'group' &&
            !joinsPrevious &&
            (deleted || message['replyToMessageId'] == null))
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 5),
            child: Text(
              senderName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (storyReplyId != null)
          StoryReplyCard(
            storyId: storyReplyId,
            mine: mine,
            author: conversationBlocked
                ? null
                : (mine
                          ? (active?['otherUsername'])
                          : widget.api.user['username'])
                      ?.toString(),
            backgrounds: storyBackgrounds,
            baseUrl: Uri.parse(Api.siteUrl),
          ),
        if (!deleted && message['replyToMessageId'] != null)
          _replyPreview(message, mine: mine),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: mine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    if (gif)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          rawText,
                          width: 160,
                          height: 150,
                          fit: BoxFit.contain,
                          semanticLabel: 'Sticker GIPHY',
                          errorBuilder: (_, _, _) => const SizedBox(
                            width: 160,
                            height: 150,
                            child: Center(
                              child: Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        ),
                      )
                    else if (deleted || rawText.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: mine && !deleted
                              ? const Color(0xFF2563EB)
                              : Colors.white,
                          border: mine
                              ? null
                              : Border.all(color: const Color(0xFFE3E9F5)),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(
                              !mine && joinsPrevious ? 6 : 18,
                            ),
                            topRight: Radius.circular(
                              mine && joinsPrevious ? 6 : 18,
                            ),
                            bottomLeft: Radius.circular(
                              !mine && joinsNext ? 6 : 18,
                            ),
                            bottomRight: Radius.circular(
                              mine && joinsNext ? 6 : 18,
                            ),
                          ),
                        ),
                        child: ChatMentionText(
                          text: deleted
                              ? 'Tin nhắn đã được thu hồi'
                              : showsTranslation
                              ? translated
                              : message['text']?.toString() ?? '',
                          members: mentionMembers,
                          onMemberTap: _showMentionProfile,
                          style: TextStyle(
                            color: mine && !deleted ? Colors.white : socoText,
                            fontStyle: deleted
                                ? FontStyle.italic
                                : FontStyle.normal,
                            fontSize: 14,
                            height: 1.46,
                          ),
                        ),
                      ),
                    if (objects(message['attachments']).isNotEmpty)
                      _attachments(objects(message['attachments'])),
                  ],
                ),
                if (reactions.isNotEmpty)
                  Wrap(
                    key: ValueKey('chat-reaction-badge-${message['id']}'),
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final reaction in reactions)
                        MessageReactionBadge(
                          label: '${reaction['emoji']} ${reaction['count']}',
                          onPressed: () => showReactionParticipants(
                            context,
                            api: widget.api,
                            id: (message['id'] as num).toInt(),
                            isPost: false,
                            initialEmoji: reaction['emoji'].toString(),
                            reactions: reactions,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            if (isPinned)
              Positioned(
                top: -13,
                left: -8,
                child: MessagePinBadge(
                  key: ValueKey('chat-pin-icon-${message['id']}'),
                  animationStartedAt: _pinAnimationStarts[message['id']],
                ),
              ),
          ],
        ),
        if (showMetadata)
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 5, right: 5),
            child: pending != null
                ? PendingMessageDelivery(
                    label: metadata,
                    labelKey: deliveryKey,
                    failed: failed,
                    retryLabel: tr(context, 'common.retry'),
                    onRetry: failed ? () => _retryOutgoing(pending) : null,
                  )
                : Text(
                    metadata,
                    key: deliveryKey,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
          ),
      ],
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        key: ValueKey('chat-message-${message['id']}'),
        onLongPress: deleted || pending != null
            ? null
            : () => unawaited(_openMessageActions(message)),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: EdgeInsets.only(
            bottom: joinsNext ? 3 : 12,
            left: mine ? 48 : 0,
            right: mine ? 0 : 48,
          ),
          child: mine
              ? content
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 34,
                      child: joinsNext
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: EdgeInsets.only(
                                right: 6,
                                bottom: showMetadata ? 18 : 0,
                              ),
                              child: UserAvatar(
                                name: senderName,
                                username: senderUsername,
                                size: 28,
                                circular: true,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                            ),
                    ),
                    Flexible(child: content),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _attachments(List<Json> items) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final item in items)
            if (item['kind'] == 'audio' && item['url'] is String)
              ChatAudioAttachment(
                key: ValueKey(item['storageRef'] ?? item['url']),
                url: item['url'],
                name: item['name']?.toString(),
              )
            else if (item['kind'] == 'image' && item['url'] is String)
              InkWell(
                onTap: () => openAttachment(context, item),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(
                    item['url'],
                    width: 210,
                    height: 150,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 210,
                      height: 150,
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
                  ),
                ),
              )
            else
              ActionChip(
                onPressed: () => openAttachment(context, item),
                avatar: Icon(
                  item['kind'] == 'video'
                      ? Icons.videocam_outlined
                      : item['kind'] == 'audio'
                      ? Icons.graphic_eq_rounded
                      : Icons.description_outlined,
                  size: 18,
                ),
                label: Text(item['name']?.toString() ?? 'Tệp'),
              ),
        ],
      ),
    );
  }

  @override
  Future<void> _showQuickReplies({String? query}) async {
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    try {
      var items = objects(
        await widget.api.request('GET', '/api/chat/quick-replies'),
      );
      if (!mounted ||
          roomId != active?['id'] ||
          channelId != selectedChannelId) {
        return;
      }
      final chosen = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (ctx, update) {
            Future<void> edit(Json? existing) async {
              var shortcut = existing?['key']?.toString() ?? '';
              var body = existing?['text']?.toString() ?? '';
              final formKey = GlobalKey<FormState>();
              final result = await showDialog<Json>(
                context: ctx,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Tin nhắn nhanh'),
                  content: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextFormField(
                            initialValue: shortcut,
                            maxLength: 32,
                            enabled: existing == null,
                            decoration: const InputDecoration(
                              labelText: 'Từ khóa (vd: camon)',
                            ),
                            validator: (value) =>
                                RegExp(
                                  r'^[a-z0-9_-]{1,32}$',
                                ).hasMatch(value ?? '')
                                ? null
                                : 'Chỉ dùng a-z, 0-9, _ và -',
                            onChanged: (value) => shortcut = value.trim(),
                          ),
                          TextFormField(
                            initialValue: body,
                            maxLength: 4000,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              labelText: 'Nội dung',
                            ),
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? 'Nhập nội dung'
                                : null,
                            onChanged: (value) => body = value,
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Hủy'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (formKey.currentState?.validate() == true) {
                          Navigator.pop(dialogContext, {
                            'key': shortcut,
                            'text': body.trim(),
                          });
                        }
                      },
                      child: const Text('Lưu'),
                    ),
                  ],
                ),
              );
              if (!mounted || result == null || !ctx.mounted) return;
              try {
                await widget.api.request(
                  'PUT',
                  '/api/chat/quick-replies/${result['key']}',
                  {'text': result['text']},
                );
                final fresh = objects(
                  await widget.api.request('GET', '/api/chat/quick-replies'),
                );
                if (ctx.mounted) update(() => items = fresh);
              } catch (error) {
                if (mounted) _show('Không lưu được tin nhắn nhanh: $error');
              }
            }

            Future<void> remove(Json item) async {
              try {
                await widget.api.request(
                  'DELETE',
                  '/api/chat/quick-replies/${item['key']}',
                );
                if (ctx.mounted) {
                  update(
                    () => items = items
                        .where((row) => row['key'] != item['key'])
                        .toList(),
                  );
                }
              } catch (error) {
                if (mounted) _show('Không xóa được tin nhắn nhanh: $error');
              }
            }

            final visible = items
                .where(
                  (item) =>
                      query == null ||
                      (item['key']?.toString() ?? '').startsWith(
                        query.toLowerCase(),
                      ),
                )
                .toList();
            return SafeArea(
              child: FractionallySizedBox(
                heightFactor: .65,
                child: Column(
                  children: [
                    ChatSheetHeader(
                      title: 'Tin nhắn nhanh',
                      onClose: () => Navigator.pop(sheetContext),
                      action: IconButton(
                        icon: const Icon(Icons.add),
                        tooltip: 'Tạo mẫu',
                        onPressed: () => edit(null),
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? const EmptyState(
                              icon: Icons.flash_on_outlined,
                              title: 'Chưa có mẫu phù hợp',
                              description:
                                  'Tạo mẫu để chèn nội dung nhanh bằng /từ khóa.',
                            )
                          : ListView(
                              children: [
                                for (final item in visible)
                                  ListTile(
                                    title: Text('/${item['key']}'),
                                    subtitle: Text(
                                      item['text']?.toString() ?? '',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () => Navigator.pop(
                                      sheetContext,
                                      item['text']?.toString(),
                                    ),
                                    trailing: query != null
                                        ? null
                                        : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                icon: const Icon(
                                                  Icons.edit_outlined,
                                                ),
                                                tooltip: 'Sửa mẫu',
                                                onPressed: () => edit(item),
                                              ),
                                              IconButton(
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                ),
                                                tooltip: 'Xóa mẫu',
                                                onPressed: () => remove(item),
                                              ),
                                            ],
                                          ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (!mounted ||
          chosen == null ||
          roomId != active?['id'] ||
          channelId != selectedChannelId) {
        return;
      }
      if (RegExp(
        r'^/[a-z0-9_-]*$',
        caseSensitive: false,
      ).hasMatch(messageController.text)) {
        setState(
          () => messageController.value = TextEditingValue(
            text: chosen,
            selection: TextSelection.collapsed(offset: chosen.length),
          ),
        );
      } else {
        if (messageController.text.length + chosen.length <= 4000) {
          _insertEmoji(chosen);
        }
      }
    } catch (error) {
      if (mounted) _show('Không tải được tin nhắn nhanh: $error');
    }
  }

  Widget _composer({required double availableHeight}) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder inputBorder({bool focused = false}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
          borderSide: !compact
              ? BorderSide.none
              : BorderSide(
                  color: focused ? scheme.primary : scheme.outlineVariant,
                ),
        );
    final hasMessageContent =
        messageController.text.trim().isNotEmpty ||
        pendingAttachments.isNotEmpty;
    return Container(
      key: const ValueKey('conversation-composer'),
      decoration: compact
          ? BoxDecoration(
              color: scheme.surface,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F0F172A),
                  blurRadius: 12,
                  offset: Offset(0, -3),
                ),
              ],
            )
          : null,
      padding: EdgeInsets.fromLTRB(
        compact ? 8 : 11,
        compact ? 6 : (replyingTo == null ? 9 : 6),
        compact ? 8 : 11,
        MediaQuery.paddingOf(context).bottom + (compact ? 6 : 9),
      ),
      child: Column(
        children: [
          if (replyingTo case final reply?)
            ComposerReplyPreview(
              key: const ValueKey('composer-reply-preview'),
              sender: (reply['senderDisplayName'] ?? reply['sender'] ?? '')
                  .toString()
                  .trim(),
              quote: reply['text']?.toString().trim() ?? '',
              onClear: () {
                setState(() => replyingTo = null);
                _saveDraftSoon();
              },
            ),
          if (pendingAttachments.isNotEmpty)
            LayoutBuilder(
              builder: (context, constraints) {
                final scaled = MediaQuery.textScalerOf(context).scale(12);
                final rowHeight = (scaled * 2.6 + 10)
                    .clamp(48.0, 86.0)
                    .toDouble();
                return SizedBox(
                  height: rowHeight + 5,
                  child: ListView.separated(
                    key: const ValueKey('composer-pending-attachments'),
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 5),
                    itemCount: pendingAttachments.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final attachment = pendingAttachments[index];
                      return SizedBox(
                        width: constraints.maxWidth
                            .clamp(0.0, 240.0)
                            .toDouble(),
                        child: PendingComposerAttachment(
                          key: ObjectKey(attachment),
                          name:
                              (attachment['name'] ??
                                      attachment['fileName'] ??
                                      '')
                                  .toString()
                                  .trim(),
                          onRemove: uploading
                              ? null
                              : () {
                                  setState(
                                    () => pendingAttachments.removeAt(index),
                                  );
                                  _saveDraftSoon();
                                },
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          if (RegExp(
            r'^/[a-z0-9_-]*$',
            caseSensitive: false,
          ).hasMatch(messageController.text))
            TextButton.icon(
              onPressed: () =>
                  _showQuickReplies(query: messageController.text.substring(1)),
              icon: const AppIcon(LucideIcons.zap),
              label: const Text('Chọn tin nhắn nhanh'),
            ),
          if (_mentionCandidates.isNotEmpty)
            ComposerMentionSuggestions(
              matches: _mentionCandidates,
              availableHeight: availableHeight,
              fetchProfileImages: !widget.api.isDemo,
              onSelect: _selectMention,
            ),
          if (_composerMenuOpen && active != null) _composerMenuPanel(active!),
          ListenableBuilder(
            listenable: messageFocus,
            builder: (context, _) {
              final typing =
                  compact &&
                  (messageController.text.isNotEmpty ||
                      (messageFocus.hasFocus &&
                          (MediaQuery.viewInsetsOf(context).bottom > 0 ||
                              _keyboardVisible)));
              final showTools = !typing || _composerToolsExpanded;
              final disabled = uploading || conversationBlocked || !localReady;
              final duration = MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : SocoTokens.motionNormal;
              final actionStyle = IconButton.styleFrom(
                foregroundColor: socoBlue,
                backgroundColor: Colors.transparent,
                fixedSize: const Size.square(SocoTokens.touch),
                minimumSize: const Size.square(SocoTokens.touch),
                maximumSize: const Size.square(SocoTokens.touch),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                shape: const CircleBorder(),
              );
              final Widget tools = !showTools
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const ValueKey('composer-quick-media'),
                          tooltip: 'Đính kèm ảnh hoặc video',
                          style: actionStyle,
                          onPressed: disabled
                              ? null
                              : () => _pickAttachment(mediaOnly: true),
                          icon: const AppIcon(LucideIcons.images, size: 21),
                        ),
                        IconButton(
                          key: const ValueKey('composer-file-action'),
                          tooltip: tr(context, 'ui.attachFile'),
                          style: actionStyle,
                          onPressed: disabled ? null : _pickAttachment,
                          icon: const AppIcon(LucideIcons.paperclip, size: 21),
                        ),
                        IconButton(
                          key: const ValueKey('composer-voice-action'),
                          tooltip: _voiceTooltip(),
                          style: actionStyle,
                          onPressed: disabled ? null : _recordVoice,
                          icon: const AppIcon(LucideIcons.mic, size: 21),
                        ),
                      ],
                    );
              return TextFieldTapRegion(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      key: const ValueKey('composer-plus-action'),
                      tooltip: !showTools
                          ? 'Hiện công cụ'
                          : 'Thêm ảnh, file, emoji',
                      style: actionStyle,
                      onPressed: disabled
                          ? null
                          : !showTools
                          ? () => setState(() => _composerToolsExpanded = true)
                          : () => _showComposerMenu(),
                      icon: uploading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : AppIcon(
                              showTools
                                  ? LucideIcons.plus
                                  : LucideIcons.chevronRight,
                              size: 24,
                            ),
                    ),
                    // A zero-length AnimatedSize relayouts itself mid-layout,
                    // so reduced motion swaps the tools without it.
                    if (duration == Duration.zero)
                      tools
                    else
                      AnimatedSize(
                        duration: duration,
                        curve: Curves.easeInOutCubic,
                        alignment: Alignment.centerLeft,
                        child: tools,
                      ),
                    const SizedBox(width: SocoTokens.space1),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('composer-message-input'),
                        controller: messageController,
                        focusNode: messageFocus,
                        enabled: localReady && !conversationBlocked,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 4000,
                        style: TextStyle(
                          fontSize: 15,
                          height: 22 / 15,
                          color: compact ? scheme.onSurface : null,
                        ),
                        onTap: () {
                          if (_composerToolsExpanded) {
                            setState(() => _composerToolsExpanded = false);
                          }
                        },
                        onChanged: (_) {
                          if (_persistEditsAfterLegacyRebind) _saveDraftSoon();
                          setState(() {});
                        },
                        decoration: InputDecoration(
                          hintText: compact
                              ? _compactComposerHint()
                              : _composerHint(context),
                          hintStyle: compact
                              ? TextStyle(color: scheme.onSurfaceVariant)
                              : null,
                          counterText: '',
                          filled: true,
                          fillColor: compact
                              ? scheme.surfaceContainerLow
                              : SocoTokens.surfaceInput,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: SocoTokens.space3,
                            vertical: compact ? 15 : 11,
                          ),
                          suffixIconConstraints: const BoxConstraints.tightFor(
                            width: SocoTokens.touch,
                            height: SocoTokens.touch,
                          ),
                          suffixIcon: IconButton(
                            key: const ValueKey('composer-emoji-action'),
                            tooltip: _emojiTooltip(),
                            style: actionStyle,
                            onPressed: disabled
                                ? null
                                : () => _showComposerMenu(emojiOnly: true),
                            icon: const AppIcon(LucideIcons.smile, size: 21),
                          ),
                          border: inputBorder(),
                          enabledBorder: inputBorder(),
                          focusedBorder: inputBorder(focused: true),
                        ),
                      ),
                    ),
                    const SizedBox(width: SocoTokens.space1),
                    IconButton(
                      key: const ValueKey('composer-primary-action'),
                      tooltip: hasMessageContent ? 'Gửi tin nhắn' : 'Gửi Like',
                      style: compact && hasMessageContent
                          ? actionStyle.copyWith(
                              foregroundColor: WidgetStateProperty.resolveWith(
                                (states) =>
                                    states.contains(WidgetState.disabled)
                                    ? null
                                    : scheme.onPrimary,
                              ),
                              backgroundColor: WidgetStateProperty.resolveWith(
                                (states) =>
                                    states.contains(WidgetState.disabled)
                                    ? null
                                    : scheme.primary,
                              ),
                            )
                          : actionStyle,
                      onPressed: disabled
                          ? null
                          : hasMessageContent
                          ? () => _send()
                          : () => _send(quickLike: true),
                      icon: hasMessageContent
                          ? const AppIcon(LucideIcons.send, size: 21)
                          : const AppIcon(LucideIcons.thumbsUp, size: 21),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CreateChannelDialog extends StatefulWidget {
  const _CreateChannelDialog();

  @override
  State<_CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<_CreateChannelDialog> {
  final name = TextEditingController();
  final topic = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    topic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tạo kênh hội thoại'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('channel-create-name'),
          controller: name,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Tên kênh'),
        ),
        TextField(
          key: const ValueKey('channel-create-topic'),
          controller: topic,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Chủ đề kênh'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          if (name.text.trim().isEmpty) return;
          Navigator.pop(context, {
            'name': name.text.trim(),
            'description': topic.text.trim(),
          });
        },
        child: const Text('Tạo kênh'),
      ),
    ],
  );
}
