import 'features/chat/presentation/inbox_stories_strip.dart';

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'core/widgets/mobile_subtab_bar.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/soco_skeleton.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/theme/soco_density.dart';
import 'core/theme/soco_tokens.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'data/chat_local_state.dart';
import 'features/chat/data/story_reply_reference_repository.dart';
import 'features/chat/models/story_reply_reference.dart';
import 'features/chat/models/contact_card_link.dart';
import 'features/chat/presentation/widgets/contact_card.dart';
import 'features/chat/presentation/widgets/contact_card_picker.dart';
import 'features/chat/presentation/widgets/message_context_menu.dart';
import 'features/chat/presentation/widgets/pinned_messages_sheet.dart';
import 'features/chat/presentation/widgets/message_pin_badge.dart';
import 'features/chat/models/message_reaction.dart';
import 'features/chat/presentation/widgets/message_reply_preview.dart';
import 'features/chat/presentation/widgets/pending_message_delivery.dart';
import 'features/chat/presentation/widgets/seen_avatars.dart';
import 'features/chat/presentation/widgets/swipe_to_reply.dart';
import 'features/chat/presentation/widgets/story_reply_card.dart';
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
import 'features/chat/data/chat_lock_store.dart';
import 'features/chat/presentation/chat_lock_screens.dart';
import 'features/chat/presentation/personal_wallpaper_screen.dart';
import 'features/chat/presentation/widgets/chat_message_interactions.dart';
import 'features/chat/presentation/widgets/chat_peek_dialog.dart';
import 'features/chat/presentation/widgets/chat_wallpaper_sheet.dart';
import 'features/chat/presentation/widgets/inbox_swipe_row.dart';
import 'features/chat/presentation/widgets/composer_reply_preview.dart';
import 'features/chat/presentation/widgets/pending_composer_attachment.dart';
import 'features/chat/presentation/widgets/composer_mention_suggestions.dart';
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
import 'call_history_screen.dart';
import 'call_surface.dart';
import 'group_tools.dart';
import 'language_picker.dart';
import 'localization.dart';
import 'media_viewer.dart';
import 'reaction_participants_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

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

class _ChatScreenState extends ConsumerState<ChatScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final messageController = TextEditingController();
  final messageFocus = FocusNode();
  List<MentionCandidate> mentionMembers = [];
  int? mentionRoomId;
  int mentionLoadSequence = 0;
  final channelSearchController = TextEditingController();
  final _topicSearchFocus = FocusNode();
  bool _topicSearchOpen = false;
  bool _reportedTopicPicker = false;
  int? _topicPermissionRoom;
  int? _topicPermissionEpoch;
  bool _canCreateTopic = false;
  final messageSearchController = TextEditingController();
  final scrollController = ScrollController(keepScrollOffset: false);
  final showLatest = ValueNotifier<bool>(false);
  int messageLoadGeneration = 0;
  bool hasOlderMessages = false, olderLoading = false;
  int unreadRequestRevision = 0;
  final readAcknowledged = <String, int>{};
  final readInFlight = <String>{};
  bool get appForeground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get chatVisible =>
      widget.visible &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);
  late ChatLocalState localChat;
  bool localReady = false;
  StreamSubscription<Json?>? outboxChanges;
  Timer? draftTimer, retryTimer, reconcileTimer;
  bool reconciling = false;
  final pendingEvents = <Json>[];
  String? get draftScope => active == null
      ? null
      : ChatLocalState.scope(active!['id'], selectedChannelId);
  List<Json> get pendingOutgoing => localChat.outbox
      .where(
        (row) =>
            row['roomId'] == active?['id'] &&
            row['channelId'] == selectedChannelId,
      )
      .toList();

  void _captureDraft() {
    final key = draftScope;
    if (key == null) return;
    if (messageController.text.isEmpty &&
        pendingAttachments.isEmpty &&
        replyingTo == null) {
      localChat.drafts.remove(key);
    } else {
      localChat.drafts[key] = {
        'text': messageController.text,
        'attachments': pendingAttachments.map((item) => {...item}).toList(),
        'reply': replyingTo,
      };
    }
  }

  void _restoreDraft(Json room, int channel) {
    final draft = localChat.drafts[ChatLocalState.scope(room['id'], channel)];
    final text = draft?['text']?.toString() ?? '';
    messageController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    pendingAttachments = objects(draft?['attachments']);
    replyingTo = draft?['reply'] is Map ? object(draft?['reply']) : null;
  }

  void _saveDraftSoon() {
    _captureDraft();
    if (messageController.text.trim().isNotEmpty) _notifyTyping();
    draftTimer?.cancel();
    if (!localReady || widget.api.isDemo) return;
    draftTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_persistDraft());
    });
  }

  Future<void> _persistDraft() async {
    try {
      await localChat.persist();
    } catch (_) {
      if (mounted) _show('Không lưu được bản nháp trên thiết bị.');
    }
  }

  Future<void> _initLocal() async {
    final state = localChat;
    await outboxChanges?.cancel();
    if (!mounted || !identical(state, localChat)) return;
    outboxChanges = state.changes.stream.listen((result) {
      if (!mounted || !identical(state, localChat)) return;
      setState(() {
        if (result != null &&
            active?['id'] == result['conversationId'] &&
            selectedChannelId == result['channelId']) {
          final byId = {
            for (final item in [...messages, result]) item['id']: item,
          };
          messages = byId.values.toList()
            ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        }
      });
      if (result != null) {
        recentHistory.clear();
        unawaited(_refresh());
      }
    });
    try {
      await state.restore();
    } catch (_) {
      if (mounted) _show('Không khôi phục được bản nháp hoặc hàng đợi.');
      return;
    }
    if (!mounted || !identical(state, localChat) || !state.current) return;
    setState(() {
      localReady = true;
      if (active != null &&
          messageController.text.isEmpty &&
          pendingAttachments.isEmpty &&
          replyingTo == null) {
        _restoreDraft(active!, selectedChannelId);
      }
    });
    unawaited(_drainOutbox());
  }

  bool _keyboardVisible = false;

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final visible = View.of(context).viewInsets.bottom > 0;
    if (visible != _keyboardVisible) {
      setState(() => _keyboardVisible = visible);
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

  bool initialTimelinePending = true;
  int? unreadMessageId;
  int? messageGapBefore;
  bool gapLoading = false;
  int? _pinJumpAnchor;
  int _pinJumpRevision = 0;
  bool _pinJumpLoading = false;
  int? get _timelineAnchor => _pinJumpAnchor ?? unreadMessageId;
  bool get centeredTimeline =>
      !searchingMessages &&
      _timelineAnchor != null &&
      messages.any((m) => m['id'] == _timelineAnchor);
  static const unreadCenterKey = ValueKey('unread-timeline-center');
  final avatarScrollController = ScrollController();
  final conversationListScrollController = ScrollController();
  List<Json> conversations = [];
  int conversationOffset = 0;
  bool hasMoreConversations = false;
  bool conversationLoadingMore = false;
  DateTime? lastGroupPrefetch;
  bool groupPrefetchBusy = false;
  List<Json> messages = [];
  // View-only translation choices must survive replacement of message DTOs.
  final _originalMessageIds = <int>{};
  final _manualTranslationIds = <int>{};
  int _translationRevision = 0;
  // Bounded, session/room/channel/language-scoped history, revalidated on open.
  final recentHistory = <String, ({DateTime at, List<Json> rows})>{};
  int historyCacheRevision = 0;
  String _historyKey(Json room, int channel, String language) =>
      '${widget.api.generation}:${widget.api.user['id']}:${room['id']}:$channel:$language';
  void _rememberHistory(
    Json room,
    int channel,
    String language,
    List<Json> rows,
  ) {
    final key = _historyKey(room, channel, language);
    recentHistory.remove(key);
    recentHistory[key] = (
      at: DateTime.now(),
      rows: rows.reversed
          .take(200)
          .toList()
          .reversed
          .map((row) => Map<String, dynamic>.from(row))
          .toList(),
    );
    while (recentHistory.length > 10) {
      recentHistory.remove(recentHistory.keys.first);
    }
  }

  List<Json>? _warmHistory(Json room, int channel) {
    if (room['blockedByMe'] == true ||
        room['blockedByOther'] == true ||
        ((room['unreadCount'] as num?)?.toInt() ?? 0) > 0) {
      return null;
    }
    final key = _historyKey(room, channel, targetLanguage);
    final cached = recentHistory.remove(key);
    if (cached == null ||
        DateTime.now().difference(cached.at) > const Duration(seconds: 30)) {
      return null;
    }
    recentHistory[key] = cached;
    return cached.rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  List<Json> pendingAttachments = [];
  List<Json> channels = [];
  final channelWarm = <String, ({DateTime at, List<Json> rows})>{};
  final channelRequests = <String, Future<List<Json>>>{};
  int channelCacheRevision = 0;
  String _channelKey(dynamic roomId) =>
      '${widget.api.generation}:${widget.api.user['id']}:$roomId';
  void _invalidateChannelWarm() {
    channelCacheRevision++;
    channelWarm.clear();
    channelRequests.clear();
  }

  List<Json>? _takeWarmChannels(dynamic roomId) {
    final value = channelWarm.remove(_channelKey(roomId));
    if (value == null ||
        DateTime.now().difference(value.at) > const Duration(seconds: 3)) {
      return null;
    }
    return value.rows;
  }

  Future<List<Json>> _requestChannels(
    dynamic roomId, {
    bool warm = false,
  }) async {
    final key = _channelKey(roomId);
    final pending = channelRequests[key];
    if (pending != null) return pending;
    final revision = channelCacheRevision;
    final future = widget.api
        .request('GET', '/api/conversations/$roomId/channels')
        .then(objects);
    channelRequests[key] = future;
    try {
      final rows = await future;
      if (mounted &&
          warm &&
          revision == channelCacheRevision &&
          key == _channelKey(roomId) &&
          pickerGroup?['id'] != roomId) {
        channelWarm[key] = (at: DateTime.now(), rows: rows);
        while (channelWarm.length > 4) {
          channelWarm.remove(channelWarm.keys.first);
        }
      }
      return rows;
    } finally {
      if (identical(channelRequests[key], future)) channelRequests.remove(key);
    }
  }

  Future<void> _warmRecentGroup() async {
    if (active != null ||
        pickerGroup != null ||
        channelRequests.isNotEmpty ||
        channelWarm.isNotEmpty) {
      return;
    }
    final group = conversations
        .where((room) => room['type'] == 'group' && room['hasTopics'] == true)
        .firstOrNull;
    if (group == null) return;
    try {
      await _requestChannels(group['id'], warm: true);
    } catch (_) {
      /* best effort */
    }
  }

  Json? generalChannel;
  List<Json> pinnedMessages = [];
  final _pinAnimationStarts = <num, DateTime>{};
  ({Object? roomId, int epoch, num id, bool desired})? _pendingMessagePin;
  Object? _pinsLoadedRoom;
  int _pinsReadRevision = 0;

  void _resetPinPresentation() {
    _pinAnimationStarts.clear();
    _pendingMessagePin = null;
    _pinsLoadedRoom = null;
    _pinsReadRevision++;
  }

  bool pinBusy = false;
  bool notificationBusy = false;
  bool searchingMessages = false;
  final _messageSearchFocus = FocusNode();
  String? searchSenderId;
  DateTimeRange? searchDates;
  List<Json>? serverSearchResults;
  bool searchLoading = false;
  bool searchHasMore = false;
  String searchError = '';
  int searchGeneration = 0;
  Timer? searchDebounce;
  Json? active;
  Json? pickerGroup;
  // Shared moving boundary: 1 = full avatar list; 0 = compact avatar dock.
  late final AnimationController railSplitController;
  bool get railIsExpanded => railSplitController.value > .5;
  int railNavigationGeneration = 0;
  int selectedChannelId = 0;
  bool channelsLoading = false;
  ChatListFilter roomFilter = ChatListFilter.all;
  Json? replyingTo;
  Object? _timeShownKey;
  final _reloadedReaders = <(Object?, Object)>{};
  bool loading = true;
  bool uploading = false;
  bool get conversationBlocked =>
      active?['blockedByMe'] == true || active?['blockedByOther'] == true;
  String targetLanguage = 'vi';
  bool autoTranslate = true;
  String appLocale = 'auto';
  Json? friendConnection;
  Set<String> _contactFriends = const {};
  bool friendLoading = false;
  bool friendActionBusy = false;
  String friendError = '';
  String error = '';
  late final ChatLockStore _chatLockStore;
  final Set<int> _selectedMessageIds = {};
  final Map<int, ({String name, Timer timer})> _typingSenders = {};
  DateTime? _lastTypingSent;

  List<String> get _typingNames =>
      _typingSenders.values.map((entry) => entry.name).toList();

  void _recordTypingEvent(Json event) {
    final activeId = (active?['id'] as num?)?.toInt();
    final eventRoomId = (event['conversationId'] as num?)?.toInt();
    final senderId = (event['senderId'] as num?)?.toInt();
    if (activeId == null ||
        eventRoomId != activeId ||
        senderId == null ||
        senderId == widget.api.user['id']) {
      return;
    }
    final name = event['displayName']?.toString().trim();
    if (name == null || name.isEmpty) return;
    _typingSenders[senderId]?.timer.cancel();
    _typingSenders[senderId] = (
      name: name,
      timer: Timer(const Duration(seconds: 4), () {
        if (!mounted) return;
        setState(() => _typingSenders.remove(senderId));
      }),
    );
    setState(() {});
  }

  void _notifyTyping() {
    if (widget.api.isDemo) return;
    final roomId = (active?['id'] as num?)?.toInt();
    if (roomId == null) return;
    final now = DateTime.now();
    if (_lastTypingSent != null &&
        now.difference(_lastTypingSent!) < const Duration(seconds: 2)) {
      return;
    }
    _lastTypingSent = now;
    unawaited(
      widget.api
          .request('POST', '/api/conversations/$roomId/typing')
          .catchError((Object _) {}),
    );
  }

  void _onChatLockChanged() {
    if (mounted) setState(() {});
  }

  void _onDensityChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    densityNotifier.addListener(_onDensityChanged);
    _chatLockStore = ChatLockStore(widget.api);
    _chatLockStore.state.addListener(_onChatLockChanged);
    unawaited(_chatLockStore.load());
    messageController.addListener(_foldComposerActions);
    localChat = ChatLocalState.shared(widget.api);
    unawaited(_initLocal());
    unawaited(_readNotes());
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
      recentHistory.clear();
      _pendingReactions.clear();
      _resetPinPresentation();
      pinnedMessages = [];
      _pinJumpAnchor = null;
      _pinJumpRevision++;
      _pinJumpLoading = false;
      pinBusy = false;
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

  Future<void> _refresh() async {
    try {
      final data = objects(
        await widget.api.request('GET', '/api/conversations?limit=25'),
      );
      if (!mounted) return;
      setState(() {
        data.sort(compareConversationRows);
        final freshIds = data.map((item) => item['id']).toSet();
        final merged = [
          ...data,
          for (final item in conversations)
            if (!freshIds.contains(item['id'])) item,
        ];
        merged.sort(compareConversationRows);
        conversations = merged;
        if (conversationOffset <= data.length) {
          hasMoreConversations = data.length == 25;
        }
        if (conversationOffset < data.length) {
          conversationOffset = data.length;
        }
        loading = false;
        error = '';
      });
      await _refreshUnread();
      unawaited(_prefetchOlderGroups());
      unawaited(_warmRecentGroup());
      if (active != null) {
        final replacement = conversations.where(
          (item) => item['id'] == active!['id'],
        );
        if (replacement.isNotEmpty) active = replacement.first;
      }
    } catch (value) {
      if (mounted) {
        setState(() {
          error = value.toString();
          loading = false;
        });
      }
    }
  }

  /// React prefetches older groups independently of the recent direct list.
  /// Preserve those groups on subsequent refreshes and never clear them just
  /// because a later page fetch fails.
  Future<void> _prefetchOlderGroups() async {
    final lastFetch = lastGroupPrefetch;
    if (groupPrefetchBusy ||
        (lastFetch != null &&
            DateTime.now().difference(lastFetch) <
                const Duration(minutes: 2))) {
      return;
    }
    groupPrefetchBusy = true;
    lastGroupPrefetch = DateTime.now();
    try {
      for (var offset = 0; offset < 2000; offset += 100) {
        final page = objects(
          await widget.api.request(
            'GET',
            '/api/conversations?type=group&limit=100&offset=$offset',
          ),
        );
        if (!mounted) return;
        final groups = page.where((item) => item['type'] == 'group').toList();
        if (groups.isNotEmpty) {
          setState(() {
            final newest = {for (final item in groups) item['id']: item};
            final ids = conversations.map((item) => item['id']).toSet();
            conversations = [
              for (final existing in conversations)
                newest[existing['id']] ?? existing,
              for (final group in groups)
                if (!ids.contains(group['id'])) group,
            ]..sort(compareConversationRows);
          });
        }
        if (page.length < 100) break;
      }
    } catch (_) {
      // A stale offline page must not erase the group's last known entry.
    } finally {
      groupPrefetchBusy = false;
    }
  }

  Future<void> _loadMoreConversations() async {
    if (conversationLoadingMore || !hasMoreConversations) return;
    conversationLoadingMore = true;
    if (mounted) setState(() {});
    try {
      final page = objects(
        await widget.api.request(
          'GET',
          '/api/conversations?limit=25&offset=$conversationOffset',
        ),
      );
      if (!mounted) return;
      setState(() {
        conversationOffset += page.length;
        hasMoreConversations = page.length == 25;
        final ids = conversations.map((item) => item['id']).toSet();
        conversations = [
          ...conversations,
          for (final item in page)
            if (!ids.contains(item['id'])) item,
        ]..sort(compareConversationRows);
      });
    } catch (error) {
      _show('Không tải thêm được hội thoại: $error');
    } finally {
      conversationLoadingMore = false;
      if (mounted) setState(() {});
    }
  }

  void _checkConversationScroll() {
    if (_railCategoryId != null &&
        (pickerGroup == null || railExpandedTarget) &&
        avatarScrollController.hasClients &&
        avatarScrollController.position.extentAfter < 120) {
      if (_folderHasMore && !_folderLoading) {
        unawaited(_loadFolderPage(more: true));
      }
      return;
    }
    if (!hasMoreConversations || conversationLoadingMore) return;
    final avatarNearEnd =
        avatarScrollController.hasClients &&
        avatarScrollController.position.extentAfter < 120;
    final listNearEnd =
        conversationListScrollController.hasClients &&
        conversationListScrollController.position.extentAfter < 120;
    if (avatarNearEnd || listNearEnd) {
      unawaited(_loadMoreConversations());
    }
  }

  Future<void> _refreshUnread() async {
    final revision = ++unreadRequestRevision;
    final epoch = widget.api.generation;
    try {
      final result = object(
        await widget.api.request('GET', '/api/conversations/unread'),
      );
      final count = result['unreadCount'];
      if (mounted &&
          epoch == widget.api.generation &&
          revision == unreadRequestRevision &&
          count is num &&
          count >= 0) {
        if (_inboxUnread != count.toInt()) {
          setState(() => _inboxUnread = count.toInt());
        }
        widget.onUnreadChanged?.call(count.toInt());
      }
    } catch (_) {
      /* Keep last confirmed count rather than guessing from a page. */
    }
  }

  void _queueRealtime(Json event) {
    if (!mounted) return;
    final type = event['type'];
    if (type == 'conversation.typing') {
      _recordTypingEvent(event);
      return;
    }
    if (type == 'reconnect') unawaited(_drainOutbox());
    if (![
      'reconnect',
      'message',
      'message.updated',
      'conversation.read',
      'conversation.created',
      'conversation.updated',
      'conversation.removed',
      'pins.updated',
      'privacy.updated',
      'friend.updated',
      'category.updated',
      'group.activity',
    ].contains(type)) {
      return;
    }
    pendingEvents.add(event);
    if (reconciling) return;
    reconcileTimer?.cancel();
    reconcileTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) unawaited(_reconcile());
    });
  }

  Future<void> _reconcile() async {
    if (!mounted || reconciling || pendingEvents.isEmpty) return;
    reconciling = true;
    final events = [...pendingEvents];
    pendingEvents.clear();
    final epoch = widget.api.generation;
    final roomId = active?['id'];
    final channel = selectedChannelId;
    final pickerId = pickerGroup?['id'];
    bool matches(Json event, dynamic id) =>
        id != null &&
        (event['conversationId'] ??
                object(event['message'])['conversationId']) ==
            id;
    final privacyChanged = events.any(
      (event) =>
          event['type'] == 'privacy.updated' ||
          event['type'] == 'friend.updated',
    );
    final full = events.any(
      (event) => [
        'reconnect',
        'privacy.updated',
        'friend.updated',
      ].contains(event['type']),
    );
    final removed = events.any(
      (event) =>
          event['type'] == 'conversation.removed' &&
          (matches(event, roomId) || matches(event, pickerId)),
    );
    final history =
        full ||
        events.any((event) {
          if (!matches(event, roomId)) return false;
          if (event['type'] == 'conversation.read') return true;
          if (!['message', 'message.updated'].contains(event['type'])) {
            return false;
          }
          final message = object(event['message']);
          return (message['channelId'] as num?)?.toInt() == channel ||
              (message['channelId'] == null && channel == 0) ||
              message.isEmpty;
        });
    try {
      historyCacheRevision++;
      recentHistory.clear();
      if (privacyChanged && active != null) {
        setState(() {
          messages = [];
          hasOlderMessages = false;
          messageGapBefore = null;
          unreadMessageId = null;
          _pinJumpAnchor = null;
          _pinJumpRevision++;
          _pinJumpLoading = false;
          initialTimelinePending = true;
          pinnedMessages = [];
          _resetPinPresentation();
        });
      }
      _invalidateChannelWarm();
      if (events.any((event) => event['type'] == 'conversation.removed')) {
        setState(() {
          conversations.removeWhere(
            (room) => events.any(
              (event) =>
                  event['type'] == 'conversation.removed' &&
                  matches(event, room['id']),
            ),
          );
        });
        if (removed) {
          _closeConversation();
          setState(() {
            pickerGroup = null;
            channels = [];
          });
        }
      }
      await _refresh();
      if (!mounted || epoch != widget.api.generation) return;
      if (full || events.any((event) => event['type'] == 'category.updated')) {
        await _refreshFolders();
      }
      if (mounted && _railCategoryId != null) {
        await _loadFolderPage();
      }
      if (!mounted || epoch != widget.api.generation) return;
      if (pickerId != null &&
          pickerGroup?['id'] == pickerId &&
          (full || events.any((event) => matches(event, pickerId)))) {
        final replacement = conversations
            .where((item) => item['id'] == pickerId)
            .firstOrNull;
        if (replacement != null) setState(() => pickerGroup = replacement);
        try {
          await _reloadGroupChannels((pickerId as num).toInt());
        } catch (_) {}
      }
      if (!mounted || epoch != widget.api.generation) return;
      // Another owner/device may create the first topic while this group
      // is open as an ordinary chat. Keep its current timeline intact.
      if (active?['id'] == roomId &&
          active?['type'] == 'group' &&
          active?['hasTopics'] == true &&
          pickerGroup == null &&
          roomId is num) {
        try {
          await _reloadGroupChannels(roomId.toInt());
        } catch (_) {}
      }
      if (!mounted || epoch != widget.api.generation) return;
      if (!removed &&
          roomId != null &&
          active?['id'] == roomId &&
          selectedChannelId == channel) {
        if (history && chatVisible) {
          await _loadMessages(
            active!,
            channelId: channel,
            resetHistory: privacyChanged,
          );
        }
        if (mounted &&
            active?['id'] == roomId &&
            (full ||
                events.any(
                  (event) =>
                      event['type'] == 'pins.updated' &&
                          matches(event, roomId) ||
                      event['type'] == 'message.updated' &&
                          pinnedMessages.any(
                            (pin) =>
                                object(pin['message'])['id'] ==
                                object(event['message'])['id'],
                          ),
                ))) {
          await _refreshPins(active!);
        }
      }
    } finally {
      reconciling = false;
      if (mounted && pendingEvents.isNotEmpty) {
        reconcileTimer?.cancel();
        reconcileTimer = Timer(const Duration(milliseconds: 120), () {
          if (mounted) unawaited(_reconcile());
        });
      }
    }
  }

  Future<void> _loadMessages(
    Json conversation, {
    int channelId = 0,
    bool resetHistory = false,
  }) async {
    final changedConversation =
        active?['id'] != conversation['id'] || selectedChannelId != channelId;
    if (changedConversation) {
      readAcknowledged.remove(
        ChatLocalState.scope(conversation['id'], channelId),
      );
      _captureDraft();
      if (localReady) unawaited(_persistDraft());
    }
    final generation = ++messageLoadGeneration;
    final cacheRevision = historyCacheRevision;
    final accountGeneration = widget.api.generation;
    final wasAtLatest = !showLatest.value;
    bool current() =>
        mounted &&
        generation == messageLoadGeneration &&
        accountGeneration == widget.api.generation &&
        active?['id'] == conversation['id'] &&
        selectedChannelId == channelId;
    final warm = changedConversation
        ? _warmHistory(conversation, channelId)
        : null;
    if (changedConversation) showLatest.value = false;
    setState(() {
      active = conversation;
      selectedChannelId = channelId;
      if (conversation['type'] == 'group' &&
          (conversation['hasTopics'] == true || channelId != 0)) {
        pickerGroup = conversation;
      } else {
        pickerGroup = null;
        channels = [];
        generalChannel = null;
      }
      if (changedConversation) {
        _clearTranslationChoices();
        _timeShownKey = null;
        messages = warm ?? [];
        hasOlderMessages = false;
        olderLoading = false;
        unreadMessageId = null;
        initialTimelinePending = true;
        messageGapBefore = null;
        gapLoading = false;
        if (mentionRoomId != (conversation['id'] as num?)?.toInt()) {
          mentionMembers = [];
          mentionRoomId = null;
        }
        pinnedMessages = [];
        _restoreDraft(conversation, channelId);
        _resetPinPresentation();
        _pinJumpAnchor = null;
        _pinJumpRevision++;
        _pinJumpLoading = false;
        searchingMessages = false;
        searchSenderId = null;
        searchDates = null;
        messageSearchController.clear();
        searchDebounce?.cancel();
        searchGeneration++;
        serverSearchResults = null;
        searchHasMore = false;
        searchLoading = false;
      }
      olderLoading = false;
      gapLoading = false;
      loading = messages.isEmpty;
      if (changedConversation) error = '';
      if (changedConversation) {
        friendConnection = null;
        _contactFriends = const {};
        friendLoading = conversation['type'] == 'direct';
        friendError = '';
      }
    });
    if (widget.visible) widget.onConversationChanged(true);
    if (conversation['type'] == 'group' &&
        mentionRoomId != (conversation['id'] as num?)?.toInt()) {
      unawaited(_loadMentionMembers(conversation));
    }
    if (conversation['type'] == 'direct') {
      unawaited(_refreshFriendConnection(conversation));
    }
    try {
      var target = targetLanguage;
      var shouldAutoTranslate = autoTranslate;
      var locale = appLocale;
      final initialTarget = target;
      String historyPath(String language) =>
          '/api/conversations/${conversation['id']}/messages'
          '?target=${Uri.encodeQueryComponent(language)}&channelId=$channelId';
      // Start both independent reads immediately; only use speculative history
      // if the confirmed translation preference still matches its language.
      final historyRequest = widget.api
          .request('GET', '${historyPath(initialTarget)}&limit=200')
          .then(
            (value) => (data: value, failure: null as Object?),
            onError: (Object error) => (data: null, failure: error),
          );
      try {
        final preferences = object(
          await widget.api.request('GET', '/api/preferences'),
        );
        target =
            preferences['targetLanguage']?.toString().trim().toLowerCase() ??
            target;
        shouldAutoTranslate = preferences['autoTranslate'] != false;
        locale = preferences['appLocale']?.toString() ?? locale;
      } catch (_) {
        // Keep last known preferences when only the preference request fails.
      }
      if (!current()) return;
      final path = historyPath(target);
      final result = target == initialTarget
          ? await historyRequest
          : (
              data: await widget.api.request('GET', '$path&limit=200'),
              failure: null,
            );
      if (result.failure != null) throw result.failure!;
      final recent = objects(result.data)
        ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
      if (!current()) return;
      final opening = initialTimelinePending;
      final snapshot = opening
          ? (recent.firstOrNull?['firstUnreadMessageId'] as num?)?.toInt()
          : unreadMessageId;
      final anchor = snapshot != null && snapshot > 0 ? snapshot : null;
      var data = recent;
      int? gap;
      var more = recent.length == 200;
      if (anchor != null && !recent.any((m) => m['id'] == anchor)) {
        final windows = await Future.wait([
          widget.api.request('GET', '$path&limit=20&before=$anchor'),
          widget.api.request('GET', '$path&limit=80&after=${anchor - 1}'),
        ]);
        if (!current()) return;
        final older = objects(windows[0]);
        more = older.length == 20;
        final around = [...older, ...objects(windows[1])]
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        if (around.isNotEmpty &&
            recent.length == 200 &&
            (around.last['id'] as num) < (recent.first['id'] as num)) {
          gap = (recent.first['id'] as num).toInt();
        }
        final byId = {
          for (final m in [...around, ...recent]) m['id']: m,
        };
        data = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
      }
      if (!opening &&
          !resetHistory &&
          !changedConversation &&
          messages.isNotEmpty &&
          data.isNotEmpty) {
        final first = (data.first['id'] as num).toInt();
        final recentStart = recent.isEmpty
            ? first
            : (recent.first['id'] as num).toInt();
        final preserved = messages.where(
          (row) => (row['id'] as num) < recentStart,
        );
        final byId = {
          for (final row in [...preserved, ...data]) row['id']: row,
        };
        data = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        more = hasOlderMessages;
        gap = messageGapBefore ?? gap;
      }
      for (final message in data) {
        if (message['translationLanguage'] != target) {
          message.remove('translatedText');
        }
      }
      if (!current()) return;
      if (cacheRevision == historyCacheRevision &&
          anchor == null &&
          gap == null &&
          conversation['blockedByMe'] != true &&
          conversation['blockedByOther'] != true) {
        _rememberHistory(conversation, channelId, target, data);
      }
      setState(() {
        messages = data;
        hasOlderMessages = more;
        olderLoading = false;
        unreadMessageId = anchor;
        initialTimelinePending = false;
        messageGapBefore = gap;
        if (targetLanguage != target ||
            (autoTranslate && !shouldAutoTranslate)) {
          _clearTranslationChoices();
        }
        targetLanguage = target;
        autoTranslate = shouldAutoTranslate;
        appLocale = locale;
        loading = false;
        error = '';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!current()) return;
        if (!opening && wasAtLatest && !searchingMessages) {
          unawaited(_scrollToBottom(animate: false));
        }
        _syncMessageScroll();
      });
      if (chatVisible && !conversationBlocked && current()) {
        await _acknowledgeRead(conversation, channelId, data);
      }
      if (!current()) return;
      if (changedConversation) {
        unawaited(_refreshPins(conversation));
      }
      if (shouldAutoTranslate) {
        await _translateHistoryInBatches(data, target, current);
      }
    } catch (value) {
      if (current()) {
        setState(() {
          error = value.toString();
          loading = false;
          // Preserve this room's cached messages on a transient failure.
          // Never retain a timeline after an authorization or membership failure.
          if (value is ApiError && [401, 403, 404].contains(value.status)) {
            recentHistory.remove(
              _historyKey(conversation, channelId, targetLanguage),
            );
            messages = [];
          }
        });
      }
    }
  }

  Future<void> _acknowledgeRead(Json room, int channel, List<Json> rows) async {
    if (!chatVisible ||
        active?['id'] != room['id'] ||
        selectedChannelId != channel) {
      return;
    }
    final scope = ChatLocalState.scope(room['id'], channel);
    final latest = rows.fold<int>(
      0,
      (max, row) =>
          (row['id'] as num).toInt() > max ? (row['id'] as num).toInt() : max,
    );
    if (readInFlight.contains(scope) ||
        (readAcknowledged[scope] == latest && room['manualUnread'] != true)) {
      return;
    }
    final epoch = widget.api.generation;
    readInFlight.add(scope);
    try {
      final group = room['type'] == 'group';
      await widget.api.request(
        'POST',
        '/api/conversations/${room['id']}/${group ? 'channel-read' : 'read'}',
        {if (group) 'channelId': channel},
      );
      if (!mounted || epoch != widget.api.generation) return;
      readAcknowledged[scope] = latest;
      if (!group ||
          (channel == 0 &&
              room['hasTopics'] != true &&
              pickerGroup?['id'] != room['id'])) {
        setState(() {
          conversations = conversations
              .map(
                (item) => item['id'] == room['id']
                    ? {...item, 'unreadCount': 0, 'manualUnread': false}
                    : item,
              )
              .toList();
          if (active?['id'] == room['id']) {
            active = {...active!, 'unreadCount': 0, 'manualUnread': false};
          }
        });
      } else if (pickerGroup?['id'] == room['id']) {
        _invalidateChannelWarm();
        try {
          await _reloadGroupChannels((room['id'] as num).toInt());
        } catch (_) {}
      }
      await _refreshUnread();
    } catch (_) {
      /* retain badge until confirmed */
    } finally {
      readInFlight.remove(scope);
    }
  }

  Future<void> _loadMentionMembers(Json conversation) async {
    final roomId = (conversation['id'] as num?)?.toInt();
    if (roomId == null || conversation['type'] != 'group') return;
    final sequence = ++mentionLoadSequence;
    mentionRoomId = roomId;
    try {
      final response = objects(
        await widget.api.request('GET', '/api/conversations/$roomId/members'),
      );
      if (!mounted ||
          sequence != mentionLoadSequence ||
          active?['id'] != roomId) {
        return;
      }
      setState(() {
        mentionMembers = [
          for (final item in response)
            if (item['id'] != widget.api.user['id'] &&
                item['username']?.toString().isNotEmpty == true)
              MentionCandidate.fromJson(item),
        ];
      });
    } catch (_) {
      if (mounted &&
          sequence == mentionLoadSequence &&
          active?['id'] == roomId) {
        mentionRoomId = null; // Permit retry when membership loads again.
      }
    }
  }

  MentionQuery? get _mentionQuery {
    if (active?['type'] != 'group' || mentionMembers.isEmpty) {
      return null;
    }
    final cursor = messageController.selection;
    if (!cursor.isValid || !cursor.isCollapsed) return null;
    return findMentionQuery(messageController.text, cursor.baseOffset);
  }

  List<MentionCandidate> get _mentionCandidates {
    final query = _mentionQuery;
    if (query == null) return [];
    return matchMentionMembers(mentionMembers, messageController.text, query);
  }

  void _selectMention(MentionCandidate candidate) {
    final query = _mentionQuery;
    if (query == null) return;
    final result = insertMention(
      messageController.text,
      query,
      candidate.username,
    );
    if (result.text.length > 4000) return;
    messageController.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.cursor),
    );
    messageFocus.requestFocus();
    setState(() {});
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

  Future<void> _refreshFriendConnection(Json conversation) async {
    final otherId = (conversation['otherUserId'] as num?)?.toInt();
    if (conversation['type'] != 'direct' || otherId == null) return;
    try {
      final values = await Future.wait([
        widget.api.request('GET', '/api/friends'),
        widget.api.request('GET', '/api/friends/requests'),
      ]);
      final accepted = objects(
        values[0],
      ).where((item) => item['id'] == otherId).firstOrNull;
      final pending = objects(
        values[1],
      ).where((item) => item['id'] == otherId).firstOrNull;
      if (!mounted || active?['id'] != conversation['id']) return;
      setState(() {
        _contactFriends = {
          for (final contact in objects(values[0]))
            if (contact['status'] == 'accepted' &&
                contact['blockedByMe'] != true &&
                contact['blockedByOther'] != true &&
                contact['username'] is String)
              contact['username'] as String,
        };
        friendConnection = accepted ?? pending;
        friendLoading = false;
        friendError = '';
      });
    } catch (_) {
      if (!mounted || active?['id'] != conversation['id']) return;
      setState(() {
        friendLoading = false;
        friendError = 'Chưa tải được trạng thái kết bạn.';
      });
    }
  }

  String get _friendRelationship {
    if (friendConnection?['status'] == 'accepted') return 'accepted';
    if (friendConnection?['direction'] == 'incoming') return 'incoming';
    if (friendConnection?['direction'] == 'outgoing') return 'outgoing';
    return 'none';
  }

  Future<void> _friendAction({bool decline = false}) async {
    final room = active;
    final otherId = (room?['otherUserId'] as num?)?.toInt();
    if (room == null || otherId == null || friendActionBusy) return;
    final relationship = _friendRelationship;
    setState(() => friendActionBusy = true);
    try {
      if (decline || relationship == 'outgoing') {
        await widget.api.request(
          'DELETE',
          '/api/friends/$otherId?direction=$relationship',
        );
      } else if (relationship == 'incoming') {
        await widget.api.request('POST', '/api/friends/$otherId/accept');
      } else {
        await widget.api.request('POST', '/api/friends/$otherId');
      }
      await _refreshFriendConnection(room);
    } catch (value) {
      _show(value.toString());
      await _refreshFriendConnection(room);
    } finally {
      if (mounted) setState(() => friendActionBusy = false);
    }
  }

  bool railExpandedTarget = true;
  // The picker stays mounted when retracted; header ownership follows the
  // visible pane, not the retained group payload.
  bool get _showTopicPickerHeader =>
      pickerGroup != null &&
      (!railExpandedTarget || _pendingGroupSwitch != null);
  Json? _pendingGroupSwitch;
  int _groupSwitchRevision = 0;
  void _cancelGroupSwitch() {
    _groupSwitchRevision++;
    _pendingGroupSwitch = null;
  }

  static const _railCurve = Cubic(.22, 1, .36, 1);
  Future<void> _animateRail(bool expanded) async {
    if (railExpandedTarget != expanded && mounted) {
      setState(() => railExpandedTarget = expanded);
    } else {
      railExpandedTarget = expanded;
    }
    final target = expanded ? 1.0 : 0.0;
    final remaining = (target - railSplitController.value).abs();
    final ms = ((expanded ? 220 : 260) * remaining).round();
    if (ms == 0 || MediaQuery.maybeOf(context)?.disableAnimations == true) {
      railSplitController.value = target;
      return;
    }
    // animateTo starts at the live value, even when reversing midway.
    try {
      await railSplitController
          .animateTo(
            target,
            duration: Duration(milliseconds: ms),
            curve: _railCurve,
          )
          .orCancel;
    } on TickerCanceled {
      /* a newer target owns the controller */
    }
  }

  void _toggleAvatarSplit() {
    if (pickerGroup == null || active != null) return;
    _cancelGroupSwitch();
    if (!railExpandedTarget) {
      _topicSearchFocus.unfocus();
      setState(() {
        _topicSearchOpen = false;
        channelSearchController.clear();
      });
    }
    unawaited(_animateRail(!railExpandedTarget));
  }

  /// The picker shares one animated seam with the avatar dock, matching PWA.
  /// Keep both rails mounted and retain their scroll state while it moves.
  Future<void> _prefetchSwitchChannels(Json room) async {
    try {
      await _requestChannels(room['id'], warm: true);
    } catch (_) {
      /* foreground load handles errors */
    }
  }

  Future<void> _openRoom(Json room) async {
    // A partial navigation payload may omit the topic flag. Prefer the
    // conversation list's metadata; new groups explicitly return false.
    if (room['type'] == 'group' && room['hasTopics'] is! bool) {
      final known = conversations
          .where((item) => item['id'] == room['id'])
          .firstOrNull;
      if (known?['hasTopics'] is bool) {
        room = {...room, ...known!};
      } else {
        final request = ++railNavigationGeneration;
        final epoch = widget.api.generation;
        try {
          final rows = await _requestChannels(room['id']);
          if (!mounted ||
              request != railNavigationGeneration ||
              epoch != widget.api.generation) {
            return;
          }
          room = {
            ...room,
            'hasTopics': rows.any((item) => (item['id'] as num?)?.toInt() != 0),
          };
        } catch (error) {
          if (mounted &&
              request == railNavigationGeneration &&
              epoch == widget.api.generation) {
            _show('Không xác định được danh sách kênh: $error');
          }
          return;
        }
      }
    }
    final hasTopics = room['type'] == 'group' && room['hasTopics'] == true;
    if (_pendingGroupSwitch != null) {
      if (room['id'] == pickerGroup?['id']) {
        _cancelGroupSwitch();
        unawaited(_animateRail(false));
        return;
      }
      _pendingGroupSwitch = room;
      if (hasTopics) unawaited(_prefetchSwitchChannels(room));
      return;
    }
    // Reversing the same picker must not invalidate its pending API result.
    if (hasTopics && pickerGroup?['id'] == room['id'] && active == null) {
      _toggleAvatarSplit();
      return;
    }
    if (pickerGroup != null && active == null) {
      _pendingGroupSwitch = room;
      final revision = ++_groupSwitchRevision;
      if (hasTopics) unawaited(_prefetchSwitchChannels(room));
      // Finish retracting the old pane before opening any target room.
      // The latest tap wins while the current animation completes.
      await _animateRail(true);
      if (!mounted || revision != _groupSwitchRevision) return;
      final next = _pendingGroupSwitch;
      _pendingGroupSwitch = null;
      if (next == null) return;
      room = next;
    }
    final navigation = ++railNavigationGeneration;
    if (room['type'] != 'group' || room['hasTopics'] != true) {
      _topicSearchFocus.unfocus();
      setState(() {
        _topicSearchOpen = false;
        pickerGroup = null;
        channels = [];
        generalChannel = null;
        channelSearchController.clear();
      });
      railExpandedTarget = true;
      railSplitController.value = 1;
      await _loadMessages(room);
      return;
    }

    // The outgoing pane has retracted; reveal the new group immediately.
    if (pickerGroup == null || active != null) railSplitController.value = 1;
    railExpandedTarget = false;
    final cachedChannels = _takeWarmChannels(room['id']);
    _captureDraft();
    if (localReady) unawaited(_persistDraft());
    setState(() {
      active = null;
      messageLoadGeneration++;
      pickerGroup = room;
      channels = (cachedChannels ?? <Json>[])
          .where((item) => (item['id'] as num?)?.toInt() != 0)
          .toList();
      generalChannel = cachedChannels
          ?.where((item) => (item['id'] as num?)?.toInt() == 0)
          .firstOrNull;
      channelSearchController.clear();
      _topicSearchOpen = false;
      selectedChannelId = 0;
      channelsLoading = cachedChannels == null;
    });
    widget.onConversationChanged(false);
    // The fixed-width channel pane is already mounted when the seam starts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pickerGroup?['id'] == room['id'] && !railExpandedTarget) {
        unawaited(_animateRail(false));
      }
    });
    try {
      final data = await _requestChannels(room['id']);
      if (!mounted ||
          navigation != railNavigationGeneration ||
          pickerGroup?['id'] != room['id']) {
        return;
      }
      if (!data.any((item) => (item['id'] as num?)?.toInt() != 0)) {
        final ordinary = {
          ...room,
          'hasTopics': false,
          'topicNames': <String>[],
        };
        setState(() {
          pickerGroup = null;
          channels = [];
          generalChannel = null;
          channelsLoading = false;
          conversations = conversations
              .map(
                (item) => item['id'] == room['id']
                    ? {...item, 'hasTopics': false, 'topicNames': <String>[]}
                    : item,
              )
              .toList();
        });
        railExpandedTarget = true;
        railSplitController.value = 1;
        await _loadMessages(ordinary);
        return;
      }
      final topicNames = data
          .where((item) => (item['id'] as num?)?.toInt() != 0)
          .map((item) => item['name'].toString())
          .toList();
      setState(() {
        pickerGroup = {...pickerGroup!, 'topicNames': topicNames};
        conversations = conversations
            .map(
              (item) => item['id'] == room['id']
                  ? {...item, 'topicNames': topicNames}
                  : item,
            )
            .toList();
        generalChannel = data
            .where((item) => (item['id'] as num?)?.toInt() == 0)
            .firstOrNull;
        channels = data
            .where((item) => (item['id'] as num?)?.toInt() != 0)
            .toList();
        channelsLoading = false;
      });
    } catch (error) {
      if (!mounted ||
          navigation != railNavigationGeneration ||
          pickerGroup?['id'] != room['id']) {
        return;
      }
      setState(() => channelsLoading = false);
      _show('Không tải được danh sách kênh: $error');
    }
  }

  Future<void> _openChannel(int id) async {
    final group = pickerGroup;
    if (group == null) return;
    _topicSearchFocus.unfocus();
    await _loadMessages(group, channelId: id);
  }

  Future<void> _refreshPins(Json room) async {
    final api = widget.api;
    final epoch = api.generation;
    final revision = ++_pinsReadRevision;
    bool current() =>
        mounted &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        revision == _pinsReadRevision;
    try {
      final items = objects(
        await api.request('GET', '/api/conversations/${room['id']}/pins'),
      );
      if (!current()) return;
      final oldIds = pinnedMessages
          .map((pin) => object(pin['message'])['id'])
          .toSet();
      final now = DateTime.now();
      setState(() {
        if (_pinsLoadedRoom == room['id']) {
          for (final pin in items) {
            final id = object(pin['message'])['id'];
            if (id is num &&
                !oldIds.contains(id) &&
                _pendingMessagePin?.id != id) {
              _pinAnimationStarts[id] = now;
            }
          }
        }
        _pinsLoadedRoom = room['id'];
        pinnedMessages = items;
        _pinAnimationStarts.removeWhere(
          (id, start) =>
              now.difference(start) > MessagePinBadge.duration &&
              _pendingMessagePin?.id != id,
        );
      });
    } catch (error) {
      // Preserve the last confirmed pins on transient network errors.
      if (current() &&
          error is ApiError &&
          [401, 403, 404].contains(error.status)) {
        setState(() {
          pinnedMessages = [];
          _pinAnimationStarts.clear();
        });
      }
    }
  }

  Future<void> _toggleMessagePin(Json message) async {
    final room = active;
    final id = message['id'];
    if (room == null || id is! num || pinBusy) return;
    final api = widget.api;
    final epoch = api.generation;
    final pinned = _isMessagePinned(message);
    final doneMessage = tr(
      context,
      pinned ? 'chat.pins.unpinned' : 'chat.pins.pinned',
    );
    final failedMessage = tr(context, 'chat.pins.updateFailed');
    final pending = (
      roomId: room['id'],
      epoch: epoch,
      id: id,
      desired: !pinned,
    );
    bool current() =>
        mounted &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        _pendingMessagePin == pending;
    setState(() {
      pinBusy = true;
      _pendingMessagePin = pending;
      _pinAnimationStarts.removeWhere(
        (_, start) =>
            DateTime.now().difference(start) > MessagePinBadge.duration,
      );
      if (!pinned) _pinAnimationStarts[id] = DateTime.now();
    });
    try {
      await api.request(
        pinned ? 'DELETE' : 'PUT',
        '/api/messages/${id.toInt()}/pin',
      );
      if (!current()) return;
      setState(() {
        pinnedMessages = [
          if (!pinned)
            {
              'message': message,
              'pinnedAt': DateTime.now().toUtc().toIso8601String(),
              'pinnedById': api.user['id'],
              'pinnedByUsername': api.user['username'],
              'pinnedByDisplayName': api.user['displayName'],
            },
          for (final pin in pinnedMessages)
            if (object(pin['message'])['id'] != id) pin,
        ];
      });
      await _refreshPins(room);
      if (current()) _show(doneMessage);
    } catch (_) {
      if (current()) {
        _pinAnimationStarts.remove(id);
        _show(failedMessage);
      }
    } finally {
      if (mounted &&
          (_pendingMessagePin == pending ||
              identical(api, widget.api) && api.generation == epoch)) {
        setState(() {
          if (_pendingMessagePin == pending) _pendingMessagePin = null;
          pinBusy = false;
        });
      }
    }
  }

  Future<void> _toggleConversationPin(Json room) async {
    final id = room['id'];
    if (id is! num || pinBusy) return;
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final doneMessage = tr(
      context,
      pinned ? 'chat.pins.roomUnpinned' : 'chat.pins.roomPinned',
    );
    final failedMessage = tr(context, 'chat.pins.roomUpdateFailed');
    setState(() => pinBusy = true);
    try {
      await widget.api.request(
        pinned ? 'DELETE' : 'PUT',
        '/api/conversations/${id.toInt()}/pin',
      );
      await _refresh();
      if (mounted) _show(doneMessage);
    } catch (_) {
      if (mounted) _show(failedMessage);
    } finally {
      if (mounted) setState(() => pinBusy = false);
    }
  }

  Future<void> _toggleConversationNotifications(
    Json room, {
    int? muteMinutes,
  }) async {
    if (notificationBusy) return;
    final id = (room['id'] as num?)?.toInt();
    if (id == null) return;
    setState(() => notificationBusy = true);
    final nextMuted = muteMinutes != null || room['muted'] != true;
    try {
      var mentionNotifications = muteMinutes != null || !nextMuted;
      final group = room['type'] == 'group';
      if (group) {
        final current = object(
          await widget.api.request(
            'GET',
            '/api/conversations/$id/notification-settings',
          ),
        );
        if (current['mentionNotifications'] is! bool) {
          throw const ApiError('Không đọc được cấu hình @Tag của nhóm.');
        }
        // Muting normal messages does NOT mute explicit @mentions.
        mentionNotifications = current['mentionNotifications'] == true;
      }
      final result = object(
        await widget.api
            .request('PUT', '/api/conversations/$id/notification-settings', {
              'messageNotifications': muteMinutes != null || !nextMuted,
              'mentionNotifications': mentionNotifications,
              'muteMinutes': ?muteMinutes,
            }),
      );
      if (result['messageNotifications'] is! bool) {
        throw const ApiError('Backend chưa hỗ trợ cấu hình thông báo.');
      }
      if (muteMinutes != null && result['messageNotifications'] == true) {
        throw const ApiError(
          'Backend chưa hỗ trợ tắt thông báo theo thời hạn.',
        );
      }
      final muted = (group || muteMinutes != null)
          ? result['messageNotifications'] != true
          : result['messageNotifications'] != true &&
                result['mentionNotifications'] != true;
      if (!mounted) return;
      setState(() {
        for (final conversation in conversations) {
          if (conversation['id'] == id) {
            conversation['muted'] = muted;
          }
        }
        if (active?['id'] == id) active!['muted'] = muted;
      });
      _show(
        muted ? 'Đã tắt thông báo hội thoại.' : 'Đã bật thông báo hội thoại.',
      );
    } catch (error) {
      _show('Không cập nhật được thông báo: $error');
    } finally {
      if (mounted) setState(() => notificationBusy = false);
    }
  }

  Future<void> _moveConversationToFolder(Json room) async {
    try {
      final categories = objects(
        await widget.api.request('GET', '/api/conversation-categories'),
      );
      if (!mounted) return;
      final selected = await showChatChoiceSheet<int>(
        context,
        title: 'Chuyển vào thư mục',
        compactOptions: true,
        options: [
          for (final category in [
            <String, dynamic>{'id': 0, 'name': 'Không thuộc thư mục'},
            ...categories,
          ])
            ChatSheetChoice(
              value: (category['id'] as num).toInt(),
              label: category['name']?.toString() ?? '',
              leading: const AppIcon(
                LucideIcons.folder,
                color: socoBlue,
                size: 16,
              ),
            ),
        ],
        selected: ((room['categoryId'] ?? 0) as num).toInt(),
      );
      if (selected == null || !mounted) return;
      await widget.api.request(
        'PUT',
        '/api/conversations/${room['id']}/category',
        {'categoryId': selected == 0 ? null : selected},
      );
      if (!mounted) return;
      setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['categoryId'] = selected == 0 ? null : selected;
          }
        }
        if (active?['id'] == room['id']) {
          active!['categoryId'] = selected == 0 ? null : selected;
        }
      });
      if (_railCategoryId != null) unawaited(_loadFolderPage());
      _show('Đã cập nhật thư mục hội thoại.');
    } catch (error) {
      if (mounted) _show('Không cập nhật được thư mục: $error');
    }
  }

  Future<void> _setReadState(Json room, bool unread) async {
    try {
      await widget.api.request(
        'PUT',
        '/api/conversations/${room['id']}/read-state',
        {'unread': unread},
      );
      if (!mounted) return;
      setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['manualUnread'] = unread;
            if (!unread) item['unreadCount'] = 0;
          }
        }
      });
      await _refresh();
    } catch (error) {
      if (mounted) _show('Không cập nhật được trạng thái đọc: $error');
    }
  }

  Future<void> _chooseMuteDuration(Json room) async {
    final minutes = await showChatChoiceSheet<int>(
      context,
      title: 'Tắt thông báo',
      compactOptions: true,
      options: [
        for (final duration in {
          60: '1 giờ',
          240: '4 giờ',
          1440: '24 giờ',
          10080: '7 ngày',
        }.entries)
          ChatSheetChoice(
            value: duration.key,
            label: duration.value,
            leading: const AppIcon(
              LucideIcons.bellOff,
              size: 16,
              color: socoBlue,
            ),
          ),
        const ChatSheetChoice(
          value: 0,
          label: 'Vô thời hạn',
          leading: AppIcon(LucideIcons.bellOff, size: 16, color: socoBlue),
        ),
      ],
    );
    if (mounted && minutes != null) {
      await _toggleConversationNotifications(
        room,
        muteMinutes: minutes == 0 ? null : minutes,
      );
    }
  }

  Future<void> _openLockedChats() async {
    final hasPin = _chatLockStore.state.value.hasPin;
    final unlocked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            ChatLockPinScreen(store: _chatLockStore, setupMode: !hasPin),
      ),
    );
    if (!mounted || unlocked != true) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LockedChatsScreen(
          api: widget.api,
          store: _chatLockStore,
          conversations: conversations,
          onOpenRoom: _openRoom,
        ),
      ),
    );
  }

  Future<void> _toggleRoomLock(Json room) async {
    final id = (room['id'] as num?)?.toInt();
    if (id == null) return;
    final locked = _chatLockStore.state.value.lockedRoomIds.contains(id);
    if (!locked && !_chatLockStore.state.value.hasPin) {
      final created = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              ChatLockPinScreen(store: _chatLockStore, setupMode: true),
        ),
      );
      if (!mounted || created != true) return;
    }
    await _chatLockStore.toggleRoomLock(id, !locked);
  }

  Future<void> _copySelectedMessages() async {
    final lines = messages
        .where((m) {
          final id = (m['id'] as num?)?.toInt();
          return id != null && _selectedMessageIds.contains(id);
        })
        .map((m) => m['text']?.toString() ?? '')
        .where((text) => text.isNotEmpty)
        .join('\n');
    if (lines.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: lines));
      if (mounted) _show(tr(context, 'common.saved'));
    }
    if (mounted) setState(() => _selectedMessageIds.clear());
  }

  Future<void> _roomActions(Json room) async {
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final roomId = (room['id'] as num?)?.toInt();
    final roomLocked =
        roomId != null &&
        _chatLockStore.state.value.lockedRoomIds.contains(roomId);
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
              leading: const AppIcon(LucideIcons.eye, size: 20),
              title: Text(tr(sheetContext, 'chat.peekOpen')),
              onTap: () {
                Navigator.pop(sheetContext);
                final raw = room['lastMessage']?.toString().trim() ?? '';
                unawaited(
                  showChatPeekDialog(
                    context,
                    api: widget.api,
                    room: room,
                    preview: raw.isNotEmpty
                        ? conversationMessagePreview(raw)
                        : tr(context, 'inbox.start'),
                    locked: roomLocked,
                    onOpen: () => _openRoom(room),
                    onTogglePin: () => _toggleConversationPin(room),
                    onToggleLock: () => _toggleRoomLock(room),
                  ),
                );
              },
            ),
            ListTile(
              leading: AppIcon(
                roomLocked ? LucideIcons.lockOpen : LucideIcons.lock,
                size: 20,
              ),
              title: Text(
                tr(
                  sheetContext,
                  roomLocked ? 'chatLock.unlockRoom' : 'chatLock.lockRoom',
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                unawaited(_toggleRoomLock(room));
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

  String _replyAuthor(Json message) => messageAuthorLabel(
    message: message,
    viewer: widget.api.user,
    room: active ?? {},
    fallback: tr(context, 'chat.pins.unknownUser'),
  );

  List<Json> get _channelPins => pinnedMessages.where((item) {
    final raw = item['message'];
    return raw is Map<String, dynamic> &&
        (raw['channelId'] as num? ?? 0).toInt() == selectedChannelId;
  }).toList();

  bool _isMessagePinned(Json message) {
    if (message['deleted'] == true) return false;
    final pending = _pendingMessagePin;
    if (pending != null &&
        pending.roomId == active?['id'] &&
        pending.epoch == widget.api.generation &&
        pending.id == message['id']) {
      return pending.desired;
    }
    return _channelPins.any(
      (pin) => object(pin['message'])['id'] == message['id'],
    );
  }

  Future<void> _jumpToMessage(Json message) async {
    final id = (message['id'] as num?)?.toInt();
    final room = active;
    if (id == null || room == null) return;
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    var revision = ++_pinJumpRevision;
    final goneMessage = tr(context, 'chat.pins.gone');
    final failedMessage = tr(context, 'chat.pins.jumpFailed');
    bool current() =>
        mounted &&
        revision == _pinJumpRevision &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        selectedChannelId == channel;
    setState(() {
      _pinJumpLoading = true;
      if (searchingMessages) {
        searchingMessages = false;
        searchGeneration++;
        searchDebounce?.cancel();
        serverSearchResults = null;
        _messageSearchFocus.unfocus();
      }
    });
    try {
      if (!messages.any((row) => row['id'] == id)) {
        final path =
            '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel';
        final windows = await Future.wait([
          api.request('GET', '$path&limit=20&before=$id'),
          api.request('GET', '$path&limit=80&after=${id - 1}'),
        ]);
        if (!current()) return;
        final older = objects(windows[0]);
        final around = [...older, ...objects(windows[1])];
        if (!around.any((row) => row['id'] == id && row['deleted'] != true)) {
          _show(goneMessage);
          return;
        }
        // Keep the recent contiguous window and at most one explicit gap.
        final recent = messages
            .where(
              (row) =>
                  messageGapBefore == null ||
                  (row['id'] as num) >= messageGapBefore!,
            )
            .toList();
        final overlap = around.any(
          (row) => recent.any((m) => m['id'] == row['id']),
        );
        final byId = {
          for (final row in [...around, ...recent]) row['id']: row,
        };
        // Also discards history loads started while this jump was in flight.
        revision = ++_pinJumpRevision;
        setState(() {
          messages = byId.values.toList()
            ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
          hasOlderMessages = older.length == 20;
          messageGapBefore =
              !overlap &&
                  recent.isNotEmpty &&
                  (around.last['id'] as num) < (recent.first['id'] as num)
              ? (recent.first['id'] as num).toInt()
              : null;
        });
      }
      if (!current()) return;
      setState(() => _pinJumpAnchor = id);
      await WidgetsBinding.instance.endOfFrame;
      if (!current() || !scrollController.hasClients) return;
      final position = scrollController.position;
      if (!position.hasContentDimensions) return;
      await scrollController.animateTo(
        0.0
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
        duration: SocoTokens.motionNormal,
        curve: Curves.easeOutCubic,
      );
      if (current()) _syncMessageScroll();
    } catch (_) {
      if (current()) _show(failedMessage);
    } finally {
      if (current()) setState(() => _pinJumpLoading = false);
    }
  }

  Future<void> _showPinnedMessages() async {
    final room = active;
    if (room == null || _channelPins.isEmpty) return;
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    final selected = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => PinnedMessagesSheet(
        pins: _channelPins,
        authorLabel: _replyAuthor,
        directUsername: room['otherUsername']?.toString(),
        viewerId: api.user['id'],
        fetchProfileImage: !api.isDemo,
      ),
    );
    if (!mounted ||
        selected == null ||
        !identical(api, widget.api) ||
        api.generation != epoch ||
        active?['id'] != room['id'] ||
        selectedChannelId != channel) {
      return;
    }
    await _jumpToMessage(selected);
  }

  Widget _pinnedPanel() {
    final pins = _channelPins;
    if (pins.isEmpty) return const SizedBox.shrink();
    final message = object(pins.first['message']);
    return Material(
      key: const ValueKey('conversation-pinned-panel'),
      color: context.sovo.surface2,
      child: ListTile(
        key: ValueKey('pinned-message-${message['id']}'),
        dense: true,
        leading: AppIcon(LucideIcons.pin, color: context.sovo.accent, size: 19),
        title: Text(
          message['text']?.toString().trim().isNotEmpty == true
              ? message['text'].toString()
              : tr(context, 'chat.pins.attachment'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: _pinJumpLoading ? null : _showPinnedMessages,
        trailing: pins.length > 1
            ? IconButton(
                key: const ValueKey('pinned-messages-expand'),
                tooltip: tr(context, 'chat.pins.viewAll'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  side: BorderSide.none,
                ),
                onPressed: _pinJumpLoading ? null : _showPinnedMessages,
                icon: const AppIcon(LucideIcons.chevronDown, size: 20),
              )
            : null,
      ),
    );
  }

  void _closeConversation() {
    _captureDraft();
    if (localReady) unawaited(_persistDraft());
    setState(() {
      active = null;
      messageLoadGeneration++;
      _clearTranslationChoices();
      unreadMessageId = null;
      _pinJumpAnchor = null;
      _pinJumpRevision++;
      _pinJumpLoading = false;
      messageGapBefore = null;
      messages = [];
      pinnedMessages = [];
      _resetPinPresentation();
      pendingAttachments = [];
      replyingTo = null;
      messageController.clear();
    });
    widget.onConversationChanged(false);
  }

  Future<void> _send({
    List<Json> attachments = const [],
    bool quickLike = false,
    String? sharedText,
  }) async {
    final text = quickLike
        ? '👍'
        : (sharedText ?? messageController.text.trim());
    final ownsDraft = !quickLike && sharedText == null;
    final outgoingAttachments = quickLike
        ? <Json>[]
        : [...pendingAttachments, ...attachments];
    if (active == null ||
        conversationBlocked ||
        uploading ||
        !localReady ||
        (text.isEmpty && outgoingAttachments.isEmpty)) {
      return;
    }
    if (localChat.outbox.length >= 100) {
      _show('Hàng đợi đã đầy. Thử gửi lại tin nhắn đang chờ.');
      return;
    }
    final room = active!;
    final channel = selectedChannelId;
    final scope = draftScope;
    final state = localChat;
    if (!state.current) return;
    final id = ChatLocalState.clientId();
    final row = <String, dynamic>{
      'clientId': id,
      'roomId': room['id'],
      'channelId': channel,
      'status': 'saving',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      if (ownsDraft && replyingTo != null) 'reply': {...replyingTo!},
      'body': <String, dynamic>{
        'text': text,
        'clientId': id,
        if (room['type'] == 'group') 'channelId': channel,
        if (ownsDraft && replyingTo != null)
          'replyToMessageId': replyingTo!['id'],
        if (outgoingAttachments.isNotEmpty) 'attachments': outgoingAttachments,
      },
    };
    _captureDraft();
    setState(() {
      state.outbox.add(row);
      if (ownsDraft) {
        messageController.clear();
        pendingAttachments = [];
        replyingTo = null;
        if (scope != null) state.drafts.remove(scope);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(state, localChat) && draftScope == scope) {
        unawaited(_scrollToBottom());
      }
    });
    try {
      await state.persistQueued(row);
      if (!mounted || !identical(state, localChat) || !state.current) return;
    } catch (_) {
      // Retain the unsent bubble rather than overwrite a newer draft.
      // The row is not sendable until retry has persisted it successfully.
      row['status'] = 'failed';
      if (state.current) {
        state.changes.add(null);
        // Best effort only: storage may still be unavailable.
        unawaited(state.persist().catchError((Object _) {}));
      }
      if (mounted && identical(state, localChat) && state.current) {
        _show('Không lưu được hàng đợi. Tin nhắn chưa được gửi.');
      }
      return;
    }
    unawaited(_drainOutbox());
  }

  Future<void> _drainOutbox() async {
    if (!mounted || !localReady || !appForeground) return;
    try {
      await localChat.drain(foreground: () => mounted && appForeground);
    } catch (_) {
      // A later foreground retry can recover a transient storage failure.
    }
  }

  // Pending messages are a presentation-only projection. Never put synthetic
  // identifiers in the history cache, read acknowledgements or message API.
  List<Json> _timelineRows(List<Json> confirmed) {
    if (searchingMessages) return confirmed;
    final acknowledged = {
      for (final message in confirmed)
        if (message['clientId'] != null) message['clientId'],
    };
    return [
      ...confirmed,
      for (final row in pendingOutgoing)
        if (!acknowledged.contains(row['clientId']))
          {
            ...object(row['body']),
            'id': 'outbox-${row['clientId']}',
            'senderId': widget.api.user['id'],
            'createdAt': row['createdAt'],
            if (row['reply'] is Map) ...{
              'replyToSender': object(row['reply'])['sender'],
              'replyToText': object(row['reply'])['text'],
            },
            '_outboxRow': row,
          },
    ];
  }

  Object _timelineKey(Json message) {
    final clientId = message['clientId'];
    return clientId is String && clientId.isNotEmpty
        ? 'client-$clientId'
        : message['id'];
  }

  String _deliveryLabel(String state) {
    final labels = switch (_composerLocale()) {
      'en' => ('Sending', 'Sent', 'Seen', 'Not sent'),
      'zh' => ('发送中', '已发送', '已读', '发送失败'),
      'ja' => ('送信中', '送信済み', '既読', '送信失敗'),
      'ko' => ('전송 중', '전송됨', '읽음', '전송 실패'),
      _ => ('Đang gửi', 'Đã gửi', 'Đã xem', 'Không gửi được'),
    };
    return switch (state) {
      'failed' => labels.$4,
      'seen' => labels.$3,
      'sent' => labels.$2,
      _ => labels.$1,
    };
  }

  Future<void> _retryOutgoing(Json row) async {
    try {
      await localChat.retry(row);
      await _drainOutbox();
    } catch (_) {
      if (mounted) _show('Không lưu được yêu cầu gửi lại.');
    }
  }

  Future<void> _pickAttachment({bool mediaOnly = false}) async {
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    if (roomId == null || uploading) return;
    final remaining = 10 - pendingAttachments.length;
    if (remaining <= 0) {
      _show('Một tin nhắn có tối đa 10 tệp đính kèm.');
      return;
    }
    final files = await FilePicker.pickFiles(
      type: mediaOnly ? FileType.media : FileType.any,
    );
    if (files.isEmpty ||
        !mounted ||
        active?['id'] != roomId ||
        selectedChannelId != channelId) {
      return;
    }
    setState(() => uploading = true);
    try {
      final staged = <Json>[];
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        staged.add(
          await widget.api.upload(
            'chat',
            file.name,
            lookupMimeType(file.name, headerBytes: bytes) ??
                'application/octet-stream',
            bytes,
          ),
        );
      }
      if (mounted &&
          active?['id'] == roomId &&
          selectedChannelId == channelId) {
        setState(() => pendingAttachments.addAll(staged));
        _saveDraftSoon();
      }
    } catch (value) {
      _show(value.toString());
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  void _clearTranslationChoices() {
    _translationRevision++;
    _originalMessageIds.clear();
    _manualTranslationIds.clear();
  }

  static final _translationLetters = RegExp(r'\p{L}', unicode: true);

  bool _canTranslateMessage(Json message) {
    final text = message['text']?.toString().trim() ?? '';
    return message['senderId'] != widget.api.user['id'] &&
        message['deleted'] != true &&
        !isGiphyMedia(text) &&
        _translationLetters.hasMatch(text);
  }

  bool _hasDistinctTranslation(Json message) {
    final original = message['text']?.toString().trim() ?? '';
    final translated = message['translatedText']?.toString().trim() ?? '';
    return _canTranslateMessage(message) &&
        message['translationLanguage'] == targetLanguage &&
        translated.isNotEmpty &&
        translated != original;
  }

  bool _showsTranslation(Json message) {
    final id = (message['id'] as num).toInt();
    return _hasDistinctTranslation(message) &&
        (autoTranslate || _manualTranslationIds.contains(id)) &&
        !_originalMessageIds.contains(id);
  }

  Future<void> _translateHistoryInBatches(
    List<Json> rows,
    String target,
    bool Function() current,
  ) async {
    final candidates = rows.reversed
        .where(
          (message) =>
              _canTranslateMessage(message) &&
              (message['translatedText']?.toString().isEmpty ?? true),
        )
        .toList();
    // Prioritize recent messages; avoid starting hundreds of translations at once.
    for (
      var offset = 0;
      offset < candidates.length && current() && autoTranslate;
      offset += 4
    ) {
      await Future.wait(
        candidates
            .skip(offset)
            .take(4)
            .map(
              (message) => _translate(message, target: target, silent: true),
            ),
      );
    }
  }

  Future<void> _translate(
    Json message, {
    String? target,
    bool silent = false,
  }) async {
    if (!_canTranslateMessage(message) || (silent && !autoTranslate)) return;
    final language = target ?? targetLanguage;
    final visit = messageLoadGeneration;
    final api = widget.api;
    final epoch = api.generation;
    final id = (message['id'] as num).toInt();
    final original = message['text'];
    final translationRevision = _translationRevision;
    try {
      final result = object(
        await widget.api.request('POST', '/api/translate', {
          'text': message['text'],
          'target': language,
          'messageId': message['id'],
        }),
      );
      if (!mounted ||
          visit != messageLoadGeneration ||
          language != targetLanguage ||
          !identical(api, widget.api) ||
          api.generation != epoch ||
          translationRevision != _translationRevision ||
          (silent && !autoTranslate)) {
        return;
      }
      setState(() {
        for (final row in [message, ...messages]) {
          if (row['id'] != id ||
              row['text'] != original ||
              row['deleted'] == true) {
            continue;
          }
          row['translatedText'] = result['translatedText'];
          row['translationLanguage'] = language;
        }
        if (!silent) {
          _manualTranslationIds.add(id);
          _originalMessageIds.remove(id);
        }
      });
    } catch (value) {
      if (!silent) _show(value.toString());
    }
  }

  Future<void> _saveTranslationSettings({String? target, bool? enabled}) async {
    final nextTarget = target ?? targetLanguage;
    final nextEnabled = enabled ?? autoTranslate;
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/preferences', {
          'targetLanguage': nextTarget,
          'autoTranslate': nextEnabled,
          'appLocale': appLocale,
        }),
      );
      if (!mounted) return;
      setState(() {
        final language = updated['targetLanguage']?.toString() ?? nextTarget;
        if (targetLanguage != language) _clearTranslationChoices();
        targetLanguage = language;
        autoTranslate = updated['autoTranslate'] != false;
        if (!autoTranslate) _clearTranslationChoices();
        appLocale = updated['appLocale']?.toString() ?? appLocale;
        for (final message in messages) {
          if (message['translationLanguage'] != targetLanguage) {
            message.remove('translatedText');
          }
        }
      });
      recentHistory.clear();
      if (autoTranslate) {
        final visit = messageLoadGeneration;
        final language = targetLanguage;
        await _translateHistoryInBatches(
          messages,
          language,
          () =>
              mounted &&
              visit == messageLoadGeneration &&
              language == targetLanguage &&
              autoTranslate,
        );
      }
    } catch (value) {
      _show(value.toString());
    }
  }

  Future<void> _showTranslationSettings() async {
    var selected = targetLanguage;
    var enabled = autoTranslate;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final scheme = Theme.of(context).colorScheme;
          return SafeArea(
            child: ConstrainedBox(
              key: const ValueKey('chat-translation-sheet'),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChatSheetHeader(
                    title: tr(sheetContext, 'chat.translationSettingsTitle'),
                    closeKey: const ValueKey('chat-translation-close'),
                    onClose: () => Navigator.pop(sheetContext),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Material(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: ListTileTheme(
                          data: ListTileThemeData(
                            minTileHeight: 56,
                            visualDensity: VisualDensity.standard,
                            iconColor: scheme.primary,
                            subtitleTextStyle: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                minTileHeight: 56,
                                visualDensity: VisualDensity.standard,
                                leading: const AppIcon(LucideIcons.sparkles),
                                title: Text(tr(context, 'translation.title')),
                                subtitle: Text(
                                  tr(context, 'translation.subtitle'),
                                ),
                                trailing: Switch(
                                  key: const ValueKey('chat-auto-translate'),
                                  value: enabled,
                                  onChanged: (value) {
                                    setSheetState(() => enabled = value);
                                    _saveTranslationSettings(enabled: value);
                                  },
                                ),
                              ),
                              const Divider(height: 1),
                              ConstrainedBox(
                                key: const ValueKey(
                                  'chat-translation-language',
                                ),
                                constraints: const BoxConstraints(
                                  minHeight: 56,
                                ),
                                child: ListTile(
                                  leading: const AppIcon(LucideIcons.languages),
                                  title: Text(
                                    tr(context, 'profile.translationLanguage'),
                                  ),
                                  subtitle: Text(languageName(selected)),
                                  trailing: const AppIcon(
                                    LucideIcons.chevronRight,
                                  ),
                                  onTap: () async {
                                    final target = await showLanguagePicker(
                                      sheetContext,
                                      selected: selected,
                                      title: tr(
                                        sheetContext,
                                        'profile.translationLanguage',
                                      ),
                                    );
                                    if (target == null || !context.mounted) {
                                      return;
                                    }
                                    setSheetState(() => selected = target);
                                    await _saveTranslationSettings(
                                      target: target,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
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

  Future<void> _recall(Json message) async {
    try {
      final updated = object(
        await widget.api.request('DELETE', '/api/messages/${message['id']}'),
      );
      _replaceMessage(updated);
    } catch (value) {
      _show(value.toString());
    }
  }

  final _pendingReactions = <String, List<Json>>{};
  String _reactionKey(Json message) =>
      '${widget.api.generation}:${message['id']}';
  List<Json> _visibleReactions(Json message) =>
      _pendingReactions[_reactionKey(message)] ?? objects(message['reactions']);

  Future<void> _react(Json message, String emoji) async {
    final api = widget.api;
    final epoch = api.generation;
    final key = _reactionKey(message);
    if (_pendingReactions.containsKey(key)) return;
    final optimistic = optimisticMessageReactions(
      objects(message['reactions']),
      emoji,
    );
    setState(() => _pendingReactions[key] = optimistic);
    bool current() =>
        mounted && identical(api, widget.api) && api.generation == epoch;
    try {
      final updated = object(
        await api.request('POST', '/api/messages/${message['id']}/reactions', {
          'emoji': emoji,
        }),
      );
      if (current()) _replaceMessage(updated);
    } catch (value) {
      if (current()) _show(value.toString());
    } finally {
      if (identical(_pendingReactions[key], optimistic)) {
        if (mounted) {
          setState(() => _pendingReactions.remove(key));
        } else {
          _pendingReactions.remove(key);
        }
      }
    }
  }

  void _replaceMessage(Json updated) {
    if (!mounted) return;
    setState(() {
      messages = [
        for (final item in messages)
          if (item['id'] == updated['id']) updated else item,
      ];
      pinnedMessages = [
        for (final pin in pinnedMessages)
          if (object(pin['message'])['id'] == updated['id'])
            {...pin, 'message': updated}
          else
            pin,
      ];
      final search = serverSearchResults;
      if (search != null) {
        serverSearchResults = [
          for (final item in search)
            if (item['id'] == updated['id']) updated else item,
        ];
      }
    });
  }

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

  final _notes = <String>[];
  bool _writingNotes = false;
  bool _notesReady = false;
  String get _notesKey => 'sovo.saved.${widget.api.user['id']}';

  Future<void> _readNotes() async {
    final key = _notesKey;
    try {
      final raw = widget.api.isDemo
          ? null
          : await widget.api.storage.read(key: key);
      if (!mounted || key != _notesKey) return;
      final notes = raw == null
          ? <String>[
              if (widget.api.isDemo && widget.api.user['demoNote'] is String)
                widget.api.user['demoNote'] as String,
            ]
          : List<String>.from(jsonDecode(raw) as List);
      setState(() {
        _notes
          ..clear()
          ..addAll(notes);
        _notesReady = true;
      });
    } catch (_) {
      if (mounted) _show(tr(context, 'chat.localError'));
    }
  }

  Future<bool> _writeNotes(List<String> notes) async {
    if (_writingNotes || !_notesReady) return false;
    final key = _notesKey;
    _writingNotes = true;
    try {
      if (!widget.api.isDemo) {
        await widget.api.storage.write(key: key, value: jsonEncode(notes));
      }
      if (!mounted || key != _notesKey) return false;
      setState(() {
        _notes
          ..clear()
          ..addAll(notes);
      });
      return true;
    } catch (_) {
      if (mounted) _show(tr(context, 'chat.localError'));
      return false;
    } finally {
      _writingNotes = false;
    }
  }

  Future<void> _savedMessages() async {
    if (!_notesReady) await _readNotes();
    if (!mounted || !_notesReady) return;
    final input = GlobalKey<FormFieldState<String>>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          child: SafeArea(
            child: FractionallySizedBox(
              heightFactor: .82,
              child: Column(
                children: [
                  ListTile(
                    title: Text(tr(sheet, 'chat.savedTitle')),
                    trailing: CloseButton(
                      onPressed: () => Navigator.pop(sheet),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _notes.length,
                      itemBuilder: (_, i) => ListTile(
                        title: SelectableText(_notes[i]),
                        trailing: IconButton(
                          tooltip: tr(sheet, 'chat.removeNote'),
                          icon: const AppIcon(LucideIcons.trash2),
                          onPressed: () async {
                            if (await _writeNotes([..._notes]..removeAt(i)) &&
                                sheet.mounted) {
                              update(() {});
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextFormField(
                      key: input,
                      maxLines: 2,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: tr(sheet, 'chat.localNote'),
                        suffixIcon: IconButton(
                          key: const ValueKey('saved-add'),
                          tooltip: tr(sheet, 'chat.saveText'),
                          icon: const AppIcon(LucideIcons.plus),
                          onPressed: () async {
                            final value =
                                input.currentState?.value?.trim() ?? '';
                            if (value.isNotEmpty &&
                                await _writeNotes([value, ..._notes]) &&
                                sheet.mounted) {
                              if (input.currentState?.value?.trim() == value) {
                                input.currentState?.reset();
                              }
                              update(() {});
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _savedRow() => ListTile(
    key: const ValueKey('saved-messages'),
    onTap: _savedMessages,
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    dense: true,
    leading: CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: const AppIcon(LucideIcons.bookmark),
    ),
    title: Text(
      tr(context, 'chat.savedTitle'),
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    subtitle: Text(
      _notes.isEmpty ? tr(context, 'chat.localNote') : _notes.first,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );

  Future<void> _openMessageActions(
    Json message,
    Widget preview,
    Offset position,
  ) async {
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    final action = await showMessageContextMenu(
      context,
      preview: preview,
      position: position,
      mine: message['senderId'] == api.user['id'],
      canCopy: message['text']?.toString().isNotEmpty ?? false,
      isPinned: _isMessagePinned(message),
      canInteract: !conversationBlocked,
      canSave:
          _notesReady &&
          message['deleted'] != true &&
          message['expiresAt'] == null &&
          (message['text']?.toString().trim().isNotEmpty ?? false),
      translationAction: !_canTranslateMessage(message)
          ? null
          : _showsTranslation(message)
          ? 'original'
          : _hasDistinctTranslation(message)
          ? 'translation'
          : 'translate',
      selectedReaction: _visibleReactions(
        message,
      ).where((row) => row['mine'] == true).firstOrNull?['emoji']?.toString(),
    );
    if (!mounted ||
        !identical(api, widget.api) ||
        api.generation != epoch ||
        active?['id'] != roomId ||
        selectedChannelId != channelId ||
        action == null) {
      return;
    }
    final latest = [
      ...messages,
      ...?serverSearchResults,
    ].where((row) => row['id'] == message['id']).firstOrNull;
    if (latest == null || latest['deleted'] == true) return;
    // Everything else is a reaction; the server rejects these when blocked.
    if (conversationBlocked &&
        !const {
          'copy',
          'save',
          'forward',
          'translate',
          'edit',
          'recall',
          'select',
        }.contains(action)) {
      return;
    }
    if (action == 'reply') {
      setState(() => replyingTo = latest);
      _saveDraftSoon();
    } else if (action == 'copy') {
      final copied = tr(context, 'chat.actions.copied');
      await Clipboard.setData(ClipboardData(text: latest['text'].toString()));
      if (mounted && identical(api, widget.api) && api.generation == epoch) {
        _show(copied);
      }
    } else if (action == 'save') {
      if (await _writeNotes([latest['text'].toString(), ..._notes]) &&
          mounted) {
        _show(tr(context, 'common.saved'));
      }
    } else if (action == 'select') {
      setState(() => _selectedMessageIds.add((latest['id'] as num).toInt()));
    } else if (action == 'forward') {
      await _forwardMessage(latest);
    } else if (action == 'pin') {
      await _toggleMessagePin(latest);
    } else if (action == 'translate') {
      _toggleMessageTranslation(latest);
    } else if (action == 'edit') {
      if (latest['senderId'] == api.user['id']) await _edit(latest);
    } else if (action == 'recall') {
      if (latest['senderId'] == api.user['id']) await _recall(latest);
    } else {
      unawaited(_react(latest, action));
    }
  }

  void _toggleMessageTranslation(Json message) {
    if (!_canTranslateMessage(message)) return;
    final id = (message['id'] as num).toInt();
    if (_showsTranslation(message)) {
      setState(() => _originalMessageIds.add(id));
    } else if (_hasDistinctTranslation(message)) {
      setState(() {
        _manualTranslationIds.add(id);
        _originalMessageIds.remove(id);
      });
    } else {
      unawaited(_translate(message));
    }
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

  void _syncMessageScroll() {
    if (!mounted || !scrollController.hasClients) return;
    final position = scrollController.position;
    if (!position.hasContentDimensions) return;
    final olderDistance = centeredTimeline
        ? position.extentBefore
        : position.extentAfter;
    if (olderDistance < 120 &&
        hasOlderMessages &&
        !olderLoading &&
        !loading &&
        !searchingMessages) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadOlderMessages());
      });
    }
    showLatest.value =
        (centeredTimeline ? position.extentAfter : position.extentBefore) >= 96;
  }

  Future<void> _scrollToBottom({bool animate = true}) async {
    if (!scrollController.hasClients) return;
    final generation = messageLoadGeneration;
    for (var pass = 0; pass < 3; pass++) {
      if (!mounted ||
          generation != messageLoadGeneration ||
          !scrollController.hasClients) {
        return;
      }
      final position = scrollController.position;
      final bottom = centeredTimeline
          ? position.maxScrollExtent
          : position.minScrollExtent;
      if ((position.pixels - bottom).abs() < 1) break;
      if (animate && pass == 0) {
        await scrollController.animateTo(
          bottom,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        scrollController.jumpTo(bottom);
      }
      await WidgetsBinding.instance.endOfFrame;
    }
    _syncMessageScroll();
  }

  Future<void> _loadOlderMessages() async {
    final room = active;
    if (room == null ||
        messages.isEmpty ||
        !hasOlderMessages ||
        olderLoading ||
        searchingMessages) {
      return;
    }
    final generation = messageLoadGeneration;
    final jumpRevision = _pinJumpRevision;
    final channel = selectedChannelId;
    final before = messages.first['id'];
    setState(() => olderLoading = true);
    try {
      final data = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel&limit=80&before=$before',
        ),
      );
      if (!mounted ||
          generation != messageLoadGeneration ||
          jumpRevision != _pinJumpRevision) {
        return;
      }
      final byId = {
        for (final item in [...data, ...messages]) item['id']: item,
      };
      setState(() {
        messages = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        hasOlderMessages =
            data.length == 80 &&
            data.any((item) => (item['id'] as num) < (before as num));
      });
    } catch (_) {
      if (mounted && generation == messageLoadGeneration) {
        _show('Không tải được tin nhắn cũ.');
      }
    } finally {
      if (mounted && generation == messageLoadGeneration) {
        setState(() => olderLoading = false);
      }
    }
  }

  Future<void> _loadMessageGap() async {
    final before = messageGapBefore;
    final room = active;
    if (before == null || room == null || gapLoading) return;
    final generation = messageLoadGeneration;
    final jumpRevision = _pinJumpRevision;
    final channel = selectedChannelId;
    setState(() => gapLoading = true);
    try {
      final data = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel&limit=80&before=$before',
        ),
      );
      if (!mounted ||
          generation != messageLoadGeneration ||
          jumpRevision != _pinJumpRevision) {
        return;
      }
      final lower = messages.where((m) => (m['id'] as num) < before).lastOrNull;
      final next = data.firstOrNull?['id'] as num?;
      final byId = {
        for (final m in [...data, ...messages]) m['id']: m,
      };
      setState(() {
        messages = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        messageGapBefore =
            data.length == 80 &&
                next != null &&
                lower != null &&
                next > (lower['id'] as num)
            ? next.toInt()
            : null;
      });
    } catch (_) {
      if (mounted && generation == messageLoadGeneration) {
        _show('Không tải được tin nhắn ở giữa');
      }
    } finally {
      if (mounted && generation == messageLoadGeneration) {
        setState(() => gapLoading = false);
      }
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  int? _railCategoryId;
  List<Json> _folderCategories = [];
  int _folderRevision = 0;
  int _folderPageRevision = 0;
  int _folderOffset = 0;
  bool _folderHasMore = false;
  bool _folderLoading = false;
  String _folderError = '';
  Set<dynamic>? _folderIds;

  int _inboxUnread = 0;

  Widget _inboxBadge(
    int unread,
    bool muted, {
    Key? key,
    bool compact = false,
    bool folderBadge = false,
    bool railBadge = false,
  }) => Container(
    key: key,
    constraints: BoxConstraints(
      minWidth: compact ? 18 : 20,
      minHeight: compact ? 18 : 20,
    ),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: folderBadge
          ? const Color(0xFF73A5D9)
          : muted
          ? (railBadge ? const Color(0xFFBFC3C6) : socoMuted)
          : socoBlue,
      border: railBadge
          ? Border.all(color: const Color(0xFFF6F6F6), width: 1.5)
          : null,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      unread == 0
          ? '•'
          : railBadge && unread > 99
          ? '99+'
          : compact && unread > 999
          ? '999+'
          : '$unread',
      maxLines: 1,
      style: TextStyle(
        color: !folderBadge && railBadge && muted ? socoNavy : Colors.white,
        fontSize: compact ? 11 : 13,
        fontWeight: FontWeight.w600,
        height: 1.15,
      ),
    ),
  );

  Future<void> _refreshFolders() async {
    final revision = ++_folderRevision;
    final api = widget.api;
    try {
      final data = objects(
        await api.request('GET', '/api/conversation-categories'),
      );
      if (!mounted ||
          !identical(api, widget.api) ||
          revision != _folderRevision) {
        return;
      }
      setState(() {
        _folderCategories = data;
        if ((_railCategoryId ?? 0) > 0 &&
            !data.any((c) => c['id'] == _railCategoryId)) {
          _railCategoryId = null;

          _folderIds = null;
          _folderPageRevision++;
          _folderLoading = false;
          _folderError = '';
        }
      });
    } catch (_) {
      /* Preserve last successful folders during a network outage. */
    }
  }

  Future<void> _loadFolderPage({bool more = false}) async {
    final category = _railCategoryId;
    if (category == null || (more && (_folderLoading || !_folderHasMore))) {
      return;
    }
    final revision = ++_folderPageRevision;
    final api = widget.api;
    final offset = more ? _folderOffset : 0;
    setState(() {
      _folderLoading = true;
      _folderError = '';
    });
    try {
      final page = objects(
        await api.request(
          'GET',
          '/api/conversations?limit=25&category=$category&offset=$offset',
        ),
      );
      if (!mounted ||
          !identical(api, widget.api) ||
          revision != _folderPageRevision ||
          category != _railCategoryId) {
        return;
      }
      setState(() {
        _folderOffset = offset + page.length;
        _folderHasMore = page.length == 25;
        _folderIds = {
          ...(more ? _folderIds ?? <dynamic>{} : <dynamic>{}),
          ...page.map((room) => room['id']),
        };
        final updated = {for (final room in page) room['id']: room};
        conversations = [
          for (final room in conversations) updated.remove(room['id']) ?? room,
          ...updated.values,
        ]..sort(compareConversationRows);
      });
    } catch (error) {
      if (mounted && revision == _folderPageRevision) {
        setState(() => _folderError = 'Không tải được thư mục: $error');
      }
    } finally {
      if (mounted && revision == _folderPageRevision) {
        setState(() => _folderLoading = false);
      }
    }
  }

  void _selectFolder(ChatListFilter filter, {int? category}) {
    if (roomFilter == filter && _railCategoryId == category) return;
    widget.onSearchScopeChanged?.call();
    setState(() {
      roomFilter = filter;
      _railCategoryId = category;

      _folderPageRevision++;
      _folderIds = null;
      _folderOffset = 0;
      _folderLoading = false;
      _folderHasMore = false;
      _folderError = '';
    });
    if (avatarScrollController.hasClients) avatarScrollController.jumpTo(0);
    if (category != null) unawaited(_loadFolderPage());
  }

  Future<void> _refreshFolderInbox() async {
    await _refresh();
    await _refreshFolders();
    if (mounted && _railCategoryId != null) await _loadFolderPage();
  }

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

  List<({ChatListFilter filter, int? category, String name})> get _folderTabs =>
      [
        (
          filter: ChatListFilter.all,
          category: null,
          name: tr(context, 'inbox.all'),
        ),
        (filter: ChatListFilter.unread, category: null, name: 'Chưa đọc'),
        (filter: ChatListFilter.groups, category: null, name: 'Nhóm'),
        for (final category in _folderCategories)
          (
            filter: ChatListFilter.all,
            category: (category['id'] as num).toInt(),
            name: category['name'].toString(),
          ),
      ];

  int _folderIndex(
    List<({ChatListFilter filter, int? category, String name})> tabs,
  ) => tabs.indexWhere(
    (tab) => tab.filter == roomFilter && tab.category == _railCategoryId,
  );

  void _swipeFolder(double velocity) {
    if (_showTopicPickerHeader) return;
    final tabs = _folderTabs;
    MobileSubtabBar.selectAdjacent(
      index: _folderIndex(tabs),
      count: tabs.length,
      velocity: velocity,
      onSelected: (index) =>
          _selectFolder(tabs[index].filter, category: tabs[index].category),
    );
  }

  Widget _mobileFolderTabs() {
    final tabs = _folderTabs;
    final badges = <int, Widget>{};
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      final count = tab.category == null && tab.filter == ChatListFilter.all
          ? _inboxUnread
          : filterConversations(conversations, filter: tab.filter)
                .where(
                  (room) =>
                      (tab.category == null ||
                          ((room['categoryId'] as num?)?.toInt() ?? 0) ==
                              tab.category) &&
                      (((room['unreadCount'] as num?)?.toInt() ?? 0) > 0 ||
                          room['manualUnread'] == true),
                )
                .length;
      if (count > 0) {
        badges[i] = _inboxBadge(count, false, compact: true, folderBadge: true);
      }
    }
    return MobileSubtabBar(
      labels: [for (final tab in tabs) tab.name],
      tabKeys: [
        for (final tab in tabs)
          ValueKey('chat-folder-${tab.category ?? tab.filter.name}'),
      ],
      selectedIndex: _folderIndex(tabs),
      onSelected: (index) =>
          _selectFolder(tabs[index].filter, category: tabs[index].category),
      badges: badges,
      longPressActions: {
        for (var i = 0; i < tabs.length; i++)
          if (tabs[i].category != null) i: _manageFolders,
      },
    );
  }

  Future<void> _reloadGroupChannels(int roomId) async {
    final epoch = widget.api.generation;
    final navigation = railNavigationGeneration;
    final data = await _requestChannels(roomId);
    if (!mounted ||
        (pickerGroup?['id'] != roomId && active?['id'] != roomId) ||
        epoch != widget.api.generation ||
        navigation != railNavigationGeneration) {
      return;
    }
    final topicRows = data
        .where((item) => (item['id'] as num?)?.toInt() != 0)
        .toList();
    final hasTopics = topicRows.isNotEmpty;
    final room = (active?['id'] == roomId ? active : pickerGroup)!;
    final topicNames = topicRows
        .map((item) => item['name'].toString())
        .toList();
    final updated = <String, dynamic>{
      ...room,
      'hasTopics': hasTopics,
      'topicNames': topicNames,
    };
    if (data.isNotEmpty && data.every((item) => item['unreadCount'] is num)) {
      updated['unreadCount'] = data.fold<int>(
        0,
        (sum, item) => sum + (item['unreadCount'] as num).toInt(),
      );
    }
    final selectedRemoved =
        active?['id'] == roomId &&
        selectedChannelId != 0 &&
        !topicRows.any((item) => item['id'] == selectedChannelId);
    final hadPicker = pickerGroup?['id'] == roomId;
    setState(() {
      generalChannel = hasTopics
          ? data.where((item) => (item['id'] as num?)?.toInt() == 0).firstOrNull
          : null;
      channels = topicRows;
      conversations = conversations
          .map(
            (item) => item['id'] == roomId
                ? {
                    ...item,
                    'hasTopics': hasTopics,
                    'topicNames': topicNames,
                    if (updated.containsKey('unreadCount'))
                      'unreadCount': updated['unreadCount'],
                  }
                : item,
          )
          .toList();
      pickerGroup = hasTopics ? updated : null;
      if (active?['id'] == roomId) active = updated;
    });
    if (!hasTopics || !hadPicker) {
      railExpandedTarget = !hasTopics;
      railSplitController.value = hasTopics ? 0 : 1;
    }
    if (selectedRemoved && mounted && active?['id'] == roomId) {
      await _loadMessages(updated, channelId: 0);
    }
  }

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

  Future<void> _toggleChannelNotifications(Json room, Json channel) async {
    final roomId = (room['id'] as num?)?.toInt();
    final channelId = (channel['id'] as num?)?.toInt();
    if (roomId == null || channelId == null) return;
    try {
      final current = object(
        await widget.api.request(
          'GET',
          '/api/conversations/$roomId/channels/$channelId/notifications',
        ),
      );
      if (current['muted'] is! bool) {
        throw const ApiError('Không đọc được trạng thái thông báo kênh.');
      }
      final muted = current['muted'] != true;
      await widget.api.request(
        'PUT',
        '/api/conversations/$roomId/channels/$channelId/notifications',
        {'muted': muted},
      );
      await _reloadGroupChannels(roomId);
      _show(muted ? 'Đã tắt thông báo kênh.' : 'Đã bật thông báo kênh.');
    } catch (error) {
      _show('Không cập nhật được thông báo kênh: $error');
    }
  }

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

  bool _isGroupSurface(int roomId) =>
      active?['id'] == roomId ||
      (active == null && pickerGroup?['id'] == roomId);

  Future<void> _loadTopicPermission(Json room) async {
    final id = (room['id'] as num?)?.toInt();
    final epoch = widget.api.generation;
    if (id == null ||
        (_topicPermissionRoom == id && _topicPermissionEpoch == epoch)) {
      return;
    }
    _topicPermissionRoom = id;
    _topicPermissionEpoch = epoch;
    _canCreateTopic = false;
    try {
      final members = objects(
        await widget.api.request('GET', '/api/conversations/$id/members'),
      );
      if (!mounted ||
          _topicPermissionRoom != id ||
          epoch != widget.api.generation) {
        return;
      }
      setState(() {
        _canCreateTopic = members.any(
          (member) =>
              member['id'] == widget.api.user['id'] &&
              member['role'] == 'owner',
        );
      });
    } catch (_) {
      // Do not expose creation controls when ownership cannot be confirmed.
    }
  }

  void _leaveTopicPicker() {
    _cancelGroupSwitch();
    railNavigationGeneration++;
    _topicSearchFocus.unfocus();
    setState(() {
      pickerGroup = null;
      channels = [];
      generalChannel = null;
      channelsLoading = false;
      _topicSearchOpen = false;
      channelSearchController.clear();
    });
    railExpandedTarget = true;
    railSplitController.value = 1;
  }

  Widget _topicGroupHeader(Json room) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final headerSurface = dark ? SocoDarkColors.surface : Colors.white;
    final borderColor = dark ? SocoDarkColors.line : const Color(0xFFE8E8E8);
    final titleColor = dark ? colors.onSurface : socoText;
    final subtitleColor = dark ? colors.onSurfaceVariant : socoMuted;
    final canCreate =
        _topicPermissionRoom == room['id'] &&
        _topicPermissionEpoch == widget.api.generation &&
        _canCreateTopic;
    return Material(
      color: headerSurface,
      child: Container(
        constraints: const BoxConstraints(minHeight: 55),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: borderColor)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('topic-group-back'),
              tooltip: tr(context, 'inbox.topicBack'),
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: titleColor,
                minimumSize: const Size.square(SocoTokens.touch),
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
              icon: const AppIcon(LucideIcons.arrowLeft, size: 22),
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
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      Text(
                        "${room['memberCount'] ?? 0} ${tr(context, 'inbox.topicMembers')}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: subtitleColor),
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
                  foregroundColor: titleColor,
                  minimumSize: const Size.square(SocoTokens.touch),
                ),
                onPressed: () {
                  _topicSearchFocus.unfocus();
                  setState(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                },
                icon: const AppIcon(LucideIcons.x, size: 22),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _createGroupChannel(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    var name = '';
    var topic = '';
    final details = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tạo kênh hội thoại'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('channel-create-name'),
              onChanged: (value) => name = value,
              autofocus: true,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Tên kênh'),
            ),
            TextField(
              key: const ValueKey('channel-create-topic'),
              onChanged: (value) => topic = value,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Chủ đề kênh'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (name.trim().isEmpty) return;
              Navigator.pop(dialogContext, {
                'name': name.trim(),
                'description': topic.trim(),
              });
            },
            child: const Text('Tạo kênh'),
          ),
        ],
      ),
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

  Future<void> _editChatNickname(Json room) async {
    final id = room['otherUserId'];
    if (id == null) return;
    try {
      final contacts = objects(
        await widget.api.request('GET', '/api/contacts'),
      );
      final matches = contacts.where((item) => item['id'] == id);
      if (!mounted) return;
      if (matches.isEmpty) {
        _show('Chỉ có thể đặt tên gợi nhớ cho bạn bè.');
        return;
      }
      final contact = matches.first;
      final result = await showContactMetadataEditor(
        context,
        field: 'nickname',
        initialValue: contact['nickname']?.toString() ?? '',
      );
      if (!mounted || result == null) return;
      await widget.api.request('PUT', '/api/contacts/$id', {
        'nickname': result,
        'note': contact['note'] ?? '',
        'favorite': contact['favorite'] == true,
      });
      if (!mounted) return;
      final displayName = result.isEmpty
          ? contact['displayName']?.toString() ?? room['otherUsername']
          : result;
      setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['name'] = displayName;
          }
        }
        if (active?['id'] == room['id']) {
          active!['name'] = displayName;
        }
      });
      _show('Đã cập nhật tên gợi nhớ.');
    } catch (error) {
      if (mounted) _show('Không lưu được tên gợi nhớ: $error');
    }
  }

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

  static const _defaultWallpaper = Color(0xFFF0F2F5);
  static const _wallpapers = <String, Color>{
    'default': _defaultWallpaper,
    'blue': Color(0xFFDCECFF),
    'green': Color(0xFFDCEEE2),
    'rose': Color(0xFFF9E3EB),
    'sand': Color(0xFFF7ECDA),
  };
  Future<void> _chooseChatWallpaper(Json room) async {
    final choice = await showChatWallpaperSheet(
      context,
      selected: room['wallpaper']?.toString() ?? 'default',
      onOpenPhotoWallpaper: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PersonalWallpaperScreen(
            api: widget.api,
            conversationId: (room['id'] as num?)?.toInt(),
          ),
        ),
      ),
      options: [
        for (final item in _wallpapers.entries)
          (
            value: item.key,
            label: tr(context, 'chat.wallpaper.${item.key}'),
            color: item.value,
          ),
      ],
    );
    if (!mounted || choice == null) return;
    try {
      await widget.api.request(
        'PUT',
        '/api/conversations/${room['id']}/wallpaper',
        {'wallpaper': choice},
      );
      if (!mounted) return;
      setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['wallpaper'] = choice;
          }
        }
        if (active?['id'] == room['id']) {
          active!['wallpaper'] = choice;
        }
      });
      _show(tr(context, 'chat.wallpaperChanged'));
    } catch (_) {
      if (mounted) _show(tr(context, 'chat.wallpaperChangeFailed'));
    }
  }

  Future<void> _editConversationPhoto(
    Json room,
    int channelId,
    Json? channel,
  ) async {
    final roomId = (room['id'] as num).toInt();
    final accountGeneration = widget.api.generation;
    final source = channelId == 0 ? room : channel;
    if (source == null) return;
    final updated = await showConversationPhotoEditor(
      context,
      api: widget.api,
      groupId: roomId,
      channelId: channelId,
      name: source['name']?.toString() ?? '',
      avatarUrl: source['avatarUrl']?.toString() ?? '',
    );
    if (!mounted ||
        updated == null ||
        accountGeneration != widget.api.generation) {
      return;
    }
    _invalidateChannelWarm();
    final avatar = updated['avatarUrl']?.toString() ?? '';
    setState(() {
      if (channelId == 0) {
        conversations = conversations
            .map(
              (item) =>
                  item['id'] == roomId ? {...item, 'avatarUrl': avatar} : item,
            )
            .toList();
        if (active?['id'] == roomId) active = {...active!, 'avatarUrl': avatar};
        if (pickerGroup?['id'] == roomId) {
          pickerGroup = {...pickerGroup!, 'avatarUrl': avatar};
        }
      } else if (pickerGroup?['id'] == roomId) {
        channels = channels
            .map(
              (item) => item['id'] == channelId
                  ? {...item, 'avatarUrl': avatar}
                  : item,
            )
            .toList();
      }
    });
    _show(channelId == 0 ? 'Đã cập nhật ảnh nhóm.' : 'Đã cập nhật ảnh kênh.');
  }

  Future<void> _showConversationInformation(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    final isGroup = room['type'] == 'group';
    final channelId = isGroup ? selectedChannelId : 0;
    final channel = channelId == 0
        ? generalChannel
        : channels
              .where((item) => (item['id'] as num?)?.toInt() == channelId)
              .firstOrNull;
    var canManageChannel = false;
    var canCreateChannel = false;
    var canEditPhoto = false;
    final accountGeneration = widget.api.generation;
    if (isGroup && roomId != null) {
      try {
        final members = objects(
          await widget.api.request('GET', '/api/conversations/$roomId/members'),
        );
        final own = members
            .where((member) => member['id'] == widget.api.user['id'])
            .firstOrNull;
        canManageChannel = own?['role'] == 'owner' || own?['role'] == 'admin';
        canCreateChannel = own?['role'] == 'owner';
      } catch (_) {
        // Non-mutating actions must remain usable offline or when
        // membership information is temporarily unavailable.
      }
    }
    if (isGroup && roomId != null && (channelId == 0 || channel != null)) {
      try {
        final permission = object(
          await widget.api.request(
            'GET',
            '/api/conversations/$roomId${channelId == 0 ? '' : '/channels/$channelId'}/avatar',
          ),
        );
        canEditPhoto = permission['canUpdateAvatar'] == true;
      } catch (_) {
        /* only offer editing when permitted by the backend */
      }
    }
    if (!mounted ||
        active?['id'] != room['id'] ||
        selectedChannelId != channelId ||
        accountGeneration != widget.api.generation) {
      return;
    }
    final action = await showChatInformationSheet(
      context,
      api: widget.api,
      conversation: room,
      channelId: channelId,
      selectedChannel: channel,
      isDemo: widget.api.isDemo,
      canManageChannel: canManageChannel,
      canEditPhoto: canEditPhoto,
      canCreateChannel: canCreateChannel,
    );
    if (!mounted ||
        active?['id'] != room['id'] ||
        selectedChannelId != channelId ||
        accountGeneration != widget.api.generation ||
        action == null) {
      return;
    }
    switch (action) {
      case ChatInfoAction.viewProfile:
        final username = room['otherUsername']?.toString() ?? '';
        if (username.isNotEmpty) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (routeContext) => FeedVisitorProfile(
                api: widget.api,
                username: username,
                onOpenConversation: (_) => Navigator.of(routeContext).pop(),
              ),
            ),
          );
        }
      case ChatInfoAction.search:
        _openConversationSearch();
      case ChatInfoAction.translation:
        await _showTranslationSettings();
      case ChatInfoAction.callHistory:
        final conversationId = (room['id'] as num?)?.toInt();
        if (conversationId != null) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (routeContext) {
                final theme = Theme.of(routeContext);
                final colors = theme.colorScheme;
                final dark = theme.brightness == Brightness.dark;
                final roomName = room['name']?.toString().trim() ?? '';
                return Scaffold(
                  backgroundColor: theme.scaffoldBackgroundColor,
                  body: SafeArea(
                    child: Column(
                      children: [
                        Container(
                          key: const ValueKey('call-history-sovo-header'),
                          constraints: const BoxConstraints(minHeight: 56),
                          padding: const EdgeInsets.symmetric(
                            horizontal: SocoTokens.space2,
                            vertical: SocoTokens.space1,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            border: Border(
                              bottom: BorderSide(color: colors.outlineVariant),
                            ),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: tr(routeContext, 'common.back'),
                                onPressed: () =>
                                    Navigator.of(routeContext).maybePop(),
                                style: IconButton.styleFrom(
                                  backgroundColor: dark
                                      ? colors.surfaceContainer
                                      : theme.scaffoldBackgroundColor,
                                  foregroundColor: colors.onSurface,
                                  minimumSize: const Size.square(
                                    SocoTokens.touch,
                                  ),
                                  shape: const CircleBorder(),
                                ),
                                icon: const AppIcon(
                                  LucideIcons.arrowLeft,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: SocoTokens.space2),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      tr(routeContext, 'chat.callHistory'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: SocoTokens.subtitle,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    if (roomName.isNotEmpty)
                                      Text(
                                        roomName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: SocoTokens.caption,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: CallHistoryScreen(
                            api: widget.api,
                            conversationId: conversationId,
                            onOpenConversation: (_) =>
                                Navigator.of(routeContext).pop(),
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
      case ChatInfoAction.editPhoto:
        if (canEditPhoto && roomId != null) {
          await _editConversationPhoto(room, channelId, channel);
        }
      case ChatInfoAction.shared:
        await showSharedContent(
          context,
          widget.api,
          room,
          channelId: channelId,
        );
      case ChatInfoAction.notifications:
        await _toggleConversationNotifications(room);
      case ChatInfoAction.wallpaper:
        await _chooseChatWallpaper(room);
      case ChatInfoAction.nickname:
        await _editChatNickname(room);
      case ChatInfoAction.commonGroups:
        await _showConversationExtras(room, board: false);
      case ChatInfoAction.groupBoard:
        await _showConversationExtras(room, board: true);
      case ChatInfoAction.manageGroup:
        await _openGroupSettings(room);
      case ChatInfoAction.createChannel:
        if (canCreateChannel) await _createGroupChannel(room);
      case ChatInfoAction.clearHistory:
        if (!isGroup) await _clearConversationHistory(room);
      case ChatInfoAction.renameChannel:
      case ChatInfoAction.editChannelTopic:
        if (channel != null && canManageChannel) {
          await _editChannelField(
            room,
            channel,
            action == ChatInfoAction.renameChannel ? 'name' : 'description',
          );
        }
      case ChatInfoAction.channelNotifications:
        if (channel != null) await _toggleChannelNotifications(room, channel);
      case ChatInfoAction.deleteChannel:
        if (channel != null && canManageChannel) {
          await _deleteChannel(room, channel);
        }
    }
  }

  Future<void> _openGroupSettings(Json room) async {
    final left = await showGroupSettings(context, widget.api, room);
    if (left) {
      _cancelGroupSwitch();
      _invalidateChannelWarm();
      railNavigationGeneration++;
      railExpandedTarget = true;
      railSplitController.value = 1;
      _closeConversation();
      setState(() {
        pickerGroup = null;
        channels = [];
      });
    }
    await _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    densityNotifier.removeListener(_onDensityChanged);
    _chatLockStore.state.removeListener(_onChatLockChanged);
    _chatLockStore.dispose();
    for (final entry in _typingSenders.values) {
      entry.timer.cancel();
    }
    _typingSenders.clear();
    unawaited(outboxChanges?.cancel());
    draftTimer?.cancel();
    retryTimer?.cancel();
    reconcileTimer?.cancel();
    _captureDraft();
    if (localReady && localChat.current) {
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
                    ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: InboxStoriesStrip(onOpen: widget.onOpenStories!),
                    ),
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
    final height = MediaQuery.sizeOf(context).height >= 680 ? 170.0 : 112.0;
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
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final secondaryLabel = theme.colorScheme.onSurfaceVariant;
    final titleColor = dark ? theme.colorScheme.onSurface : socoText;
    final mutedColor = dark ? secondaryLabel : socoMuted;
    final compactRail = pickerGroup != null && !railExpandedTarget;
    final folderFiltered = !compactRail && _railCategoryId != null;
    final visible =
        filterConversations(
          filtered,
          filter: compactRail ? ChatListFilter.all : roomFilter,
        ).where((room) {
          final id = (room['id'] as num?)?.toInt();
          if (id != null && _chatLockStore.state.value.isRoomHidden(id)) {
            return false;
          }
          return compactRail ||
              _railCategoryId == null ||
              (((room['categoryId'] as num?)?.toInt() ?? 0) ==
                      _railCategoryId &&
                  (_folderIds == null || _folderIds!.contains(room['id'])));
        }).toList();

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
          color: dark
              ? theme.scaffoldBackgroundColor
              : compactRail
              ? const Color(0xFFF6F6F6)
              : socoCanvas,
          child: Column(
            children: [
              AnimatedContainer(
                key: const ValueKey('mobile-filter-slot'),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 540),
                curve: Curves.easeInOutCubic,
                height: hiddenFilters ? 0 : MobileSubtabBar.height,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minHeight: MobileSubtabBar.height,
                    maxHeight: MobileSubtabBar.height,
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
                  !hiddenFilters &&
                  !folderFiltered &&
                  roomFilter == ChatListFilter.all &&
                  widget.query.trim().isEmpty &&
                  MediaQuery.sizeOf(context).height >= 680 &&
                  MediaQuery.viewInsetsOf(context).bottom == 0)
                _savedRow(),
              if (!compactRail &&
                  !hiddenFilters &&
                  !folderFiltered &&
                  roomFilter == ChatListFilter.all &&
                  widget.query.trim().isEmpty &&
                  _chatLockStore.state.value.lockedRoomIds.isNotEmpty)
                ListTile(
                  key: const ValueKey('locked-chats-entry'),
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const AppIcon(LucideIcons.lock, size: 20),
                  title: Text(
                    tr(context, 'chatLock.vaultTitle'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing: Text(
                    '${_chatLockStore.state.value.lockedRoomIds.length}',
                  ),
                  onTap: _openLockedChats,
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
                    ? const SocoInboxSkeletonList()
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
                              return InboxSwipeRow(
                                rowKey: ValueKey('rail-swipe-${room['id']}'),
                                rightLabel: tr(context, 'chat.swipePin'),
                                leftLabel: tr(context, 'chat.swipeMute'),
                                onSwipeRight: () =>
                                    unawaited(_toggleConversationPin(room)),
                                onSwipeLeft: () {
                                  if (room['muted'] == true) {
                                    unawaited(
                                      _toggleConversationNotifications(room),
                                    );
                                  } else {
                                    unawaited(_chooseMuteDuration(room));
                                  }
                                },
                                child: InkWell(
                                  key: ValueKey('rail-room-${room['id']}'),
                                  onTap: () => _openRoom(room),
                                  onLongPress: () => _roomActions(room),
                                  child: Container(
                                    constraints: BoxConstraints(
                                      minHeight: hasTopics
                                          ? densityNotifier.value.rowHeight + 5
                                          : densityNotifier.value.rowHeight - 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? (dark
                                                ? theme
                                                      .colorScheme
                                                      .surfaceContainer
                                                : socoSoftBlue)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical:
                                          densityNotifier.value.rowPadding,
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
                                          child: AnimatedOpacity(
                                            key: ValueKey(
                                              'rail-text-${room['id']}',
                                            ),
                                            duration:
                                                MediaQuery.disableAnimationsOf(
                                                  context,
                                                )
                                                ? Duration.zero
                                                : SocoTokens.motionFast,
                                            opacity: compactRail ? 0 : 1,
                                            child: ExcludeSemantics(
                                              excluding: compactRail,
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Row(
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
                                                                  color:
                                                                      titleColor,
                                                                ),
                                                              ),
                                                            ),
                                                            if (muted) ...[
                                                              const SizedBox(
                                                                width: 4,
                                                              ),
                                                              Icon(
                                                                Icons
                                                                    .notifications_off_outlined,
                                                                size: 14,
                                                                color:
                                                                    mutedColor,
                                                              ),
                                                            ],
                                                            if (pinned) ...[
                                                              const SizedBox(
                                                                width: 3,
                                                              ),
                                                              Icon(
                                                                Icons
                                                                    .push_pin_rounded,
                                                                size: 13,
                                                                color:
                                                                    mutedColor,
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Text(
                                                        conversationPreviewTime(
                                                          room['lastMessageAt'],
                                                          locale:
                                                              UiTranslations.localeOf(
                                                                context,
                                                              ),
                                                        ),
                                                        maxLines: 1,
                                                        style: TextStyle(
                                                          color: secondaryLabel,
                                                          fontSize: 12,
                                                          height: 1.2,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  if (hasTopics) ...[
                                                    Row(
                                                      children: [
                                                        Icon(
                                                          Icons.tag_rounded,
                                                          size: 15,
                                                          color: mutedColor,
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            topics,
                                                            key: ValueKey(
                                                              'rail-topic-${room['id']}',
                                                            ),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              height: 1.2,
                                                              color:
                                                                  secondaryLabel,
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
                                                              color:
                                                                  secondaryLabel,
                                                            ),
                                                            children: [
                                                              if (sender
                                                                      .isNotEmpty &&
                                                                  raw.isNotEmpty)
                                                                TextSpan(
                                                                  text:
                                                                      '$sender: ',
                                                                  style: TextStyle(
                                                                    color:
                                                                        titleColor,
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
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                ],
                                              ),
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
                minimumSize: const Size(44, 44),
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

  bool get _hasMessageSearchFilters =>
      messageSearchController.text.trim().isNotEmpty ||
      searchSenderId != null ||
      searchDates != null;

  String? _searchSenderUsername() {
    final senderId = searchSenderId;
    if (senderId == null) return null;
    if (widget.api.user['id']?.toString() == senderId) {
      return widget.api.user['username']?.toString();
    }
    for (final member in mentionMembers) {
      if (member.userId?.toString() == senderId) {
        return member.username;
      }
    }
    if (active?['otherUserId']?.toString() == senderId) {
      return active?['otherUsername']?.toString();
    }
    for (final message in messages) {
      if (message['senderId']?.toString() == senderId) {
        return message['sender']?.toString();
      }
    }
    return null;
  }

  String _messageSearchQuery({int? before}) {
    String day(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
    final params = <String, String>{
      'limit': '40',
      'channelId': '$selectedChannelId',
      'tzOffset': '${-DateTime.now().timeZoneOffset.inMinutes}',
      if (messageSearchController.text.trim().isNotEmpty)
        'search': messageSearchController.text.trim(),
      if (_searchSenderUsername() case final sender? when sender.isNotEmpty)
        'sender': sender.replaceFirst(RegExp(r'^@'), ''),
      if (searchDates != null) 'from': day(searchDates!.start),
      if (searchDates != null) 'to': day(searchDates!.end),
      if (before != null) 'before': '$before',
    };
    return Uri(queryParameters: params).query;
  }

  void _scheduleMessageSearch() {
    searchDebounce?.cancel();
    final generation = ++searchGeneration;
    if (!searchingMessages || !_hasMessageSearchFilters) {
      setState(() {
        searchLoading = false;
        serverSearchResults = null;
        searchHasMore = false;
        searchError = '';
      });
      return;
    }
    setState(() {
      searchLoading = true;
      searchError = '';
      serverSearchResults = null;
      searchHasMore = false;
    });
    searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      final conversationId = active?['id'];
      if (conversationId == null) return;
      try {
        final data = objects(
          await widget.api.request(
            'GET',
            '/api/conversations/$conversationId/messages?'
                '${_messageSearchQuery()}',
          ),
        );
        if (!mounted ||
            generation != searchGeneration ||
            active?['id'] != conversationId ||
            !searchingMessages) {
          return;
        }
        setState(() {
          serverSearchResults = data;
          searchHasMore = data.length >= 40;
          searchLoading = false;
        });
      } catch (error) {
        if (!mounted || generation != searchGeneration) return;
        setState(() {
          searchLoading = false;
          searchError = 'Không thể tìm tin nhắn: $error';
        });
      }
    });
  }

  Future<void> _loadMoreMessageSearch() async {
    final current = serverSearchResults;
    if (searchLoading ||
        !searchHasMore ||
        current == null ||
        current.isEmpty ||
        active == null) {
      return;
    }
    final before = (current.last['id'] as num?)?.toInt();
    if (before == null) return;
    final conversationId = active!['id'];
    final generation = searchGeneration;
    setState(() => searchLoading = true);
    try {
      final older = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/$conversationId/messages?'
              '${_messageSearchQuery(before: before)}',
        ),
      );
      if (!mounted ||
          generation != searchGeneration ||
          active?['id'] != conversationId) {
        return;
      }
      final ids = current.map((message) => message['id']).toSet();
      setState(() {
        serverSearchResults = [
          ...current,
          for (final message in older)
            if (!ids.contains(message['id'])) message,
        ];
        searchHasMore = older.length >= 40;
      });
    } catch (error) {
      if (mounted && generation == searchGeneration) {
        setState(() => searchError = 'Không tải được kết quả tiếp: $error');
      }
    } finally {
      if (mounted && generation == searchGeneration) {
        setState(() => searchLoading = false);
      }
    }
  }

  List<Json> _filteredMessages() {
    if (!searchingMessages) return messages;
    if (serverSearchResults != null && _hasMessageSearchFilters) {
      return serverSearchResults!;
    }
    final query = messageSearchController.text.trim().toLowerCase();
    return messages.where((message) {
      if (query.isNotEmpty &&
          !(message['text']?.toString() ?? '').toLowerCase().contains(query)) {
        return false;
      }
      if (searchSenderId != null &&
          message['senderId']?.toString() != searchSenderId) {
        return false;
      }
      final dates = searchDates;
      if (dates != null) {
        final created = DateTime.tryParse(
          message['createdAt']?.toString() ?? '',
        );
        if (created == null) return false;
        final date = DateTime(created.year, created.month, created.day);
        if (date.isBefore(dates.start) || date.isAfter(dates.end)) {
          return false;
        }
      }
      return true;
    }).toList();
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
        return ChatPhotoWallpaperBackground(
          api: widget.api,
          conversationId: (room['id'] as num?)?.toInt(),
          fallbackColor: _wallpaperColor(room['wallpaper']),
          child: Column(
            children: [
              Container(
                key: const ValueKey('conversation-header'),
                constraints: BoxConstraints(minHeight: compact ? 58 : 74),
                decoration: BoxDecoration(
                  color: dark ? SocoDarkColors.surface : null,
                  border: dark
                      ? const Border(
                          bottom: BorderSide(color: SocoDarkColors.line),
                        )
                      : null,
                ),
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
                                foregroundColor: _tone(
                                  socoBlue,
                                  (c) => c.accent,
                                ),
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
                                  decoration: BoxDecoration(
                                    color: _tone(
                                      socoSoftBlue,
                                      (c) => c.primarySoft,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Transform.translate(
                                      offset: const Offset(1, 0),
                                      child: AppIcon(
                                        LucideIcons.chevronLeft,
                                        size: 24,
                                        color: dark
                                            ? colors.onSurface
                                            : socoBlue,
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
                                              color: _tone(
                                                socoNavy,
                                                (c) => c.text,
                                              ),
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
              _pinnedPanel(),
              if (pinnedActivities.isNotEmpty)
                Material(
                  color: _tone(Colors.white, (c) => c.surface),
                  child: ListTile(
                    dense: true,
                    leading: AppIcon(
                      LucideIcons.pin,
                      color: _tone(socoBlue, (c) => c.accent),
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
              SocoTypingIndicator(names: _typingNames),
              if (_selectedMessageIds.isNotEmpty)
                MultiSelectActionBar(
                  count: _selectedMessageIds.length,
                  onCancel: () => setState(() => _selectedMessageIds.clear()),
                  onCopy: _copySelectedMessages,
                  onForward: () {
                    final first = messages.firstWhere(
                      (m) => _selectedMessageIds.contains(
                        (m['id'] as num?)?.toInt(),
                      ),
                      orElse: () => <String, dynamic>{},
                    );
                    setState(() => _selectedMessageIds.clear());
                    if (first.isNotEmpty) _forwardMessage(first);
                  },
                  onDelete: () => setState(() => _selectedMessageIds.clear()),
                )
              else
                _composer(availableHeight: constraints.maxHeight),
            ],
          ),
        );
      },
    );
  }

  Widget _olderControl() => hasOlderMessages && !searchingMessages
      ? TextButton(
          onPressed: olderLoading ? null : _loadOlderMessages,
          child: Text(olderLoading ? 'Đang tải…' : 'Tải thêm tin nhắn cũ'),
        )
      : const SizedBox.shrink();

  Widget _messageTimeline(
    List<Json> rows, {
    List<Json> activities = const [],
    List<Json> events = const [],
  }) {
    final byId = {for (final activity in activities) activity['id']: activity};
    final oldestLoaded = hasOlderMessages
        ? DateTime.tryParse(rows.firstOrNull?['createdAt']?.toString() ?? '')
        : null;
    bool inLoadedWindow(Object? value) {
      final stamp = DateTime.tryParse(value?.toString() ?? '');
      return stamp != null &&
          (oldestLoaded == null || !stamp.isBefore(oldestLoaded));
    }

    final ordered =
        [
          ...events.where((event) => byId.containsKey(event['activityId'])),
          if (!searchingMessages)
            for (final pin in _channelPins)
              if (inLoadedWindow(pin['pinnedAt']))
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
        final label = actor == null
            ? tr(context, 'chat.pins.event')
            : tr(context, 'chat.pins.eventBy').replaceFirst('{name}', actor);
        return Center(
          child: TextButton.icon(
            key: ValueKey('pin-event-${message['id']}'),
            onPressed: _pinJumpLoading ? null : () => _jumpToMessage(message),
            style: TextButton.styleFrom(
              foregroundColor: context.sovo.text2,
              textStyle: const TextStyle(fontSize: 12),
            ),
            icon: const AppIcon(LucideIcons.pin, size: 13),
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

    final lastRead = <Object, Object>{};
    for (final m in searchingMessages ? const <Json>[] : rows) {
      if (m['senderId'] != widget.api.user['id'] ||
          m['deleted'] == true ||
          m['_outboxRow'] != null) {
        continue;
      }
      for (final id in (m['readByUserIds'] as List?) ?? const []) {
        if (id != widget.api.user['id']) {
          lastRead[id as Object] = _timelineKey(m);
        }
      }
    }
    final seenBy = <Object, List<({String name, String? username})>>{};
    for (final entry in lastRead.entries) {
      final reader = _readerProfile(entry.key);
      if (reader != null) {
        (seenBy[entry.value] ??= []).add(reader);
      } else if (mentionMembers.isNotEmpty &&
          _reloadedReaders.add((active?['id'], entry.key))) {
        // A reader unknown to the loaded list may have joined since.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && active?['type'] == 'group') {
            unawaited(_loadMentionMembers(active!));
          }
        });
      }
    }
    Widget timeLabel(Key key, DateTime time) => Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: Text(
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: _mutedText),
        ),
      ),
    );

    Widget row(Json message, {bool marker = false}) {
      final index = indices[_timelineKey(message)]!;
      final previous = index > 0 ? rows[index - 1] : null;
      final next = index + 1 < rows.length ? rows[index + 1] : null;
      final day = dateLabel(message, previous);
      final key = _timelineKey(message);
      final time = DateTime.tryParse(
        message['createdAt']?.toString() ?? '',
      )?.toLocal();
      final before = DateTime.tryParse(
        previous?['createdAt']?.toString() ?? '',
      )?.toLocal();
      final longGap =
          day == null &&
          time != null &&
          before != null &&
          time.difference(before) > const Duration(minutes: 15);
      final readers = seenBy[key];
      return Column(
        key: ValueKey(key),
        children: [
          if (message['id'] == messageGapBefore && !searchingMessages)
            TextButton(
              onPressed: gapLoading ? null : _loadMessageGap,
              child: Text(gapLoading ? 'Đang tải…' : 'Tải tin nhắn ở giữa'),
            ),
          if (day != null) _dayDivider(day),
          if (longGap)
            timeLabel(ValueKey('chat-time-separator-${message['id']}'), time),
          for (final event in beforeEvents[message['id']] ?? <Json>[])
            activityMarker(event),
          if (marker)
            Padding(
              padding: EdgeInsets.only(bottom: 4),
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
                        color: _tone(const Color(0xFF64748B), (c) => c.text2),
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),
          if (_timeShownKey == key && time != null)
            timeLabel(ValueKey('chat-time-${message['id']}'), time),
          _messageBubble(
            message,
            joinsPrevious: joins(previous, message),
            joinsNext: joins(message, next),
          ),
          if (readers != null)
            SeenAvatars(
              key: ValueKey('chat-seen-${message['id']}'),
              readers: readers,
              label: _deliveryLabel('seen'),
              fetchImages: !widget.api.isDemo,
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
                            : row(
                                rows[anchor - 1 - i],
                                marker:
                                    rows[anchor - 1 - i]['id'] ==
                                    unreadMessageId,
                              ),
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
                      color: _tone(Colors.white, (c) => c.surface2),
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: 'Đến tin nhắn mới nhất',
                        color: _tone(socoBlue, (c) => c.accent),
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

  void _openConversationSearch() {
    setState(() => searchingMessages = true);
    _scheduleMessageSearch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && searchingMessages) _messageSearchFocus.requestFocus();
    });
  }

  Widget _chatAction({
    required String tooltip,
    required bool compact,
    required bool veryNarrow,
    required VoidCallback onPressed,
    required IconData icon,
    Key? key,
  }) {
    final size = Size.square(compact ? SocoTokens.touch : SocoTokens.controlMd);
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: _tone(const Color(0xFF3265D7), (c) => c.accent),
        backgroundColor: Colors.transparent,
        minimumSize: size,
        maximumSize: size,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ),
      icon: AppIcon(
        icon,
        size: compact ? SocoTokens.iconMd : SocoTokens.iconLg,
      ),
    );
  }

  Widget _dayDivider([String label = 'Cuộc trò chuyện']) {
    return Center(
      child: Container(
        key: ValueKey('conversation-day-divider-$label'),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: _tone(const Color(0xE6FFFFFF), (c) => c.surface2),
          border: Border.all(
            color: _tone(const Color(0xFFE5EAF2), (c) => c.line),
          ),
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A3C5064),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          label,
          style: TextStyle(
            color: _tone(const Color(0xFF7D8998), (c) => c.text2),
            fontSize: 11,
          ),
        ),
      ),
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
      decoration: BoxDecoration(
        color: _tone(Colors.white, (c) => c.surface),
        border: Border(
          bottom: BorderSide(color: _tone(socoLine, (c) => c.line)),
        ),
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
            color: _tone(socoBlue, (c) => c.accent),
          ),
          Text(
            status,
            style: TextStyle(
              color: _tone(const Color(0xFF536483), (c) => c.text2),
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

  Future<void> _openStoryReference(Json story, Object? roomId) async {
    if (!mounted ||
        !chatVisible ||
        active?['id'] != roomId ||
        conversationBlocked) {
      return;
    }
    final storyId = story['id'] as int;
    final generation = widget.api.generation;
    final author = story['author'] as String;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: [story],
        initialIndex: 0,
        referenceMode: true,
        onSeen: (_) {},
        onDelete: (_) {},
        onProfile: (_) {},
        validateReference: () async {
          if (!mounted ||
              widget.api.generation != generation ||
              active?['id'] != roomId ||
              conversationBlocked) {
            return false;
          }
          final fresh = await readStoryReplyReferences(widget.api, [storyId]);
          return mounted &&
              widget.api.generation == generation &&
              active?['id'] == roomId &&
              !conversationBlocked &&
              findStoryReplyReference(fresh, storyId, author) != null;
        },
      ),
    );
  }

  ({String name, String? username})? _readerProfile(Object id) {
    if (active?['type'] == 'direct') {
      return (
        name: active?['name']?.toString() ?? '',
        username: active?['otherUsername']?.toString(),
      );
    }
    final member = mentionMembers.where((c) => c.userId == id).firstOrNull;
    return member == null
        ? null
        : (name: member.displayName, username: member.username);
  }

  /// Messages made of emoji alone are shown large, without a bubble.
  static final _emojiOnlyText = RegExp(
    r'^(?!.*[©®™](?!\uFE0F))(?=.*[\p{Extended_Pictographic}\u{1F1E6}-\u{1F1FF}])[\p{Extended_Pictographic}\p{Emoji_Modifier}\u{1F1E6}-\u{1F1FF}\u{E0020}-\u{E007F}\u{200D}\u{FE0F}\s]+$',
    unicode: true,
  );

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
    final readerIds = ((message['readByUserIds'] as List?) ?? const []).where(
      (id) => id != widget.api.user['id'],
    );
    final seen = readerIds.isNotEmpty;
    final shownAsAvatars =
        !searchingMessages &&
        pending == null &&
        seen &&
        readerIds.every((id) => _readerProfile(id as Object) != null);
    final delivery = _deliveryLabel(
      pending != null
          ? (failed ? 'failed' : 'sending')
          : (seen ? 'seen' : 'sent'),
    );
    final reactions = _visibleReactions(message);
    final canInteract = !deleted && pending == null && !conversationBlocked;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * .48;
    final isPinned = _isMessagePinned(message);
    final rawText = message['text']?.toString().trim() ?? '';
    final gif = !deleted && isGiphyMedia(rawText);
    final emojiOnly = !deleted && _emojiOnlyText.hasMatch(rawText);
    final contactUser = deleted ? null : contactCardUsername(rawText);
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
      if (mine &&
          !deleted &&
          !shownAsAvatars &&
          (pending != null || !joinsNext))
        delivery,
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
          Padding(
            padding: EdgeInsets.only(bottom: 5, left: 5),
            child: Text(
              'Đã chuyển tiếp 1 tin nhắn',
              style: TextStyle(color: _mutedText, fontSize: 11),
            ),
          ),
        if (!mine && active?['type'] == 'group' && !joinsPrevious)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 5),
            child: Text(
              senderName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: _mutedText),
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
        if (message['replyToMessageId'] != null)
          Semantics(
            button: true,
            child: GestureDetector(
              key: ValueKey('chat-reply-quote-${message['id']}'),
              onTap: _pinJumpLoading
                  ? null
                  : () => _jumpToMessage({'id': message['replyToMessageId']}),
              child: ConstrainedBox(
                key: ValueKey('chat-bubble-width-${message['id']}'),
                constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: mine
                        ? _tone(const Color(0xFFE7EEFF), (c) => c.primarySoft)
                        : _tone(const Color(0xFFF0F2F8), (c) => c.surface2),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                  ),
                  child: Text(
                    switch (message['replyToText']?.toString()) {
                      null => 'Tin nhắn đã thu hồi',
                      '' => tr(context, 'chat.pins.attachment'),
                      final text => text,
                    },
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textWidthBasis: TextWidthBasis.longestLine,
                    style: TextStyle(fontSize: 12, color: _mutedText),
                  ),
                ),
              ),
            ),
          ),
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
                    else if (!deleted && contactUser != null)
                      ContactCard(
                        api: widget.api,
                        username: contactUser,
                        friend: _contactFriends.contains(contactUser),
                        onOpen: (name) => _showMentionProfile(
                          MentionCandidate(
                            username: contactUser,
                            displayName: name,
                          ),
                        ),
                      )
                    else if (deleted || rawText.isNotEmpty)
                      GestureDetector(
                        onTap: _selectedMessageIds.isNotEmpty
                            ? null
                            : () => setState(() {
                                final key = _timelineKey(message);
                                _timeShownKey = _timeShownKey == key
                                    ? null
                                    : key;
                              }),
                        child: ConstrainedBox(
                          key: ValueKey('chat-bubble-width-${message['id']}'),
                          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                          child: Container(
                            padding: emojiOnly
                                ? const EdgeInsets.symmetric(vertical: 2)
                                : const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 10,
                                  ),
                            decoration: emojiOnly
                                ? null
                                : BoxDecoration(
                                    color: mine && !deleted
                                        ? Theme.of(context).colorScheme.primary
                                        : _tone(
                                            Colors.white,
                                            (c) => c.bubbleIn,
                                          ),
                                    border: mine
                                        ? null
                                        : Border.all(
                                            color: _tone(
                                              const Color(0xFFE3E9F5),
                                              (c) => c.line,
                                            ),
                                          ),
                                    borderRadius: clusterBubbleRadius(
                                      mine: mine,
                                      joinsPrevious: joinsPrevious,
                                      joinsNext: joinsNext,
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
                                color: mine && !deleted
                                    ? Colors.white
                                    : _tone(socoText, (c) => c.text),
                                fontStyle: deleted
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                fontSize: emojiOnly ? 34 : 14,
                                height: emojiOnly ? 1.2 : 1.46,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (objects(message['attachments']).isNotEmpty)
                      _attachments(objects(message['attachments'])),
                  ],
                ),
                if (reactions.isNotEmpty)
                  Transform.translate(
                    offset: const Offset(0, -12),
                    child: Material(
                      key: ValueKey('chat-reaction-badge-${message['id']}'),
                      type: MaterialType.transparency,
                      child: Wrap(
                        children: [
                          for (final reaction in reactions)
                            MergeSemantics(
                              child: Semantics(
                                button: !conversationBlocked,
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  onTap: conversationBlocked
                                      ? null
                                      : () => showReactionParticipants(
                                          context,
                                          api: widget.api,
                                          id: (message['id'] as num).toInt(),
                                          isPost: false,
                                          initialEmoji: reaction['emoji']
                                              .toString(),
                                          reactions: reactions,
                                        ),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    child: Center(
                                      widthFactor: 1,
                                      heightFactor: 1,
                                      child: Text(
                                        '${reaction['emoji']}${(reaction['count'] as num? ?? 0) > 1 ? " ${reaction['count']}" : ""}',
                                        semanticsLabel:
                                            '${reaction['emoji']} ${reaction['count'] ?? 1}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontSize: 13),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (isPinned)
              Positioned(
                top: -13,
                left: -8,
                child: Semantics(
                  container: true,
                  label: tr(context, 'chat.pins.pinnedLabel'),
                  child: MessagePinBadge(
                    key: ValueKey('chat-pin-icon-${message['id']}'),
                    animationStartedAt: _pinAnimationStarts[message['id']],
                  ),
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
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: _mutedText),
                  ),
          ),
        // MSG-005: switch between the translation and the original in place.
        if (pending == null &&
            !deleted &&
            _hasDistinctTranslation(message) &&
            (showsTranslation ||
                _originalMessageIds.contains((message['id'] as num).toInt())))
          TextButton(
            key: ValueKey('chat-translation-toggle-${message['id']}'),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              visualDensity: VisualDensity.standard,
              textStyle: Theme.of(context).textTheme.bodySmall,
            ),
            onPressed: () {
              final id = (message['id'] as num).toInt();
              setState(() {
                if (showsTranslation) {
                  _originalMessageIds.add(id);
                } else {
                  _manualTranslationIds.add(id);
                  _originalMessageIds.remove(id);
                }
              });
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 28),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  tr(
                    context,
                    showsTranslation
                        ? 'chat.actions.original'
                        : 'chat.actions.translation',
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final rawMessageId = message['id'];
    final messageId = rawMessageId is num
        ? rawMessageId.toInt()
        : int.tryParse(rawMessageId?.toString() ?? '');
    final isSelected =
        messageId != null && _selectedMessageIds.contains(messageId);
    final bubbleNode = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        key: ValueKey('chat-message-${message['id']}'),
        onTap: _selectedMessageIds.isNotEmpty && messageId != null
            ? () => setState(() {
                if (isSelected) {
                  _selectedMessageIds.remove(messageId);
                } else {
                  _selectedMessageIds.add(messageId);
                }
              })
            : null,
        onLongPressStart: deleted || pending != null
            ? null
            : (details) {
                unawaited(
                  _openMessageActions(message, content, details.globalPosition),
                );
              },
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: EdgeInsets.only(
            bottom: joinsNext ? 3 : 12,
            left: mine ? 48 : 0,
            right: mine ? 0 : 48,
          ),
          decoration: isSelected
              ? BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                )
              : null,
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
    final canReact = canInteract && _selectedMessageIds.isEmpty;
    return SwipeToReply(
      label: tr(context, 'chat.actions.reply'),
      onReply: !canReact
          ? null
          : () {
              setState(() => replyingTo = message);
              _saveDraftSoon();
              messageFocus.requestFocus();
            },
      child: DoubleTapHeartBurst(
        enabled: canReact,
        onDoubleTap: () {
          if (!reactions.any((r) => r['mine'] == true && r['emoji'] == '❤️')) {
            unawaited(_react(message, '❤️'));
          }
        },
        child: bubbleNode,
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

  void _insertEmoji(String emoji) {
    final selection = messageController.selection;
    final text = messageController.text;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : start;
    final updated = text.replaceRange(start, end, emoji);
    if (updated.length > 4000) return;
    messageController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    setState(() {});
    _saveDraftSoon();
  }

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
                                                icon: const AppIcon(
                                                  LucideIcons.pencil,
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

  Future<void> _addGeneratedMedia(
    String name,
    String mime,
    Future<Uint8List?> Function() choose,
  ) async {
    final roomId = active?['id'];
    final channel = selectedChannelId;
    final epoch = widget.api.generation;
    if (roomId == null ||
        uploading ||
        conversationBlocked ||
        pendingAttachments.length >= 10) {
      return;
    }
    bool current() =>
        mounted &&
        active?['id'] == roomId &&
        selectedChannelId == channel &&
        widget.api.generation == epoch;
    var ownUpload = false;
    try {
      final data = await choose();
      if (data == null || !current()) return;
      ownUpload = true;
      setState(() => uploading = true);
      final attachment = await widget.api.upload('chat', name, mime, data);
      if (current()) {
        setState(() => pendingAttachments.add(attachment));
        _saveDraftSoon();
      }
    } catch (e) {
      if (current()) _show(e.toString());
    } finally {
      if (ownUpload && mounted && widget.api.generation == epoch && uploading) {
        setState(() => uploading = false);
      }
    }
  }

  Future<void> _openComposerPanel(String tab, bool Function() current) async {
    if (tab == 'emoji') return _showComposerMenu(emojiOnly: true);
    final choice = tab == 'sticker'
        ? await showStickerPicker(context)
        : await showGiphyPicker(context);
    if (!mounted || choice == null || !current()) return;
    if (choice.startsWith('@tab:')) {
      return _openComposerPanel(choice.substring(5), current);
    }
    if (tab == 'sticker') {
      await _addGeneratedMedia(
        'sticker.png',
        'image/png',
        () => createStickerPng(choice),
      );
    } else if (isGiphyMedia(choice)) {
      final old = messageController.text;
      messageController.text = old.isEmpty ? choice : '$old\n$choice';
      messageController.selection = TextSelection.collapsed(
        offset: messageController.text.length,
      );
      setState(() {});
      _saveDraftSoon();
    }
  }

  Widget _composerMenuPanel(Json room) {
    void onPick(String action) {
      setState(() => _composerMenuOpen = false);
      unawaited(_runComposerAction(action));
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('composer-menu-panel'),
      color: _tone(Colors.white, (c) => c.surface),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Tiles keep their usual shape, but grow with larger text so the
          // two-line labels never clip (Emoji, voice etc. live only here).
          final cellWidth = (constraints.maxWidth - SocoTokens.space2 * 2) / 3;
          final labelHeight =
              MediaQuery.textScalerOf(context).scale(SocoTokens.caption) *
              1.35 *
              2;
          final needed =
              SocoTokens.iconLg + SocoTokens.space1 + labelHeight + 12;
          final extent = needed > cellWidth / 1.35 ? needed : cellWidth / 1.35;
          return GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisExtent: extent,
              mainAxisSpacing: SocoTokens.space2,
              crossAxisSpacing: SocoTokens.space2,
            ),
            children: [
              for (final item in <(String, String, IconData)>[
                ('media', 'Ảnh / video', LucideIcons.images),
                ('file', 'Tệp', LucideIcons.paperclip),
                ('voice', 'Ghi âm', LucideIcons.mic),
                ('@tab:emoji', 'Emoji', LucideIcons.smile),
                ('sticker', 'Sticker', LucideIcons.sticker),
                ('gif', 'GIF', LucideIcons.imagePlay),
                ('quick', 'Tin nhắn nhanh', LucideIcons.zap),
                (
                  'contact',
                  tr(context, 'chat.contactCard'),
                  LucideIcons.userRound,
                ),
                ('schedule', 'Hẹn giờ gửi', LucideIcons.clock),
                if (room['type'] == 'group') ...[
                  ('poll', 'Bình chọn', LucideIcons.chartNoAxesColumn),
                  ('note', 'Ghi chú nhóm', LucideIcons.fileText),
                  ('reminder', 'Nhắc hẹn nhóm', LucideIcons.calendar),
                ],
              ])
                Material(
                  color: _tone(socoCanvas, (c) => c.surface2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    side: context.sovo.isDark
                        ? BorderSide(color: context.sovo.line)
                        : BorderSide.none,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    onTap: () => onPick(item.$1),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(
                          item.$3,
                          color: _tone(socoBlue, (c) => c.accent),
                          size: SocoTokens.iconLg,
                        ),
                        const SizedBox(height: SocoTokens.space1),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            item.$2,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: SocoTokens.caption,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  bool _composerMenuOpen = false;

  /// The full menu sits under the composer so the input stays visible;
  /// only the emoji list still opens as a sheet.
  Future<void> _showComposerMenu({bool emojiOnly = false}) async {
    if (!emojiOnly) {
      if (active == null || conversationBlocked) return;
      setState(() => _composerMenuOpen = !_composerMenuOpen);
      return;
    }
    final room = active;
    if (room == null || conversationBlocked) return;
    final roomId = (room['id'] as num).toInt();
    final channel = selectedChannelId;
    final epoch = widget.api.generation;
    bool current() =>
        mounted &&
        active?['id'] == roomId &&
        selectedChannelId == channel &&
        epoch == widget.api.generation;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: emojiOnly ? .46 : .72,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            children: [
              if (emojiOnly) const ComposerPanelTabs(current: 'emoji'),
              if (emojiOnly)
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 8,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  children: [
                    for (final emoji in chatStickers)
                      InkWell(
                        onTap: () => Navigator.pop(ctx, 'emoji:$emoji'),
                        child: Center(
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null || !current()) return;
    await _runComposerAction(action);
  }

  Future<void> _runComposerAction(String action) async {
    final room = active;
    if (room == null || conversationBlocked) return;
    final roomId = (room['id'] as num).toInt();
    final channel = selectedChannelId;
    final epoch = widget.api.generation;
    bool current() =>
        mounted &&
        active?['id'] == roomId &&
        selectedChannelId == channel &&
        epoch == widget.api.generation;
    if (!mounted || !current()) return;
    if (action.startsWith('@tab:')) {
      await _openComposerPanel(action.substring(5), current);
      return;
    }
    if (action.startsWith('emoji:')) {
      _insertEmoji(action.substring(6));
      return;
    }
    switch (action) {
      case 'like':
        await _send(quickLike: true);
      case 'file':
        await _pickAttachment();
      case 'media':
        await _pickAttachment(mediaOnly: true);
      case 'quick':
        await _showQuickReplies();
      case 'contact':
        if (!mounted) return;
        final username = await pickContactCardUsername(context, widget.api);
        if (username == null || !mounted || !current()) return;
        await _send(sharedText: contactCardUrl(username));
      case 'voice':
        if (!mounted) return;
        await _recordVoice();
      case 'sticker':
      case 'gif':
        if (!mounted) return;
        await _openComposerPanel(action, current);
      case 'schedule':
        if (!mounted) return;
        await showScheduledChat(
          context,
          api: widget.api,
          roomId: roomId,
          channelId: channel,
          draft: messageController.text,
        );
      case 'poll':
      case 'note':
      case 'reminder':
        if (!mounted) return;
        await showGroupActivities(
          context,
          api: widget.api,
          roomId: roomId,
          createKind: action,
        );
    }
  }

  String _composerLocale() => appLocale == 'auto'
      ? WidgetsBinding.instance.platformDispatcher.locale.languageCode
      : appLocale.split(RegExp('[-_]')).first;

  String _composerHint(BuildContext context) {
    const key = 'common.ui.messageEllipsis';
    final translated = tr(context, key);
    if (translated != key) return translated;
    return switch (_composerLocale()) {
      'en' => 'Enter a message…',
      'zh' => '输入消息…',
      'ja' => 'メッセージを入力…',
      'ko' => '메시지 입력…',
      _ => 'Nhập tin nhắn…',
    };
  }

  String _compactComposerHint() => switch (_composerLocale()) {
    'en' => 'Message',
    'zh' => '消息',
    'ja' => 'メッセージ',
    'ko' => '메시지',
    _ => 'Nhắn tin',
  };

  String _emojiTooltip() => switch (_composerLocale()) {
    'zh' => '表情符号',
    'ja' => '絵文字',
    'ko' => '이모지',
    _ => 'Emoji',
  };

  String _voiceTooltip() => switch (_composerLocale()) {
    'en' => 'Voice message',
    'zh' => '语音消息',
    'ja' => '音声メッセージ',
    'ko' => '음성 메시지',
    _ => 'Tin nhắn thoại',
  };

  Future<void> _recordVoice() => _addGeneratedMedia(
    'voice.wav',
    'audio/wav',
    () => showVoiceRecorder(context),
  );

  /// Light keeps its original colour; dark takes the matching Sovo role.
  Color _tone(Color light, Color Function(SovoColors colors) dark) =>
      context.sovo.isDark ? dark(context.sovo) : light;

  Color get _mutedText => _tone(socoMuted, (c) => c.text2);

  static const _darkWallpapers = <String, Color>{
    'blue': Color(0xFF0E1C33),
    'green': Color(0xFF0F2219),
    'rose': Color(0xFF24141C),
    'sand': Color(0xFF231C12),
  };
  Color _wallpaperColor(Object? name) => _tone(
    _wallpapers[name] ?? _defaultWallpaper,
    (c) => _darkWallpapers[name] ?? c.bg,
  );

  bool _composerActionsExpanded = false;
  String _composerText = '';

  void _foldComposerActions() {
    if (messageController.text == _composerText) return;
    _composerText = messageController.text;
    _composerActionsExpanded = false;
  }

  Widget _composer({required double availableHeight}) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    // Below this, the mic squeezes the input; the + menu keeps every action.
    final narrow = MediaQuery.sizeOf(context).width < 340;
    final scheme = Theme.of(context).colorScheme;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
      borderSide: BorderSide.none,
    );
    final hasMessageContent =
        messageController.text.trim().isNotEmpty ||
        pendingAttachments.isNotEmpty;
    return Container(
      key: const ValueKey('conversation-composer'),
      decoration: compact
          ? BoxDecoration(color: _wallpaperColor(active?['wallpaper']))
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
              final actionsShown = !typing || _composerActionsExpanded;
              final disabled = uploading || conversationBlocked || !localReady;
              final duration = MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : SocoTokens.motionNormal;
              final actionStyle = IconButton.styleFrom(
                foregroundColor: _tone(socoBlue, (c) => c.accent),
                backgroundColor: Colors.transparent,
                fixedSize: const Size.square(SocoTokens.touch),
                minimumSize: const Size.square(SocoTokens.touch),
                maximumSize: const Size.square(SocoTokens.touch),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                shape: const CircleBorder(),
              );
              final quickActions = !actionsShown
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const ValueKey('composer-quick-media'),
                          tooltip: tr(context, 'ui.attachMedia'),
                          style: actionStyle,
                          onPressed: disabled
                              ? null
                              : () => _pickAttachment(mediaOnly: true),
                          icon: const AppIcon(LucideIcons.images, size: 21),
                        ),
                        if (!compact)
                          IconButton(
                            key: ValueKey('composer-file-action'),
                            tooltip: tr(context, 'ui.attachFile'),
                            style: actionStyle,
                            onPressed: disabled ? null : _pickAttachment,
                            icon: const AppIcon(
                              LucideIcons.paperclip,
                              size: 21,
                            ),
                          ),
                        if (!narrow)
                          IconButton(
                            key: const ValueKey('composer-voice-action'),
                            tooltip: _voiceTooltip(),
                            style: actionStyle,
                            onPressed: disabled ? null : _recordVoice,
                            icon: const AppIcon(LucideIcons.mic, size: 21),
                          ),
                      ],
                    );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!actionsShown)
                    IconButton(
                      key: const ValueKey('composer-expand-actions'),
                      tooltip: tr(context, 'ui.moreOptions'),
                      style: actionStyle,
                      onPressed: disabled
                          ? null
                          : () =>
                                setState(() => _composerActionsExpanded = true),
                      icon: const AppIcon(LucideIcons.chevronRight, size: 24),
                    )
                  else
                    IconButton(
                      key: const ValueKey('composer-plus-action'),
                      tooltip: tr(
                        context,
                        _composerMenuOpen ? 'common.close' : 'ui.moreOptions',
                      ),
                      style: actionStyle.copyWith(
                        backgroundColor: compact
                            ? WidgetStatePropertyAll(
                                Theme.of(context).brightness == Brightness.dark
                                    ? SocoDarkColors.surfaceSoft
                                    : socoSoftBlue,
                              )
                            : null,
                        foregroundColor: compact
                            ? WidgetStatePropertyAll(
                                Theme.of(context).brightness == Brightness.dark
                                    ? SocoDarkColors.accentText
                                    : socoBlue,
                              )
                            : null,
                      ),
                      onPressed: disabled ? null : () => _showComposerMenu(),
                      icon: uploading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : AnimatedRotation(
                              turns: _composerMenuOpen ? 0.125 : 0,
                              duration: duration == Duration.zero
                                  ? Duration.zero
                                  : SocoTokens.motionNormal,
                              curve: Curves.easeOutCubic,
                              child: const AppIcon(LucideIcons.plus, size: 24),
                            ),
                    ),
                  if (duration == Duration.zero)
                    quickActions
                  else
                    AnimatedSize(
                      duration: duration,
                      curve: Curves.easeInOutCubic,
                      alignment: Alignment.centerLeft,
                      child: quickActions,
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
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: compact
                            ? _compactComposerHint()
                            : _composerHint(context),
                        hintMaxLines: 1,
                        hintStyle: compact
                            ? TextStyle(color: scheme.onSurfaceVariant)
                            : null,
                        counterText: '',
                        filled: true,
                        fillColor: _tone(
                          compact ? Colors.white : SocoTokens.surfaceInput,
                          (c) => c.surface2,
                        ),
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: SocoTokens.space3,
                          vertical: 11,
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
                        border: inputBorder,
                        enabledBorder: inputBorder,
                        focusedBorder: inputBorder,
                      ),
                    ),
                  ),
                  const SizedBox(width: SocoTokens.space1),
                  IconButton(
                    key: const ValueKey('composer-primary-action'),
                    tooltip: hasMessageContent ? 'Gửi tin nhắn' : 'Gửi Like',
                    style: actionStyle,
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
              );
            },
          ),
        ],
      ),
    );
  }
}
