import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import 'core/widgets/mobile_subtab_bar.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/widgets/sovo_card.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/soco_skeleton.dart';
import 'core/theme/soco_density.dart';
import 'core/theme/soco_tokens.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'data/chat_local_state.dart';
import 'features/chat/data/sovi_stickers.dart';
import 'features/chat/presentation/widgets/sticker_suggestion_bar.dart';
import 'features/chat/data/story_reply_reference_repository.dart';
import 'features/chat/models/story_reply_reference.dart';
import 'features/chat/models/contact_card_link.dart';
import 'features/chat/presentation/widgets/contact_card.dart';
import 'features/chat/presentation/widgets/composer_translate_sheet.dart';
import 'features/chat/presentation/widgets/contact_card_picker.dart';
import 'features/chat/presentation/widgets/message_context_menu.dart';
import 'features/chat/presentation/widgets/pinned_messages_sheet.dart';
import 'features/chat/presentation/widgets/message_pin_badge.dart';
import 'features/chat/models/message_reaction.dart';
import 'features/chat/presentation/widgets/message_reply_preview.dart';
import 'features/chat/presentation/widgets/pending_message_delivery.dart';
import 'features/chat/presentation/widgets/reaction_burst.dart';
import 'features/chat/presentation/widgets/seen_avatars.dart';
import 'features/chat/presentation/widgets/swipe_to_reply.dart';
import 'features/chat/presentation/widgets/translate_reveal.dart';
import 'core/widgets/sovo_refresh.dart';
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
import 'features/chat/data/chat_records.dart';
import 'features/chat/data/live_location_sender.dart';
import 'features/chat/presentation/archived_chats_screen.dart';
import 'features/chat/presentation/saved_messages_screen.dart';
import 'features/chat/presentation/widgets/card_pickers.dart';
import 'features/chat/presentation/widgets/conversation_translation_section.dart';
import 'features/chat/presentation/widgets/report_sheet.dart';
import 'features/chat/presentation/widgets/structured_message_card.dart';
import 'features/travel/travel.dart';
import 'features/chat/presentation/chat_lock_screens.dart';
import 'features/chat/presentation/group_members_screen.dart';
import 'features/chat/presentation/new_chat_screen.dart';
import 'features/chat/presentation/personal_wallpaper_screen.dart';
import 'features/chat/presentation/widgets/chat_message_interactions.dart';
import 'features/chat/presentation/widgets/chat_peek_dialog.dart';
import 'features/chat/presentation/widgets/chat_wallpaper_sheet.dart';
import 'features/chat/presentation/widgets/inbox_swipe_row.dart';
import 'features/chat/presentation/widgets/composer_menu_sheet.dart';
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
import 'core/theme/sovo_hues.dart';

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
    this.mobileInboxHeaderHeight = 294,
    this.resetRequest = 0,
    this.visible = true,
    this.onUnreadChanged,
    this.onMobileScroll,
    this.onMobileReverseScroll,
    this.onSearchRequested,
    this.onSearchScopeChanged,
    this.onTopicPickerChanged,
    this.onScanQr,
  });

  final VoidCallback? onScanQr;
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
  final double mobileInboxHeaderHeight;
  final int resetRequest;
  final bool visible;
  final VoidCallback? onSearchRequested;
  final VoidCallback? onSearchScopeChanged;
  final ValueChanged<bool>? onTopicPickerChanged;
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
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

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
      if (mounted) _show(_t('ui.couldNotSaveTheDraftOn'));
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
      if (mounted) _show(_t('ui.couldNotRestoreDraftsOrThe'));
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

  /// When the user added a reaction, keyed `messageId:emoji`.
  final _reactionBursts = <String, DateTime>{};

  ({Object? roomId, int epoch, num id, bool desired})? _pendingMessagePin;
  Object? _pinsLoadedRoom;
  int _pinsReadRevision = 0;

  void _resetPinPresentation() {
    _pinAnimationStarts.clear();
    _reactionBursts.clear();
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
  // Last language the person translated a draft into, for this session.
  String? _draftTranslateTarget;

  /// The account settings. [targetLanguage] and [autoTranslate] are what the
  /// open conversation uses, which its own setting can change.
  String _accountTarget = 'vi';
  bool _accountAuto = true;
  Json? _roomTranslation;
  bool _hasArchived = false;
  Map<Object?, String> _groupNicknames = const {};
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
    if (!mounted) return;
    final open = (active?['id'] as num?)?.toInt();
    if (open != null && _chatLockStore.state.value.isRoomHidden(open)) {
      _leaveOpenRoom();
    }
    // A chat that was just locked must leave the story strip too.
    ref.invalidate(frequentContactsProvider);
    setState(() {});
  }

  /// Closes the open conversation and returns to the full inbox.
  void _leaveOpenRoom() {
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
    localChat = ChatLocalState.shared(widget.api);
    unawaited(_initLocal());
    unawaited(_checkArchived());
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
      _show('${_t('ui.couldNotLoadMoreChats')}: $error');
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
    if (type == 'message.updated' && _patchReactionUpdate(event)) return;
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
          _groupNicknames = const {};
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
      var accountTarget = _accountTarget;
      var accountAuto = _accountAuto;
      final roomTranslationRequest = ChatRecords(widget.api)
          .translation(conversation['id'])
          .then<Json?>((value) => value, onError: (Object _) => null);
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
        accountTarget =
            preferences['targetLanguage']?.toString().trim().toLowerCase() ??
            accountTarget;
        accountAuto = preferences['autoTranslate'] != false;
        locale = preferences['appLocale']?.toString() ?? locale;
      } catch (_) {
        // Keep last known preferences when only the preference request fails.
      }
      final roomTranslation = await roomTranslationRequest;
      (target, shouldAutoTranslate) = _effectiveTranslation(
        roomTranslation,
        accountTarget,
        accountAuto,
      );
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
        _accountTarget = accountTarget;
        _accountAuto = accountAuto;
        _roomTranslation = roomTranslation;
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
          if (value is ApiError &&
              [401, 403, 404, 423].contains(value.status)) {
            // 423: the conversation is behind the chat lock.
            if (value.status == 423) unawaited(_chatLockStore.load());
            recentHistory.remove(
              _historyKey(conversation, channelId, targetLanguage),
            );
            messages = [];
          }
        });
      }
    }
  }

  /// What a conversation uses: its own setting, else the account's.
  static (String, bool) _effectiveTranslation(
    Json? room,
    String accountTarget,
    bool accountAuto,
  ) => switch (room?['mode']) {
    'on' => (room!['targetLanguage']?.toString() ?? accountTarget, true),
    'off' => (accountTarget, false),
    _ => (accountTarget, accountAuto),
  };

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
        _groupNicknames = {
          for (final item in response)
            if (item['nickname']?.toString().trim() case final String name
                when name.isNotEmpty)
              item['id']: name,
        };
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
                style: TextStyle(color: context.sovo.text2),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const AppIcon(LucideIcons.messageCircle),
                title: Text(_t('friend.message')),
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
        friendError = _t('ui.couldNotLoadTheFriendStatus');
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
            _show('${_t('ui.couldNotReadTheChannelList')}: $error');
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
      _show('${_t('ui.couldNotLoadTheChannels')}: $error');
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
          throw ApiError(_t('ui.couldNotReadTheGroupS'));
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
        throw ApiError(_t('ui.theServerDoesNotSupportNotification'));
      }
      if (muteMinutes != null && result['messageNotifications'] == true) {
        throw ApiError(_t('ui.theServerDoesNotSupportTimed'));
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
        muted
            ? _t('ui.chatNotificationsAreOff')
            : _t('ui.chatNotificationsAreOn'),
      );
    } catch (error) {
      _show('${_t('ui.couldNotUpdateNotifications')}: $error');
    } finally {
      if (mounted) setState(() => notificationBusy = false);
    }
  }

  Color _folderColor(Object? name) => switch (name) {
    'indigo' => const Color(0xFF4338CA),
    'green' => SovoHues.teal700,
    'orange' => SovoHues.orange700,
    'pink' => SovoHues.pink700,
    'slate' => const Color(0xFF475569),
    _ => const Color(0xFF2563EB),
  };

  Future<void> _moveConversationToFolder(Json room) async {
    try {
      final categories = objects(
        await widget.api.request('GET', '/api/conversation-categories'),
      );
      if (!mounted) return;
      final selected = await showChatChoiceSheet<int>(
        context,
        title: tr(context, 'folderMove.title'),
        confirmLabel: tr(context, 'folderMove.done'),
        createLabel: tr(context, 'folderMove.create'),
        options: [
          for (final category in [
            <String, dynamic>{
              'id': 0,
              'name': tr(context, 'folderMove.none'),
              'color': 'slate',
            },
            ...categories,
          ])
            ChatSheetChoice(
              value: (category['id'] as num).toInt(),
              label: category['name']?.toString() ?? '',
              leading: SovoIconTile(
                LucideIcons.folder,
                color: _folderColor(category['color']),
              ),
            ),
        ],
        selected: ((room['categoryId'] ?? 0) as num).toInt(),
        onCreate: () => unawaited(_manageFolders(createOnly: true)),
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
      _show(_t('ui.chatFoldersUpdated'));
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotUpdateTheFolder')}: $error');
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
      if (mounted) _show('${_t('ui.couldNotUpdateTheReadStatus')}: $error');
    }
  }

  Future<void> _chooseMuteDuration(Json room) async {
    final minutes = await showChatChoiceSheet<int>(
      context,
      title: tr(
        context,
        'mute.title',
      ).replaceAll('{name}', room['name']?.toString() ?? ''),
      confirmLabel: tr(context, 'chat.options.mute'),
      selected: 1440,
      options: [
        for (final duration in [60, 240, 1440, 10080, 0])
          ChatSheetChoice(
            value: duration,
            label: tr(context, 'mute.for$duration'),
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
    await _loadLockedRooms();
    if (!mounted) return;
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

  /// Lists leave locked conversations out, so read the missing ones by id.
  Future<void> _loadLockedRooms() async {
    final known = conversations.map((room) => room['id']).toSet();
    final missing = _chatLockStore.state.value.lockedRoomIds.difference(known);
    final rows = await Future.wait([
      for (final id in missing)
        ChatRecords(widget.api)
            .conversation(id)
            .then<Json?>((room) => room, onError: (Object _) => null),
    ]);
    if (!mounted) return;
    final loaded = rows.whereType<Json>().toList();
    if (loaded.length < missing.length) _show(_t('groupAdmin.loadFailed'));
    if (loaded.isEmpty) return;
    setState(() {
      final ids = conversations.map((room) => room['id']).toSet();
      conversations = [
        ...conversations,
        for (final room in loaded)
          if (!ids.contains(room['id'])) room,
      ]..sort(compareConversationRows);
    });
  }

  Future<void> _checkArchived() async {
    try {
      final rows = await ChatRecords(widget.api).archived(limit: 1);
      final any = rows.any((room) => room['archived'] == true);
      if (mounted && any != _hasArchived) setState(() => _hasArchived = any);
    } catch (_) {
      // The entry keeps its last state until the next check.
    }
  }

  Future<void> _archiveRoom(Json room) async {
    try {
      await ChatRecords(widget.api).setArchived(room['id'], true);
    } catch (_) {
      if (mounted) _show(_t('chatx.archiveFailed'));
      return;
    }
    if (!mounted) return;
    if (active?['id'] == room['id']) _leaveOpenRoom();
    setState(() {
      conversations = [
        for (final item in conversations)
          if (item['id'] != room['id']) item,
      ];
      _hasArchived = true;
    });
    _show(_t('chatx.archiveDone'));
  }

  Future<void> _openArchived() async {
    final room = await Navigator.of(context).push<Json>(
      MaterialPageRoute(builder: (_) => ArchivedChatsScreen(api: widget.api)),
    );
    if (!mounted) return;
    unawaited(_checkArchived());
    await _refresh();
    if (mounted && room != null) await _openRoom(room);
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
    try {
      await _chatLockStore.toggleRoomLock(id, !locked);
    } on ApiError catch (error) {
      if (!mounted) return;
      // The server ended the unlocked session: ask for the PIN and try again.
      if (error.status == 423) {
        final unlocked = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ChatLockPinScreen(store: _chatLockStore),
          ),
        );
        if (!mounted || unlocked != true) return;
        try {
          return await _chatLockStore.toggleRoomLock(id, !locked);
        } on ApiError {
          if (!mounted) return;
        }
      }
      _show(_t('chatx.lockFailed'));
    }
  }

  List<Json> _selectedMessages() => messages
      .where(
        (m) =>
            m['deleted'] != true &&
            _selectedMessageIds.contains((m['id'] as num?)?.toInt()),
      )
      .toList();

  Future<void> _recallSelectedMessages() async {
    final picked = _selectedMessages();
    if (picked.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _t('chat.recallMany').replaceFirst('{n}', '${picked.length}'),
        ),
        content: Text(_t('chat.recallManyHint')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('chat.actions.recall')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _selectedMessageIds.clear());
    for (final message in picked) {
      await _recall(message);
    }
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

  String _messagePreview(String text) => roomMessagePreview(context, text);

  Future<void> _roomActions(Json room) async {
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final roomId = (room['id'] as num?)?.toInt();
    final roomLocked =
        roomId != null &&
        _chatLockStore.state.value.lockedRoomIds.contains(roomId);
    final hasUnread =
        room['manualUnread'] == true ||
        ((room['unreadCount'] as num?) ?? 0) > 0;
    final raw = room['lastMessage']?.toString().trim() ?? '';
    final muted = room['muted'] == true;
    await showChatPeekDialog(
      context,
      api: widget.api,
      room: room,
      preview: raw.isNotEmpty
          ? _messagePreview(raw)
          : tr(context, 'inbox.start'),
      onOpen: () => _openRoom(room),
      actions: [
        (
          id: 'read',
          icon: hasUnread ? LucideIcons.checkCheck : LucideIcons.mail,
          label: tr(context, hasUnread ? 'peek.markRead' : 'peek.markUnread'),
          onTap: () => _setReadState(room, !hasUnread),
        ),
        (
          id: 'pin',
          icon: pinned ? LucideIcons.pinOff : LucideIcons.pin,
          label: tr(context, pinned ? 'peek.unpin' : 'peek.pin'),
          onTap: pinBusy ? null : () => _toggleConversationPin(room),
        ),
        (
          id: 'mute',
          icon: muted ? LucideIcons.bell : LucideIcons.bellOff,
          label: tr(
            context,
            muted ? 'chat.options.unmute' : 'chat.options.mute',
          ),
          onTap: notificationBusy
              ? null
              : muted
              ? () => _toggleConversationNotifications(room)
              : () => _chooseMuteDuration(room),
        ),
        (
          id: 'folder',
          icon: LucideIcons.folder,
          label: tr(context, 'folderMove.title'),
          onTap: () => _moveConversationToFolder(room),
        ),
        (
          id: 'lock',
          icon: roomLocked ? LucideIcons.lockOpen : LucideIcons.lock,
          label: tr(
            context,
            roomLocked ? 'chatLock.unlockRoom' : 'chatLock.lockRoom',
          ),
          onTap: () => _toggleRoomLock(room),
        ),
        (
          id: 'archive',
          icon: LucideIcons.archive,
          label: tr(context, 'chatx.archive'),
          onTap: () => _archiveRoom(room),
        ),
        (
          id: 'clear',
          icon: LucideIcons.trash2,
          label: tr(context, 'peek.clearHistory'),
          onTap: () => _clearConversationHistory(room),
        ),
      ],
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        key: const ValueKey('conversation-pinned-panel'),
        color: context.sovo.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: context.sovo.line),
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        ),
        child: ListTile(
          key: ValueKey('pinned-message-${message['id']}'),
          dense: true,
          leading: AppIcon(
            LucideIcons.pin,
            color: context.sovo.accent,
            size: 19,
          ),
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
    String? stickerSlug,
    bool stickerCaptionVi = false,
    bool replaceDraft = false,
  }) async {
    final text = quickLike
        ? '👍'
        : (stickerSlug ?? sharedText ?? messageController.text.trim());
    final ownsDraft =
        (!quickLike && sharedText == null && stickerSlug == null) ||
        replaceDraft;
    final outgoingAttachments = quickLike || stickerSlug != null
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
      _show(_t('ui.theQueueIsFullTryResending'));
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
        if (stickerSlug != null)
          'kind': stickerCaptionVi ? 'sticker_vi' : 'sticker',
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
        _show(_t('ui.couldNotSaveTheQueueThe'));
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
              'replyToText':
                  object(row['reply'])['kind'] == 'sticker' ||
                      object(row['reply'])['kind'] == 'sticker_vi'
                  ? '[Sticker]'
                  : object(row['reply'])['text'],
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
      _ => ('Đang gửi', _t('ui.sent'), 'Đã xem', 'Không gửi được'),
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
      if (mounted) _show(_t('ui.couldNotSaveTheResendRequest'));
    }
  }

  Future<void> _pickAttachment({bool mediaOnly = false}) async {
    final api = widget.api;
    final epoch = api.generation;
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    if (roomId == null || uploading) return;
    final remaining = 10 - pendingAttachments.length;
    if (remaining <= 0) {
      _show(_t('ui.aMessageCanHaveUpTo'));
      return;
    }
    final files = await FilePicker.pickFiles(
      type: mediaOnly ? FileType.media : FileType.any,
    );
    if (files.isEmpty ||
        !mounted ||
        !identical(api, widget.api) ||
        api.generation != epoch ||
        active?['id'] != roomId ||
        selectedChannelId != channelId) {
      return;
    }
    setState(() => uploading = true);
    final staged = <Json>[];
    try {
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        if (!identical(api, widget.api) || api.generation != epoch) return;
        staged.add(
          await api.upload(
            'chat',
            file.name,
            lookupMimeType(file.name, headerBytes: bytes) ??
                'application/octet-stream',
            bytes,
          ),
        );
      }
      if (mounted &&
          identical(api, widget.api) &&
          api.generation == epoch &&
          active?['id'] == roomId &&
          selectedChannelId == channelId) {
        setState(() => pendingAttachments.addAll(staged));
        staged.clear();
        _saveDraftSoon();
      }
    } catch (value) {
      if (api.generation == epoch) _show(value.toString());
    } finally {
      unawaited(
        api.discardChatMedia(staged.map((a) => '${a['storageRef']}'), epoch),
      );
      if (mounted) setState(() => uploading = false);
    }
  }

  void _clearTranslationChoices() {
    _translationRevision++;
    _originalMessageIds.clear();
    _manualTranslationIds.clear();
  }

  static final _translationLetters = RegExp(r'\p{L}', unicode: true);

  /// Translates the draft into another language and, if the person takes the
  /// translation, puts it in the composer. They still press send themselves.
  Future<void> _translateDraft() async {
    final text = messageController.text.trim();
    if (text.isEmpty) return;
    final api = widget.api;
    final epoch = api.generation;
    final result = await showComposerTranslateSheet(
      context,
      text: text,
      initialTarget:
          _draftTranslateTarget ?? (targetLanguage == 'en' ? 'vi' : 'en'),
      translate: (text, target) async {
        final response = object(
          await api.request('POST', '/api/translate', {
            'text': text,
            'target': target,
          }),
        );
        final translated = (response['translatedText'] ?? '').toString().trim();
        if (translated.isEmpty) throw const FormatException();
        return translated;
      },
      onTargetChanged: (target) => _draftTranslateTarget = target,
    );
    // Replace only the draft that was translated, in the same account.
    if (result == null ||
        !mounted ||
        api.generation != epoch ||
        messageController.text.trim() != text) {
      return;
    }
    messageController.value = TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: result.length),
    );
    setState(() {});
  }

  bool _canTranslateMessage(Json message) {
    final text = message['text']?.toString().trim() ?? '';
    return message['senderId'] != widget.api.user['id'] &&
        message['kind'] != 'sticker' &&
        message['kind'] != 'sticker_vi' &&
        message['deleted'] != true &&
        !isStructuredMessage(message) &&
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
    final nextTarget = target ?? _accountTarget;
    final nextEnabled = enabled ?? _accountAuto;
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/preferences', {
          'targetLanguage': nextTarget,
          'autoTranslate': nextEnabled,
          'appLocale': appLocale,
        }),
      );
      if (!mounted) return;
      _accountTarget = updated['targetLanguage']?.toString() ?? nextTarget;
      _accountAuto = updated['autoTranslate'] != false;
      appLocale = updated['appLocale']?.toString() ?? appLocale;
      await _applyTranslation();
    } catch (value) {
      _show(value.toString());
    }
  }

  /// Uses the stored account and conversation settings for the open messages.
  Future<void> _applyTranslation() async {
    setState(() {
      final (language, enabled) = _effectiveTranslation(
        _roomTranslation,
        _accountTarget,
        _accountAuto,
      );
      if (targetLanguage != language) _clearTranslationChoices();
      targetLanguage = language;
      autoTranslate = enabled;
      if (!autoTranslate) _clearTranslationChoices();
      for (final message in messages) {
        if (message['translationLanguage'] != targetLanguage) {
          message.remove('translatedText');
        }
      }
    });
    recentHistory.clear();
    if (!autoTranslate) return;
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

  Future<void> _showTranslationSettings() async {
    var selected = _accountTarget;
    var enabled = _accountAuto;
    final roomId = active?['id'];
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
                      child: Column(
                        children: [
                          if (roomId != null)
                            ConversationTranslationSection(
                              api: widget.api,
                              roomId: roomId as Object,
                              accountTarget: selected,
                              languageName: languageName,
                              pickLanguage: (language) => showLanguagePicker(
                                sheetContext,
                                selected: language,
                                title: tr(
                                  sheetContext,
                                  'profile.translationLanguage',
                                ),
                              ),
                              onSaved: (settings) {
                                if (!mounted || active?['id'] != roomId) return;
                                _roomTranslation = settings;
                                unawaited(_applyTranslation());
                              },
                            ),
                          Material(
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
                                    leading: const AppIcon(
                                      LucideIcons.sparkles,
                                    ),
                                    title: Text(
                                      tr(context, 'translation.title'),
                                    ),
                                    subtitle: Text(
                                      tr(context, 'translation.subtitle'),
                                    ),
                                    trailing: Switch(
                                      key: const ValueKey(
                                        'chat-auto-translate',
                                      ),
                                      value: enabled,
                                      onChanged: (value) {
                                        setSheetState(() => enabled = value);
                                        _saveTranslationSettings(
                                          enabled: value,
                                        );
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
                                      leading: const AppIcon(
                                        LucideIcons.languages,
                                      ),
                                      title: Text(
                                        tr(
                                          context,
                                          'profile.translationLanguage',
                                        ),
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
                                        if (target == null ||
                                            !context.mounted) {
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
                        ],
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
        title: Text(_t('ui.editMessage')),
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
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft.trim()),
            child: Text(_t('friend.save')),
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

  /// The reaction the viewer wants on each message while requests run,
  /// keyed like [_pendingReactions]; null means "no reaction".
  final _reactionTargets = <String, String?>{};
  final _reactionsInFlight = <String>{};

  /// The server keeps one reaction per viewer and toggles the same emoji
  /// off. Every tap updates the screen at once; the requests then follow
  /// the latest wish, so quick changes ("❤️ then 😂", or a tap to undo)
  /// are never lost, and a burst of taps costs at most one extra request.
  Future<void> _react(Json message, String emoji) async {
    final api = widget.api;
    final epoch = api.generation;
    final key = _reactionKey(message);
    final id = message['id'];
    final visible = _visibleReactions(message);
    final wanted = mineReactionEmoji(visible) == emoji ? null : emoji;
    final burstKey = '$id:$emoji';
    setState(() {
      _pendingReactions[key] = optimisticMessageReactions(visible, emoji);
      _reactionTargets[key] = wanted;
      _reactionBursts.removeWhere(
        (_, start) => DateTime.now().difference(start) > ReactionBurst.duration,
      );
      if (wanted != null) {
        _reactionBursts[burstKey] = DateTime.now();
      } else {
        _reactionBursts.remove(burstKey);
      }
    });
    if (wanted != null) unawaited(HapticFeedback.lightImpact());
    // A request for this message is already running; it reads the new wish
    // when it returns.
    if (!_reactionsInFlight.add(key)) return;
    bool current() =>
        mounted && identical(api, widget.api) && api.generation == epoch;
    Json? shown() => [
      ...messages,
      ...pinnedMessages.map((pin) => object(pin['message'])),
    ].where((row) => row['id'] == id).firstOrNull;
    Json server = shown() ?? message;
    try {
      // Each round moves the server one step towards the wish; two rounds
      // cover any change, the rest guards against a misbehaving server.
      for (var round = 0; round < 4 && current(); round++) {
        final want = _reactionTargets[key];
        final have = mineReactionEmoji(objects(server['reactions']));
        if (want == have) break;
        server = object(
          await api.request('POST', '/api/messages/$id/reactions', {
            // Sending the current emoji again takes it off.
            'emoji': want ?? have,
          }),
        );
        if (!current()) break;
        // A realtime update that already has this change is at least as new
        // as the answer and may hold a later reaction from someone else.
        final row = shown();
        if (row == null ||
            mineReactionEmoji(objects(row['reactions'])) !=
                mineReactionEmoji(objects(server['reactions']))) {
          _replaceMessage(server);
        }
      }
    } catch (_) {
      if (mounted && current()) {
        _reactionBursts.remove(burstKey);
        _show(tr(context, 'feedx.reactionFailed'));
      }
    } finally {
      // Nothing awaits between the last check above and here, so no tap can
      // slip in after the loop decided it was done.
      _reactionsInFlight.remove(key);
      _reactionTargets.remove(key);
      if (mounted) {
        setState(() => _pendingReactions.remove(key));
      } else {
        _pendingReactions.remove(key);
      }
    }
  }

  void _replaceMessage(Json updated) {
    if (!mounted) return;
    // A reaction-only change keeps the rest of the message as it is, so
    // freshly re-signed media links do not reload images on every tap.
    Json merged(Json item) => isReactionOnlyUpdate(item, updated)
        ? {...item, 'reactions': updated['reactions']}
        : updated;
    setState(() {
      messages = [
        for (final item in messages)
          if (item['id'] == updated['id']) merged(item) else item,
      ];
      pinnedMessages = [
        for (final pin in pinnedMessages)
          if (object(pin['message'])['id'] == updated['id'])
            {...pin, 'message': merged(object(pin['message']))}
          else
            pin,
      ];
      final search = serverSearchResults;
      if (search != null) {
        serverSearchResults = [
          for (final item in search)
            if (item['id'] == updated['id']) merged(item) else item,
        ];
      }
    });
  }

  /// Someone reacted to a message in the open timeline: patch that one
  /// message instead of reloading the inbox and the whole history.
  bool _patchReactionUpdate(Json event) {
    final message = object(event['message']);
    final room = active?['id'];
    if (message.isEmpty || room == null) return false;
    if ((event['conversationId'] ?? message['conversationId']) != room) {
      return false;
    }
    final channel = (message['channelId'] as num?)?.toInt() ?? 0;
    if (channel != selectedChannelId) return false;
    final existing = messages
        .where((row) => row['id'] == message['id'])
        .firstOrNull;
    if (existing == null || !isReactionOnlyUpdate(existing, message)) {
      return false;
    }
    _replaceMessage(message);
    return true;
  }

  Future<void> _forwardMessage(
    Json message, {
    List<Json> rest = const [],
  }) async {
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
              for (final item in [message, ...rest]) {
                await widget.api.request(
                  'POST',
                  '/api/conversations/${destination['id']}/messages',
                  {
                    'clientId': DateTime.now().microsecondsSinceEpoch
                        .toString(),
                    'text': item['text']?.toString() ?? '',
                    'forwarded': true,
                    // The server copies attachments from the source message.
                    'forwardSourceMessageId': item['id'],
                  },
                );
              }
              if (!sheetContext.mounted) return;
              Navigator.pop(sheetContext);
              _show(
                _t(
                  'ui.forwardedTo',
                ).replaceFirst('{name}', '${destination['name']}'),
              );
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
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _t('ui.forwardMessage'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.sovo.text,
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
                          : _t('chat.pins.attachment'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.sovo.text2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      autofocus: true,
                      onChanged: (value) =>
                          refreshSheet(() => searchQuery = value),
                      decoration: InputDecoration(
                        prefixIcon: AppIcon(LucideIcons.search),
                        hintText: _t('ui.searchPeopleOrGroups'),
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
                            room['type'] == 'group'
                                ? _t('callHistory.group')
                                : _t('ui.direct'),
                          ),
                          trailing: AppIcon(
                            LucideIcons.arrowRight,
                            color: context.sovo.accent,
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

  Future<void> _savedMessages() async {
    final source = await Navigator.of(context).push<SavedSource>(
      MaterialPageRoute(builder: (_) => SavedMessagesScreen(api: widget.api)),
    );
    if (!mounted || source == null) return;
    var room = conversations
        .where((item) => item['id'] == source.conversationId)
        .firstOrNull;
    try {
      room ??= await ChatRecords(
        widget.api,
      ).conversation(source.conversationId);
    } catch (_) {
      if (mounted) _show(_t('groupAdmin.loadFailed'));
      return;
    }
    if (!mounted) return;
    if (room == null) return _show(_t('chatx.sourceGone'));
    await _openRoom(room);
    if (mounted && active?['id'] == source.conversationId) {
      await _jumpToMessage({'id': source.messageId});
    }
  }

  Widget _savedRow() => ListTile(
    key: const ValueKey('saved-messages'),
    onTap: _savedMessages,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    dense: true,
    leading: CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: const AppIcon(LucideIcons.bookmark),
    ),
    title: Text(
      tr(context, 'chat.savedTitle'),
      style: const TextStyle(
        fontSize: SocoTokens.subtitle,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Text(
      tr(context, 'chatx.savedPrivate'),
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
    final structured = isStructuredMessage(message);
    final sticker =
        message['kind'] == 'sticker' || message['kind'] == 'sticker_vi';
    final action = await showMessageContextMenu(
      context,
      preview: preview,
      position: position,
      mine: message['senderId'] == api.user['id'],
      canCopy:
          !structured &&
          !sticker &&
          (message['text']?.toString().isNotEmpty ?? false),
      // The server would forward only the fixed text of a card.
      canForward: !structured,
      canReport: message['senderId'] != api.user['id'] && !api.isDemo,
      isPinned: _isMessagePinned(message),
      canInteract: !conversationBlocked,
      canSave:
          message['deleted'] != true &&
          message['expiresAt'] == null &&
          !const {'contact_card', 'trip_card'}.contains(message['kind']) &&
          ((message['text']?.toString().trim().isNotEmpty ?? false) ||
              objects(message['attachments']).isNotEmpty),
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
          'report',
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
      try {
        await ChatRecords(api).saveMessage(latest['id'] as Object);
        if (mounted) _show(tr(context, 'common.saved'));
      } catch (_) {
        if (mounted) _show(tr(context, 'chatx.saveFailed'));
      }
    } else if (action == 'report') {
      final sent = await showReportSheet(
        context,
        title: tr(context, 'chatx.reportMessage'),
        send: (reason, details) => ChatRecords(
          api,
        ).reportMessage(latest['id'] as Object, reason, details),
      );
      if (sent && mounted) _show(tr(context, 'friend.reportSent'));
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
    } else if (!RegExp(r'^[a-z_-]+$').hasMatch(action)) {
      // Only emoji reach here; an unknown action word is never sent as one.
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

  Future<void> _newChat() async {
    final room = await Navigator.of(context).push<Json>(
      MaterialPageRoute(
        builder: (_) =>
            NewChatScreen(api: widget.api, onScanQr: widget.onScanQr),
      ),
    );
    if (!mounted || room == null) return;
    await _refresh();
    if (!mounted) return;
    if (room['type'] == 'group') {
      await _openRoom(room);
    } else {
      await _loadMessages(room);
    }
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
        _show(_t('ui.couldNotLoadOlderMessages'));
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
        _show(_t('ui.couldNotLoadTheMessagesIn'));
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
      color: muted && !folderBadge
          ? (railBadge ? SovoHues.badgeMuted : SovoHues.inkMuted)
          : context.sovo.primary,
      border: railBadge
          ? Border.all(color: SovoHues.badgeRing, width: 1.5)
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
        color: !folderBadge && railBadge && muted
            ? SovoHues.navy
            : Colors.white,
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
        setState(
          () => _folderError = '${_t('ui.couldNotLoadFolders')}: $error',
        );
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
            title: _t('folders.title'),
            options: [
              ChatSheetChoice(
                value: -1,
                label: _t('ui.createFolder'),
                leading: SovoIconTile(
                  LucideIcons.plus,
                  color: Color(0xFF2563EB),
                ),
              ),
              for (final category in _folderCategories)
                ChatSheetChoice(
                  value: (category['id'] as num).toInt(),
                  label: category['name'].toString(),
                  leading: SovoIconTile(
                    LucideIcons.folder,
                    color: _folderColor(category['color']),
                  ),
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
        title: Text(
          category == null ? _t('ui.createFolder') : _t('ui.editFolder'),
        ),
        content: TextFormField(
          initialValue: name,
          onChanged: (value) => name = value,
          maxLength: 40,
          autofocus: true,
          decoration: InputDecoration(labelText: _t('ui.folderName')),
        ),
        actions: [
          if (category != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: Text(_t('ui.delete')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('common.cancel')),
          ),
          TextButton(
            onPressed: () {
              if (name.trim().isNotEmpty) {
                Navigator.pop(context, 'save');
              }
            },
            child: Text(_t('friend.save')),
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
            title: Text(_t('ui.deleteFolder')),
            content: Text(_t('ui.theChatsAreKept')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(_t('common.cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(_t('ui.delete')),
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
      if (mounted) _show('${_t('ui.couldNotUpdateTheFolder')}: $error');
    }
  }

  List<({ChatListFilter filter, int? category, String name})> get _folderTabs =>
      [
        (
          filter: ChatListFilter.all,
          category: null,
          name: tr(context, 'inbox.all'),
        ),
        (
          filter: ChatListFilter.unread,
          category: null,
          name: _t('noti.unread'),
        ),
        (
          filter: ChatListFilter.groups,
          category: null,
          name: _t('callHistory.group'),
        ),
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
    final revision = channelCacheRevision;
    final data = await _requestChannels(roomId);
    if (!mounted ||
        (pickerGroup?['id'] != roomId && active?['id'] != roomId) ||
        epoch != widget.api.generation ||
        revision != channelCacheRevision ||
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
        title: Text(name ? _t('ui.renameChannel') : _t('ui.editChannelTopic')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: name ? 80 : 500,
          decoration: InputDecoration(
            labelText: name ? _t('ui.channelName') : _t('ui.channelTopic'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(_t('friend.save')),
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
      _show(name ? _t('ui.channelRenamed') : _t('ui.channelTopicUpdated'));
    } catch (error) {
      _show('${_t('ui.couldNotUpdateTheChannel')}: $error');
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
        throw ApiError(_t('ui.couldNotReadTheChannelNotification'));
      }
      final muted = current['muted'] != true;
      await widget.api.request(
        'PUT',
        '/api/conversations/$roomId/channels/$channelId/notifications',
        {'muted': muted},
      );
      await _reloadGroupChannels(roomId);
      _show(
        muted
            ? _t('ui.channelNotificationsAreOff')
            : _t('ui.channelNotificationsAreOn'),
      );
    } catch (error) {
      _show('${_t('ui.couldNotUpdateChannelNotifications')}: $error');
    }
  }

  Future<void> _deleteChannel(Json room, Json channel) async {
    final roomId = (room['id'] as num?)?.toInt();
    final channelId = (channel['id'] as num?)?.toInt();
    if (roomId == null || channelId == null || channelId == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('ui.deleteChannel')),
        content: Text(
          _t(
            'ui.deleteChannelMembersWillNoLonger',
          ).replaceFirst('{name}', '${channel['name']}'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              _t('ui.deleteChannel2'),
              style: TextStyle(color: Colors.red),
            ),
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
      _show(_t('ui.channelDeleted'));
    } catch (error) {
      _show('${_t('ui.couldNotDeleteTheChannel')}: $error');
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
    const titleColor = SkyColors.ink;
    const subtitleColor = SkyColors.inkSoft;
    final canCreate =
        _topicPermissionRoom == room['id'] &&
        _topicPermissionEpoch == widget.api.generation &&
        _canCreateTopic;
    return SkyBar(
      scene: SkyScene.explore,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space1),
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
              icon: const AppIcon(LucideIcons.chevronLeft),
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
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      Text(
                        "${room['memberCount'] ?? 0} ${tr(context, 'inbox.topicMembers')}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: SocoTokens.caption,
                          color: subtitleColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              MobileSearchAction(
                key: const ValueKey('channel-search-open'),
                color: titleColor,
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
                color: titleColor,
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
                    LucideIcons.messagesSquare,
                  ),
                  if (canCreate)
                    MobileHeaderMenuItem(
                      'create',
                      tr(context, 'inbox.topicCreate'),
                      LucideIcons.plus,
                    ),
                  MobileHeaderMenuItem(
                    'settings',
                    tr(context, 'inbox.topicSettings'),
                    LucideIcons.settings,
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
        title: Text(_t('ui.createAChannel')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('channel-create-name'),
              onChanged: (value) => name = value,
              autofocus: true,
              maxLength: 80,
              decoration: InputDecoration(labelText: _t('ui.channelName')),
            ),
            TextField(
              key: const ValueKey('channel-create-topic'),
              onChanged: (value) => topic = value,
              maxLength: 500,
              decoration: InputDecoration(labelText: _t('ui.channelTopic')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (name.trim().isEmpty) return;
              Navigator.pop(dialogContext, {
                'name': name.trim(),
                'description': topic.trim(),
              });
            },
            child: Text(_t('ui.createChannel')),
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
      _show(_t('ui.channelCreated'));
    } catch (error) {
      _show('${_t('ui.couldNotCreateTheChannel')}: $error');
    }
  }

  Future<void> _clearConversationHistory(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('ui.clearChatHistory')),
        content: Text(_t('ui.allMessagesInYourHistoryWill')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              _t('peek.clearHistory'),
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await widget.api.request(
        'DELETE',
        '/api/conversations/$roomId/history',
      );
      if (!mounted) return;
      final cutoff = result is Map ? result['clearedThroughMessageId'] : null;
      historyCacheRevision++;
      recentHistory.clear();
      if (active?['id'] == roomId) {
        // Ignore history requests started before the server confirmed the cutoff.
        messageLoadGeneration++;
        setState(() {
          messages = messages
              .where(
                (row) =>
                    cutoff is num &&
                    cutoff >= 0 &&
                    row['id'] is num &&
                    (row['id'] as num) > cutoff,
              )
              .toList();
          pinnedMessages = [];
          _resetPinPresentation();
          replyingTo = null;
          loading = false;
          initialTimelinePending = false;
        });
        if (cutoff is! num || cutoff < 0) {
          await _loadMessages(
            active!,
            channelId: selectedChannelId,
            resetHistory: true,
          );
        }
      }
      await _refresh();
      _show(_t('ui.chatHistoryCleared'));
    } catch (error) {
      _show('${_t('ui.couldNotClearTheChatHistory')}: $error');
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
        _show(_t('ui.nicknamesAreOnlyForFriends'));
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
      _show(_t('ui.nicknameUpdated'));
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotSaveTheNickname')}: $error');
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
                    title: board
                        ? _t('ui.groupBoard')
                        : _t('friend.mutualGroups'),
                    onClose: () => Navigator.pop(ctx),
                  ),
                  if (board)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          for (final item in {
                            'all': _t('noti.all'),
                            'poll': _t('chat.composerMenu.poll'),
                            'note': _t('profile.noteTitle'),
                            'reminder': _t('chat.composerMenu.reminder'),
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
                                ? LucideIcons.clipboardList
                                : LucideIcons.users,
                            title: board
                                ? _t('activity.empty')
                                : _t('ui.noGroupsInCommon'),
                            description: board
                                ? _t('ui.pollsNotesAndRemindersShowUp')
                                : _t('ui.groupsYouAreBothInShow'),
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
                                          'poll' => LucideIcons.chartColumn,
                                          'reminder' => LucideIcons.calendar,
                                          _ => LucideIcons.fileText,
                                        }, color: context.sovo.accent)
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
                                        : _t('feedx.members').replaceFirst(
                                            '{n}',
                                            '${item['memberCount']}',
                                          ),
                                  ),
                                  trailing: board && item['pinnedAt'] != null
                                      ? const AppIcon(LucideIcons.pin)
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
      if (mounted) _show('${_t('ui.couldNotLoadTheData')}: $error');
    }
  }

  static const _defaultWallpaper = Color(0xFFF4F6FC);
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
    _show(
      channelId == 0
          ? _t('ui.groupPhotoUpdated')
          : _t('ui.channelPhotoUpdated'),
    );
  }

  /// Short "more" sheet of a direct chat. The full settings open from the title.
  Future<void> _showConversationOptions(Json room) async {
    final roomId = (room['id'] as num).toInt();
    final generation = widget.api.generation;
    final locked = _chatLockStore.state.value.lockedRoomIds.contains(roomId);
    final muted = room['muted'] == true;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => ListView(
        key: const ValueKey('conversation-options-sheet'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(0, 0, 0, SocoTokens.space4),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              room['name']?.toString() ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: SocoTokens.section,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final (value, icon, label) in [
            ('info', LucideIcons.info, 'chat.options.info'),
            ('search', LucideIcons.search, 'chat.options.search'),
            ('shared', LucideIcons.images, 'chat.options.shared'),
            ('translation', LucideIcons.languages, 'chat.options.translation'),
            (
              'mute',
              muted ? LucideIcons.bell : LucideIcons.bellOff,
              muted ? 'chat.options.unmute' : 'chat.options.mute',
            ),
            (
              'lock',
              locked ? LucideIcons.lockOpen : LucideIcons.lock,
              locked ? 'chatLock.unlockRoom' : 'chatLock.lockRoom',
            ),
            ('archive', LucideIcons.archive, 'chatx.archive'),
          ])
            ListTile(
              key: ValueKey('conversation-option-$value'),
              minTileHeight: 52,
              leading: AppIcon(
                icon,
                size: SocoTokens.iconMd,
                color: sheetContext.sovo.text2,
              ),
              title: Text(
                tr(sheetContext, label),
                style: const TextStyle(
                  fontSize: SocoTokens.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => Navigator.pop(sheetContext, value),
            ),
        ],
      ),
    );
    if (!mounted ||
        picked == null ||
        active?['id'] != room['id'] ||
        generation != widget.api.generation) {
      return;
    }
    switch (picked) {
      case 'info':
        await _showConversationInformation(room);
      case 'search':
        _openConversationSearch();
      case 'shared':
        await showSharedContent(context, widget.api, room, channelId: 0);
      case 'translation':
        await _showTranslationSettings();
      case 'mute':
        await _toggleConversationNotifications(room);
      case 'lock':
        await _toggleRoomLock(room);
      case 'archive':
        await _archiveRoom(room);
    }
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
    var isOwner = false;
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
        isOwner = own?['role'] == 'owner';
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
      isGroupOwner: isOwner,
      pinnedCount: _channelPins.length,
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
      case ChatInfoAction.call:
      case ChatInfoAction.video:
        await showCallSurface(
          context,
          api: widget.api,
          conversation: room,
          video: action == ChatInfoAction.video,
        );
      case ChatInfoAction.search:
        _openConversationSearch();
      case ChatInfoAction.translation:
        await _showTranslationSettings();
      case ChatInfoAction.callHistory:
        await openConversationCallHistory(
          context,
          api: widget.api,
          conversation: room,
        );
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
      case ChatInfoAction.folder:
        await _moveConversationToFolder(room);
      case ChatInfoAction.archive:
        await _archiveRoom(room);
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
      case ChatInfoAction.leaveGroup:
        await _openGroupSettings(room, leave: true);
      case ChatInfoAction.pinnedMessages:
        await _showPinnedMessages();
      case ChatInfoAction.topics:
        await _showGroupTopics(room, canCreate: isOwner);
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

  Future<void> _showGroupTopics(Json room, {required bool canCreate}) async {
    final roomId = (room['id'] as num).toInt();
    try {
      await _reloadGroupChannels(roomId);
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotLoadTheChannels')}: $error');
      return;
    }
    if (!mounted || active?['id'] != roomId) return;
    const create = -1;
    final search = TextEditingController();
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .72,
        child: MobileChannelPicker(
          group: room,
          currentUserId: (widget.api.user['id'] as num?)?.toInt(),
          channels: channels,
          generalChannel: generalChannel ?? const {'id': 0},
          searchController: search,
          loading: false,
          selectedId: selectedChannelId,
          onSearchChanged: () {},
          onSelect: (id) => Navigator.pop(sheet, id),
          canCreate: canCreate,
          onCreate: () => Navigator.pop(sheet, create),
        ),
      ),
    );
    search.dispose();
    if (picked == null || !mounted || active?['id'] != roomId) return;
    if (picked == create) {
      await _createGroupChannel(room);
    } else if (picked != selectedChannelId) {
      await _loadMessages(active!, channelId: picked);
    }
  }

  Future<void> _openGroupSettings(Json room, {bool leave = false}) async {
    final left = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GroupMembersScreen(
          api: widget.api,
          conversation: room,
          leaveOnOpen: leave,
        ),
      ),
    );
    if (!mounted) return;
    if (left == true) {
      _leaveOpenRoom();
      setState(() {
        conversations = [
          for (final item in conversations)
            if (item['id'] != room['id']) item,
        ];
      });
      unawaited(_checkArchived());
    } else if (active?['type'] == 'group') {
      // Nicknames and members can have changed.
      unawaited(_loadMentionMembers(active!));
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
      // Saved messages have their own row above the list.
      conversations.where((room) => room['type'] != 'saved'),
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
                else if (widget.mobileInboxHeaderBuilder != null)
                  _mobileInboxHeaderSlot(),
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
                    ? EmptyState(
                        icon: LucideIcons.messagesSquare,
                        title: _t('ui.connectWithoutBorders'),
                        description: _t('ui.pickAChatToStartMessaging'),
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
    final height = widget.mobileInboxHeaderHeight;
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
        clipper: SkySlotClipper(skyTopInset(context)),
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
    final titleColor = context.sovo.text;
    final mutedColor = context.sovo.text2;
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
          color: compactRail && !dark ? SovoHues.badgeRing : context.sovo.bg,
          child: Column(
            children: [
              // Under the channel picker the filters fade but keep their
              // height, so the rail and list never bob as the picker slides
              // in and out.
              SizedBox(
                key: const ValueKey('mobile-filter-slot'),
                height: MobileSubtabBar.height,
                child: IgnorePointer(
                  ignoring: hiddenFilters,
                  child: ExcludeSemantics(
                    excluding: hiddenFilters,
                    child: AnimatedOpacity(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      opacity: hiddenFilters ? 0 : 1,
                      child: _mobileFolderTabs(),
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
                  _chatLockStore.state.value.hasPin)
                ListTile(
                  key: const ValueKey('locked-chats-entry'),
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const AppIcon(LucideIcons.lock, size: 20),
                  title: Text(
                    tr(context, 'chatLock.vaultTitle'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  // The server names the locked chats only while unlocked.
                  trailing: _chatLockStore.state.value.lockedRoomIds.isEmpty
                      ? null
                      : Text(
                          '${_chatLockStore.state.value.lockedRoomIds.length}',
                        ),
                  onTap: _openLockedChats,
                ),
              if (!compactRail &&
                  !hiddenFilters &&
                  !folderFiltered &&
                  roomFilter == ChatListFilter.all &&
                  widget.query.trim().isEmpty &&
                  _hasArchived)
                ListTile(
                  key: const ValueKey('archived-chats-entry'),
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const AppIcon(LucideIcons.archive, size: 20),
                  title: Text(
                    tr(context, 'chatx.archived'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: _openArchived,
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
                        icon: LucideIcons.cloudOff,
                        title: _t('ui.couldNotLoadChats'),
                        description: error,
                        action: FilledButton(
                          onPressed: _refresh,
                          child: Text(_t('ui.retry')),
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
                                return Padding(
                                  padding: EdgeInsets.only(top: 100),
                                  child: EmptyState(
                                    icon: LucideIcons.messagesSquare,
                                    title: _t('ui.noChats'),
                                    description: _t('ui.trySearchingByName'),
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
                                        tooltip: _t('ui.loadMoreChats'),
                                        onPressed: conversationLoadingMore
                                            ? null
                                            : _loadMoreConversations,
                                        icon: const AppIcon(
                                          LucideIcons.ellipsis,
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
                                          ? _t('ui.loadingMore')
                                          : _t('ui.loadMoreChats'),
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
                                  ? _messagePreview(raw)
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
                                      minHeight:
                                          densityNotifier.value.rowHeight + 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? (dark
                                                ? theme
                                                      .colorScheme
                                                      .surfaceContainer
                                                : context.sovo.primarySoft)
                                          : pinned && !compactRail
                                          ? context.sovo.surfaceMuted
                                          : Colors.transparent,
                                    ),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compactRail ? 10 : 16,
                                      vertical:
                                          densityNotifier.value.rowPadding,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: compactRail ? 48 : 52,
                                          height: compactRail ? 48 : 52,
                                          child: Stack(
                                            clipBehavior: Clip.none,
                                            alignment: Alignment.center,
                                            children: [
                                              ConversationAvatarView(
                                                room: room,
                                                size: compactRail ? 48 : 52,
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
                                                                  fontSize:
                                                                      SocoTokens
                                                                          .subtitle,
                                                                  height: 1.25,
                                                                  fontWeight:
                                                                      FontWeight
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
                                                              AppIcon(
                                                                LucideIcons
                                                                    .bellOff,
                                                                size: 14,
                                                                color:
                                                                    mutedColor,
                                                              ),
                                                            ],
                                                            if (pinned) ...[
                                                              const SizedBox(
                                                                width: 3,
                                                              ),
                                                              AppIcon(
                                                                LucideIcons.pin,
                                                                size: 14,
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
                                                          color: showBadge
                                                              ? context
                                                                    .sovo
                                                                    .accent
                                                              : secondaryLabel,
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
                                                        AppIcon(
                                                          LucideIcons.hash,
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
      color: context.sovo.surface,
      child: Column(
        children: [
          SectionHeading(
            eyebrow: _t('ui.messages'),
            title: _t('feedx.chat'),
            description: _t(
              'ui.chatsConnectWithoutBorders',
            ).replaceFirst('{n}', '${conversations.length}'),
            action: TextButton.icon(
              key: const ValueKey('connect-action'),
              onPressed: _newChat,
              style: TextButton.styleFrom(
                foregroundColor: context.sovo.onPrimarySoft,
                backgroundColor: context.sovo.primarySoft,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: context.sovo.line),
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const AppIcon(LucideIcons.arrowUpRight, size: 15),
              label: Text(
                _t('ui.connect'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (loading && conversations.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (error.isNotEmpty && conversations.isEmpty)
            Expanded(
              child: EmptyState(
                icon: LucideIcons.cloudOff,
                title: _t('ui.notConnected'),
                description: error,
                action: FilledButton(
                  onPressed: _refresh,
                  child: Text(_t('ui.retry')),
                ),
              ),
            )
          else if (filtered.isEmpty)
            Expanded(
              child: EmptyState(
                icon: LucideIcons.searchX,
                title: _t('ui.noChatFound'),
                description: _t('ui.tryAnotherNameOrText'),
              ),
            )
          else
            Expanded(
              child: SovoRefresh(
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
                                ? LinearGradient(
                                    colors: [
                                      context.sovo.primarySoft,
                                      _tone(
                                        SovoHues.washLilac,
                                        (c) => c.surface2,
                                      ),
                                    ],
                                  )
                                : null,
                            border: selected
                                ? Border(
                                    left: BorderSide(
                                      color: context.sovo.primary,
                                      width: 3,
                                    ),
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
                                        decoration: BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: context.sovo.line,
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
                                                    style: TextStyle(
                                                      color: context.sovo.text,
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
                                                        ? '${sender.isNotEmpty ? '$sender: ' : ''}${_messagePreview(room['lastMessage'].toString())}'
                                                        : room['type'] ==
                                                              'group'
                                                        ? _t(
                                                            'feedx.members',
                                                          ).replaceFirst(
                                                            '{n}',
                                                            '${room['memberCount']}',
                                                          )
                                                        : _t(
                                                            'contacts.startChat',
                                                          ),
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
          searchError = '${_t('ui.couldNotLoadMoreResults')}: $error';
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
        setState(
          () => searchError = '${_t('ui.couldNotLoadMoreResults')}: $error',
        );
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
      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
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
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        key: const ValueKey('conversation-search-sender'),
                        isExpanded: true,
                        value: searchSenderId,
                        style: TextStyle(
                          fontFamily: 'Be Vietnam Pro',
                          color: scheme.onSurface,
                          fontSize: 13,
                        ),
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
                  icon: const AppIcon(LucideIcons.calendarDays, size: 17),
                  label: Text(
                    searchDates == null
                        ? tr(context, 'chat.find.period')
                        : '${MaterialLocalizations.of(context).formatShortMonthDay(searchDates!.start)}'
                              ' – ${MaterialLocalizations.of(context).formatShortMonthDay(searchDates!.end)}',
                    maxLines: 2,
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
                  icon: const AppIcon(LucideIcons.x, size: 16),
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
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: SocoTokens.caption,
              ),
            ),
          ),
          if (searchLoading) const LinearProgressIndicator(minHeight: 2),
          if (searchError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                searchError,
                style: TextStyle(
                  color: scheme.error,
                  fontSize: SocoTokens.caption,
                ),
              ),
            ),
          if (searchHasMore)
            TextButton.icon(
              onPressed: searchLoading ? null : _loadMoreMessageSearch,
              icon: const AppIcon(LucideIcons.chevronDown, size: 17),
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
        : selectedChannel?['name']?.toString() ?? _t('ui.channel');
    final channelTopic =
        selectedChannel?['description']?.toString().trim() ?? '';
    final groupSubtitle = selectedChannelId == 0
        ? _t('feedx.members').replaceFirst('{n}', '${room['memberCount'] ?? 0}')
        : channelTopic.isNotEmpty
        ? channelTopic
        : _t('ui.inGroup').replaceFirst('{name}', '${room['name'] ?? ''}');
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth <= 760;
        final veryNarrow = constraints.maxWidth <= 360;
        final actionGap = compact ? 0.0 : 6.0;
        return ChatPhotoWallpaperBackground(
          api: widget.api,
          conversationId: (room['id'] as num?)?.toInt(),
          fallbackColor: _wallpaperColor(room['wallpaper']),
          child: Column(
            children: [
              _conversationHeaderFrame(
                compact: compact,
                group: room['type'] == 'group',
                child: Padding(
                  padding: EdgeInsets.only(
                    left: compact ? SocoTokens.space1 : 14,
                    right: compact ? SocoTokens.space1 : 14,
                  ),
                  child: searchingMessages
                      ? Row(
                          children: [
                            MobileSearchAction(
                              back: true,
                              color: compact ? SkyColors.ink : null,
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
                                tooltip: _t('ui.back'),
                                onPressed: _closeConversation,
                                icon: const AppIcon(LucideIcons.chevronLeft),
                              ),
                            ],
                            Expanded(
                              child: Tooltip(
                                message: room['type'] == 'group'
                                    ? selectedChannelId == 0
                                          ? _t('ui.groupInfo')
                                          : _t('ui.channelInfo')
                                    : _t('chat.options.info'),
                                child: InkWell(
                                  key: const ValueKey('chat-more-actions'),
                                  borderRadius: BorderRadius.circular(
                                    SocoTokens.radiusMd,
                                  ),
                                  onTap: () =>
                                      _showConversationInformation(room),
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
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    room['type'] == 'group'
                                                        ? activeChannel
                                                        : room['name']
                                                                  ?.toString() ??
                                                              '',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: compact
                                                          ? SkyColors.ink
                                                          : context.sovo.text,
                                                      fontSize:
                                                          compact && !veryNarrow
                                                          ? 18
                                                          : 16,
                                                      height: compact
                                                          ? 1.3
                                                          : null,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                if (compact &&
                                                    room['type'] == 'group')
                                                  const AppIcon(
                                                    LucideIcons.chevronRight,
                                                    size: SocoTokens.iconSm,
                                                    color: SkyColors.inkSoft,
                                                  ),
                                              ],
                                            ),
                                            Text(
                                              room['type'] == 'group'
                                                  ? groupSubtitle
                                                  : room['online'] == true
                                                  ? (compact
                                                        ? _t('newChat.online')
                                                        : _t('ui.activeNow'))
                                                  : _t('ui.privateChat'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    fontSize: compact
                                                        ? 12
                                                        : null,
                                                    height: compact
                                                        ? 1.4
                                                        : null,
                                                    fontWeight: compact
                                                        ? FontWeight.w500
                                                        : null,
                                                    color: compact
                                                        ? SkyColors.inkSoft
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
                              tooltip: _t('friend.call'),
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
                              tooltip: _t('callHistory.video'),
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
                            // Groups open their settings from the title.
                            if (!compact || room['type'] != 'group') ...[
                              _chatAction(
                                key: const ValueKey('chat-options-action'),
                                tooltip: room['type'] == 'group'
                                    ? _t('ui.groupSettings')
                                    : tr(context, 'chat.options.title'),
                                compact: compact,
                                veryNarrow: veryNarrow,
                                onPressed: () => compact
                                    ? _showConversationOptions(room)
                                    : _showConversationInformation(room),
                                icon: LucideIcons.ellipsis,
                              ),
                              SizedBox(width: actionGap),
                            ],
                            if (!compact) ...[
                              _chatAction(
                                tooltip: searchingMessages
                                    ? _t('ui.closeSearch')
                                    : _t('ui.searchMessages'),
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
                      color: context.sovo.accent,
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
                      _t(
                        'ui.pinnedActivities',
                      ).replaceFirst('{n}', '${pinnedActivities.length}'),
                    ),
                    trailing: const AppIcon(LucideIcons.chevronRight),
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
                                        ? LucideIcons.searchX
                                        : LucideIcons.hand,
                                    title: searchingMessages
                                        ? _t('ui.noMessagesFound')
                                        : _t('contacts.startChat'),
                                    description: searchingMessages
                                        ? _t('ui.tryAnotherKeywordOrFilter')
                                        : _t('ui.sendTheFirstMessageNow'),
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
                    final picked = _selectedMessages();
                    setState(() => _selectedMessageIds.clear());
                    if (picked.isEmpty) return;
                    unawaited(
                      _forwardMessage(
                        picked.first,
                        rest: picked.skip(1).toList(),
                      ),
                    );
                  },
                  onRecall:
                      _selectedMessages().every(
                        (m) => m['senderId'] == widget.api.user['id'],
                      )
                      ? _recallSelectedMessages
                      : null,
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
          child: Text(
            olderLoading ? _t('ui.loading') : _t('ui.loadOlderMessages'),
          ),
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
              textStyle: const TextStyle(
                fontFamily: kSovoFontFamily,
                fontSize: 12,
              ),
            ),
            icon: const AppIcon(LucideIcons.pin, size: 13),
            label: Text(label, textAlign: TextAlign.center),
          ),
        );
      }
      final activity = byId[event['activityId']]!;
      final label = activityLabel(activity['kind']?.toString() ?? '');
      final verb = event['kind'] == 'created'
          ? _t('ui.created')
          : event['kind'] == 'voted'
          ? _t('ui.votedIn')
          : _t('ui.changedTheirVoteIn');
      return Center(
        child: TextButton.icon(
          key: ValueKey('group-event-${event['id']}'),
          icon: const AppIcon(LucideIcons.clipboardList, size: 17),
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
      if (DateUtils.isSameDay(now, date)) return _t('noti.today');
      if (DateUtils.isSameDay(
        DateTime(now.year, now.month, now.day - 1),
        date,
      )) {
        return _t('ui.yesterday');
      }
      return MaterialLocalizations.of(context).formatCompactDate(date);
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
          _clock(time),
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
              child: Text(
                gapLoading
                    ? _t('ui.loading')
                    : _t('ui.loadTheMessagesInBetween'),
              ),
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
                      _t('ui.unreadMessages'),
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
          // The last bubble of a cluster always shows its time below.
          if (_timeShownKey == key && time != null && joins(message, next))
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
                        tooltip: _t('ui.goToTheLatestMessage'),
                        color: context.sovo.accent,
                        onPressed: () => unawaited(_scrollToBottom()),
                        icon: const AppIcon(LucideIcons.arrowDown),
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
        foregroundColor: compact ? SkyColors.ink : context.sovo.accent,
        backgroundColor: Colors.transparent,
        side: BorderSide.none,
        minimumSize: size,
        maximumSize: size,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ),
      icon: AppIcon(icon, size: SocoTokens.iconLg),
    );
  }

  Widget _conversationHeaderFrame({
    required bool compact,
    required bool group,
    required Widget child,
  }) {
    const key = ValueKey('conversation-header');
    if (compact) {
      return SkyBar(
        key: key,
        scene: group ? SkyScene.explore : SkyScene.chat,
        child: child,
      );
    }
    return Container(
      key: key,
      constraints: const BoxConstraints(minHeight: 74),
      decoration: context.sovo.isDark
          ? BoxDecoration(
              color: context.sovo.surface,
              border: Border(bottom: BorderSide(color: context.sovo.line)),
            )
          : null,
      child: child,
    );
  }

  Widget _dayDivider(String label) {
    return Center(
      child: Container(
        key: ValueKey('conversation-day-divider-$label'),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: _tone(SovoHues.whiteAE6, (c) => c.surface2),
          border: Border.all(color: _tone(SovoHues.bubbleLine, (c) => c.line)),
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
            color: _tone(SovoHues.inkFaint, (c) => c.text2),
            fontSize: SocoTokens.caption,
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
        ? _t('ui.loadingFriendStatus')
        : switch (relationship) {
            'accepted' => _t('ui.youAreFriends'),
            'incoming' => _t('ui.youHaveAFriendRequest'),
            'outgoing' => _t('ui.friendRequestSent'),
            _ => _t('ui.youAreNotFriendsYet'),
          };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: _tone(Colors.white, (c) => c.surface),
        border: Border(bottom: BorderSide(color: context.sovo.line)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppIcon(
            relationship == 'accepted'
                ? LucideIcons.userCheck
                : LucideIcons.userPlus,
            size: 17,
            color: context.sovo.accent,
          ),
          Text(
            status,
            style: TextStyle(
              color: _tone(SovoHues.inkSoft, (c) => c.text2),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (friendError.isNotEmpty)
            TextButton(
              onPressed: friendActionBusy || active == null
                  ? null
                  : () => _refreshFriendConnection(active!),
              child: Text(_t('ui.retry')),
            )
          else if (!friendLoading && relationship != 'accepted')
            FilledButton.icon(
              onPressed: friendActionBusy ? null : _friendAction,
              icon: AppIcon(
                relationship == 'outgoing'
                    ? LucideIcons.x
                    : relationship == 'incoming'
                    ? LucideIcons.check
                    : LucideIcons.userPlus,
                size: 17,
              ),
              label: Text(
                relationship == 'outgoing'
                    ? _t('explore.friendCancel')
                    : relationship == 'incoming'
                    ? _t('noti.accept')
                    : _t('map.addFriend'),
              ),
            ),
          if (!friendLoading && relationship == 'incoming')
            TextButton(
              onPressed: friendActionBusy
                  ? null
                  : () => _friendAction(decline: true),
              child: Text(_t('noti.decline')),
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

  /// Quoted message: inside the bubble, or on its own above an attachment.
  Widget _replyQuote(Json message, double maxWidth, {required bool onBubble}) {
    final sender = message['replyToSender']?.toString() ?? '';
    final ink = onBubble ? Colors.white : context.sovo.text2;
    final room = active!;
    final Object? name;
    if (sender == widget.api.user['username']) {
      name = widget.api.user['displayName'];
    } else if (sender == room['otherUsername']) {
      name = room['name'];
    } else {
      name = null;
    }
    final author = name?.toString() ?? sender;
    return Semantics(
      button: true,
      child: GestureDetector(
        key: ValueKey('chat-reply-quote-${message['id']}'),
        behavior: HitTestBehavior.opaque,
        onTap: _pinJumpLoading
            ? null
            : () => _jumpToMessage({'id': message['replyToMessageId']}),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: SocoTokens.touch,
            maxWidth: maxWidth,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 3,
                  color: onBubble ? Colors.white : context.sovo.accent,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sender.isNotEmpty)
                    Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        fontWeight: FontWeight.w700,
                        color: onBubble ? Colors.white : context.sovo.accent,
                      ),
                    ),
                  Text(
                    switch (message['replyToText']?.toString()) {
                      null => _t('ui.messageRecalled'),
                      '' => tr(context, 'chat.pins.attachment'),
                      final text => _messagePreview(text),
                    },
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: SocoTokens.caption, color: ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  /// MSG-005: switches between the translation and the original in place.
  Widget _translationToggle(
    Json message, {
    required bool translated,
    required bool mine,
  }) => TextButton(
    key: ValueKey('chat-translation-toggle-${message['id']}'),
    style: TextButton.styleFrom(
      foregroundColor: mine ? Colors.white : context.sovo.accent,
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.zero,
      alignment: AlignmentDirectional.centerStart,
      visualDensity: VisualDensity.standard,
      textStyle: Theme.of(context).textTheme.bodySmall,
    ),
    onPressed: () {
      final id = (message['id'] as num).toInt();
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        if (translated) {
          _originalMessageIds.add(id);
        } else {
          _manualTranslationIds.add(id);
          _originalMessageIds.remove(id);
        }
      });
    },
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppIcon(LucideIcons.languages, size: SocoTokens.iconSm),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            tr(
              context,
              translated ? 'chat.actions.original' : 'chat.actions.translation',
            ),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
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
    final maxBubbleWidth = math.min(
      280.0,
      MediaQuery.sizeOf(context).width * .72,
    );
    final isPinned = _isMessagePinned(message);
    final rawText = message['text']?.toString().trim() ?? '';
    final gif = !deleted && isGiphyMedia(rawText);
    final stickerMessage =
        message['kind'] == 'sticker' || message['kind'] == 'sticker_vi';
    final sticker = !deleted && stickerMessage ? bundledSticker(rawText) : null;
    final emojiOnly = !deleted && _emojiOnlyText.hasMatch(rawText);
    final contactUser = deleted ? null : contactCardUsername(rawText);
    final structured =
        !deleted && pending == null && isStructuredMessage(message);
    final hasTextBubble =
        !gif &&
        (!stickerMessage || deleted) &&
        !structured &&
        contactUser == null &&
        (deleted || rawText.isNotEmpty);
    final canTranslate =
        pending == null &&
        !deleted &&
        _hasDistinctTranslation(message) &&
        (showsTranslation ||
            _originalMessageIds.contains((message['id'] as num).toInt()));
    final storyReplyId = active?['type'] == 'direct'
        ? messageStoryReplyId(message)
        : null;
    final direct = active?['type'] == 'direct';
    final senderName =
        (direct ? null : _groupNicknames[message['senderId']]) ??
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
      if (message['editedAt'] != null) _t('ui.edited'),
      if (showsTranslation) _t('ui.translatedByAi'),
    ].join(' · ');
    final sentAt = pending == null && !joinsNext
        ? DateTime.tryParse(message['createdAt']?.toString() ?? '')?.toLocal()
        : null;
    final showMetadata = metadata.isNotEmpty || sentAt != null;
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
              _t('ui.forwarded1Message'),
              style: TextStyle(color: _mutedText, fontSize: 12),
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
        if (message['replyToMessageId'] != null && !hasTextBubble)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _replyQuote(message, maxBubbleWidth, onBubble: false),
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
                    if (sticker != null)
                      Image.asset(
                        stickerAssetPath(
                          sticker.imageFor(
                            memeCaptionVi: message['kind'] == 'sticker_vi',
                          ),
                        )!,
                        width: 144,
                        height: 144,
                        fit: BoxFit.contain,
                        semanticLabel: sticker.labelFor(_composerLocale()),
                      )
                    else if (stickerMessage && !deleted)
                      Text(tr(context, 'chat.composerMenu.sticker'))
                    else if (gif)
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
                            child: Center(child: AppIcon(LucideIcons.imageOff)),
                          ),
                        ),
                      )
                    else if (structured)
                      StructuredMessageCard(
                        key: ValueKey('chat-card-${message['id']}'),
                        api: widget.api,
                        message: message,
                        isFriend: _contactFriends.contains,
                        onOpenProfile: (username, name) => _showMentionProfile(
                          MentionCandidate(
                            username: username,
                            displayName: name,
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
                                : EdgeInsets.fromLTRB(
                                    14,
                                    10,
                                    14,
                                    canTranslate ? 0 : 10,
                                  ),
                            decoration: emojiOnly
                                ? null
                                : BoxDecoration(
                                    color: mine && !deleted
                                        ? null
                                        : context.sovo.bubbleIn,
                                    gradient: mine && !deleted
                                        ? context.sovo.bubbleOut
                                        : null,
                                    border: mine && !deleted
                                        ? null
                                        : Border.all(color: context.sovo.line),
                                    borderRadius: clusterBubbleRadius(
                                      mine: mine,
                                      joinsPrevious: joinsPrevious,
                                      joinsNext: joinsNext,
                                    ),
                                  ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (message['replyToMessageId'] != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: _replyQuote(
                                      message,
                                      maxBubbleWidth,
                                      onBubble: mine && !deleted,
                                    ),
                                  ),
                                TranslateReveal(
                                  // Plays when the translation appears or is switched.
                                  revealToken: showsTranslation
                                      ? 't:$translated'
                                      : 'original',
                                  sweepColor: mine
                                      ? Colors.white
                                      : context.sovo.primary,
                                  child: ChatMentionText(
                                    text: deleted
                                        ? _t('ui.thisMessageWasRecalled')
                                        : showsTranslation
                                        ? translated
                                        : message['text']?.toString() ?? '',
                                    members: mentionMembers,
                                    onMemberTap: _showMentionProfile,
                                    style: TextStyle(
                                      color: mine && !deleted
                                          ? Colors.white
                                          : context.sovo.text,
                                      fontStyle: deleted
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      fontSize: emojiOnly ? 34 : 14,
                                      height: emojiOnly ? 1.2 : 1.46,
                                    ),
                                  ),
                                ),
                                if (canTranslate)
                                  _translationToggle(
                                    message,
                                    translated: showsTranslation,
                                    mine: mine,
                                  ),
                              ],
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
                                selected: reaction['mine'] == true,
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
                                      child: Container(
                                        key: ValueKey(
                                          'chat-reaction-${message['id']}-${reaction['emoji']}',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 3,
                                        ),
                                        // The viewer's own reaction stands
                                        // out from everyone else's.
                                        decoration: BoxDecoration(
                                          color: reaction['mine'] == true
                                              ? context.sovo.primarySoft
                                              : context.sovo.surface,
                                          borderRadius: BorderRadius.circular(
                                            SocoTokens.radiusLg,
                                          ),
                                          border: Border.all(
                                            color: reaction['mine'] == true
                                                ? context.sovo.primary
                                                : context.sovo.line,
                                          ),
                                        ),
                                        child: ReactionBurst(
                                          startedAt:
                                              _reactionBursts['${message['id']}:${reaction['emoji']}'],
                                          color: context.sovo.like,
                                          child: Text(
                                            '${reaction['emoji']}${(reaction['count'] as num? ?? 0) > 1 ? " ${reaction['count']}" : ""}',
                                            semanticsLabel:
                                                '${reaction['emoji']} ${reaction['count'] ?? 1}',
                                            style: TextStyle(
                                              fontSize: SocoTokens.label,
                                              color: reaction['mine'] == true
                                                  ? context.sovo.onPrimarySoft
                                                  : context.sovo.text,
                                              fontWeight:
                                                  reaction['mine'] == true
                                                  ? FontWeight.w700
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ),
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
                : Wrap(
                    children: [
                      if (sentAt != null)
                        Text(
                          '${_clock(sentAt)}${metadata.isEmpty ? '' : ' · '}',
                          key: ValueKey('chat-sent-at-${message['id']}'),
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: _mutedText),
                        ),
                      if (metadata.isNotEmpty)
                        Text(
                          metadata,
                          key: deliveryKey,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: _mutedText),
                        ),
                    ],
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
                    if (!direct)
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
                      child: Center(child: AppIcon(LucideIcons.imageOff)),
                    ),
                  ),
                ),
              )
            else
              ActionChip(
                onPressed: () => openAttachment(context, item),
                avatar: Icon(
                  item['kind'] == 'video'
                      ? LucideIcons.video
                      : item['kind'] == 'audio'
                      ? LucideIcons.audioLines
                      : LucideIcons.fileText,
                  size: 18,
                ),
                label: Text(
                  item['name']?.toString() ?? _t('chat.composerMenu.file'),
                ),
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
                  title: Text(_t('ui.quickReplies')),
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
                            decoration: InputDecoration(
                              labelText: _t('ui.shortcutEGThanks'),
                            ),
                            validator: (value) =>
                                RegExp(
                                  r'^[a-z0-9_-]{1,32}$',
                                ).hasMatch(value ?? '')
                                ? null
                                : _t('ui.useOnlyAZ09'),
                            onChanged: (value) => shortcut = value.trim(),
                          ),
                          TextFormField(
                            initialValue: body,
                            maxLength: 4000,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: _t('activity.body'),
                            ),
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? _t('ui.enterTheText')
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
                      child: Text(_t('common.cancel')),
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
                      child: Text(_t('friend.save')),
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
                if (mounted)
                  _show('${_t('ui.couldNotSaveTheQuickReply')}: $error');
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
                if (mounted)
                  _show('${_t('ui.couldNotDeleteTheQuickReply')}: $error');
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
                      title: _t('ui.quickReplies'),
                      onClose: () => Navigator.pop(sheetContext),
                      action: IconButton(
                        icon: const AppIcon(LucideIcons.plus),
                        tooltip: _t('ui.createTemplate'),
                        onPressed: () => edit(null),
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? EmptyState(
                              icon: LucideIcons.zap,
                              title: _t('ui.noMatchingTemplate'),
                              description: _t('ui.createATemplateToInsertText'),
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
                                                tooltip: _t('ui.editTemplate'),
                                                onPressed: () => edit(item),
                                              ),
                                              IconButton(
                                                icon: const AppIcon(
                                                  LucideIcons.trash2,
                                                ),
                                                tooltip: _t(
                                                  'ui.deleteTemplate',
                                                ),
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
      if (mounted) _show('${_t('ui.couldNotLoadQuickReplies')}: $error');
    }
  }

  Future<void> _addGeneratedMedia(
    String name,
    String mime,
    Future<Uint8List?> Function() choose,
  ) async {
    final roomId = active?['id'];
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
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
        identical(api, widget.api) &&
        api.generation == epoch;
    var ownUpload = false;
    try {
      final data = await choose();
      if (data == null || !current()) return;
      ownUpload = true;
      setState(() => uploading = true);
      final attachment = await api.upload('chat', name, mime, data);
      if (current()) {
        setState(() => pendingAttachments.add(attachment));
        _saveDraftSoon();
      } else {
        unawaited(api.discardChatMedia(['${attachment['storageRef']}'], epoch));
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
        ? await showStickerPicker(
            context,
            loadPacks: () async {
              final loaded = parseStickerPacksResponse(
                await widget.api.request('GET', '/api/stickers/packs'),
              );
              if (mounted && loaded.isNotEmpty) _stickerPacks = loaded;
              return loaded;
            },
          )
        : await showGiphyPicker(context);
    if (!mounted || choice == null || !current()) return;
    if (choice.startsWith('@tab:')) {
      return _openComposerPanel(choice.substring(5), current);
    }
    if (tab == 'sticker') {
      final bundled = bundledStickerForSelection(choice);
      if (bundled != null) {
        await _send(
          stickerSlug: bundled.slug,
          stickerCaptionVi:
              bundled.memeViUrl != null &&
              choice == 'asset:assets${bundled.memeViUrl}',
        );
        return;
      }
      if (choice.startsWith('asset:') || choice.startsWith('url:')) {
        await _addGeneratedMedia(
          'sticker.webp',
          'image/webp',
          () => loadCatalogStickerBytes(choice),
        );
      } else {
        await _addGeneratedMedia(
          'sticker.png',
          'image/png',
          () => createStickerPng(choice),
        );
      }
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

  Future<void> _showComposerMenu({bool emojiOnly = false}) async {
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
    if (!emojiOnly) {
      final picked = await showComposerMenuSheet(
        context,
        group: room['type'] == 'group',
        cards: channel == 0 && !widget.api.isDemo,
      );
      if (mounted && picked != null && current()) {
        await _runComposerAction(picked);
      }
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .46,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            children: [
              const ComposerPanelTabs(current: 'emoji'),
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

  /// Sends a card and shows it. Returns the new message, or null on failure.
  Future<Json?> _sendCard(Json room, Future<Json> Function() send) async {
    final Json sent;
    try {
      sent = await send();
    } catch (error) {
      if (mounted) {
        final status = error is ApiError ? error.status : null;
        _show(_t(status == 429 ? 'chatx.locationTooFast' : 'chatx.sendFailed'));
      }
      return null;
    }
    if (mounted && active?['id'] == room['id'] && selectedChannelId == 0) {
      await _loadMessages(active!);
      if (mounted) unawaited(_scrollToBottom());
    }
    return sent;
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
        // Topics and the demo take a contact only as a profile link.
        if (channel == 0 && !widget.api.isDemo) {
          await _sendCard(
            room,
            () => ChatRecords(widget.api).sendContact(roomId, username),
          );
        } else {
          await _send(sharedText: contactCardUrl(username));
        }
      case 'trip':
        final trip = await pickTrip(context, widget.api);
        if (trip == null || !mounted || !current()) return;
        await _sendCard(
          room,
          () => ChatRecords(widget.api).sendTrip(roomId, trip),
        );
      case 'location':
        final minutes = await pickLocationShare(context);
        if (minutes == null || !mounted || !current()) return;
        final point = await devicePoint();
        if (!mounted || !current()) return;
        if (point == null) return _show(_t('safety.noPlace'));
        final api = widget.api;
        final sent = await _sendCard(
          room,
          () => ChatRecords(api).sendLocation(
            roomId,
            point.latitude,
            point.longitude,
            minutes: minutes,
          ),
        );
        final id = (sent?['id'] as num?)?.toInt();
        if (minutes > 0 && id != null) {
          LiveLocationSender.keep(
            api,
            id,
            DateTime.now().add(Duration(minutes: minutes)),
          );
        }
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
    _ => _t('friend.message'),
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

  Color get _mutedText => context.sovo.text2;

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

  Widget _composer({required double availableHeight}) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final hasMessageContent =
        messageController.text.trim().isNotEmpty ||
        pendingAttachments.isNotEmpty;
    return Container(
      key: const ValueKey('conversation-composer'),
      decoration: compact
          ? BoxDecoration(
              color: context.sovo.surface,
              border: Border(top: BorderSide(color: context.sovo.line)),
            )
          : null,
      padding: EdgeInsets.fromLTRB(
        compact ? 4 : 11,
        compact ? 8 : (replyingTo == null ? 9 : 6),
        compact ? 4 : 11,
        MediaQuery.paddingOf(context).bottom + (compact ? 8 : 9),
      ),
      child: Column(
        children: [
          if (replyingTo case final reply?)
            ComposerReplyPreview(
              key: const ValueKey('composer-reply-preview'),
              sender: (reply['senderDisplayName'] ?? reply['sender'] ?? '')
                  .toString()
                  .trim(),
              quote: reply['kind'] == 'sticker' || reply['kind'] == 'sticker_vi'
                  ? tr(context, 'chat.composerMenu.sticker')
                  : reply['text']?.toString().trim() ?? '',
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
                                  final ref = attachment['storageRef'];
                                  if (localReady && ref is String) {
                                    unawaited(
                                      localChat.discardRemovedMedia(ref),
                                    );
                                  }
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
              label: Text(_t('ui.chooseAQuickReply')),
            ),
          if (_mentionCandidates.isNotEmpty)
            ComposerMentionSuggestions(
              matches: _mentionCandidates,
              availableHeight: availableHeight,
              fetchProfileImages: !widget.api.isDemo,
              onSelect: _selectMention,
            ),
          _buildStickerSuggestionBar(),
          _composerInputRow(compact: compact, hasContent: hasMessageContent),
        ],
      ),
    );
  }

  String? _dismissedStickerDraft;
  List<StickerPack> _stickerPacks = defaultStickerPacks;

  Widget _buildStickerSuggestionBar() {
    final draft = messageController.text.trim();
    if (draft.isEmpty ||
        draft == _dismissedStickerDraft ||
        pendingAttachments.isNotEmpty ||
        uploading ||
        conversationBlocked ||
        !localReady) {
      return const SizedBox.shrink();
    }
    final items = suggestCatalogStickers(_stickerPacks, draft, limit: 6);
    if (items.isEmpty) return const SizedBox.shrink();
    return StickerSuggestionBar(
      items: items,
      onDismiss: () => setState(() => _dismissedStickerDraft = draft),
      onSelect: (selection) async {
        final bundled = bundledStickerForSelection(selection);
        if (bundled != null) {
          await _send(
            stickerSlug: bundled.slug,
            stickerCaptionVi:
                bundled.memeViUrl != null &&
                selection == 'asset:assets${bundled.memeViUrl}',
            replaceDraft: true,
          );
          return;
        }
        await _addGeneratedMedia(
          'sticker.webp',
          'image/webp',
          () => loadCatalogStickerBytes(selection),
        );
      },
    );
  }

  Widget _composerInputRow({required bool compact, required bool hasContent}) {
    // The photo shortcut makes room for the text; "+" still offers it.
    final showsMedia = !hasContent && MediaQuery.sizeOf(context).width >= 340;
    final canTranslateDraft = _translationLetters.hasMatch(
      messageController.text,
    );
    final sovo = context.sovo;
    final disabled = uploading || conversationBlocked || !localReady;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
      borderSide: BorderSide.none,
    );
    ButtonStyle action(Color color) => IconButton.styleFrom(
      foregroundColor: color,
      backgroundColor: Colors.transparent,
      side: BorderSide.none,
      fixedSize: const Size.square(SocoTokens.touch),
      minimumSize: const Size.square(SocoTokens.touch),
      maximumSize: const Size.square(SocoTokens.touch),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      shape: const CircleBorder(),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        IconButton(
          key: const ValueKey('composer-plus-action'),
          tooltip: tr(context, 'ui.moreOptions'),
          style: action(sovo.text),
          onPressed: disabled ? null : _showComposerMenu,
          icon: uploading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const AppIcon(LucideIcons.plus, size: SocoTokens.iconLg),
        ),
        if (!compact)
          IconButton(
            key: const ValueKey('composer-file-action'),
            tooltip: tr(context, 'ui.attachFile'),
            style: action(sovo.text2),
            onPressed: disabled ? null : _pickAttachment,
            icon: const AppIcon(LucideIcons.paperclip),
          ),
        Expanded(
          child: TextField(
            key: const ValueKey('composer-message-input'),
            controller: messageController,
            focusNode: messageFocus,
            enabled: localReady && !conversationBlocked,
            minLines: 1,
            maxLines: 5,
            maxLength: 4000,
            style: TextStyle(fontSize: 15, height: 22 / 15, color: sovo.text),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: compact
                  ? _compactComposerHint()
                  : _composerHint(context),
              hintMaxLines: 1,
              hintStyle: TextStyle(color: sovo.text2),
              counterText: '',
              filled: true,
              fillColor: sovo.surface2,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(14, 11, 0, 11),
              suffixIconConstraints: BoxConstraints.tightFor(
                width:
                    SocoTokens.touch *
                    (1 + (showsMedia ? 1 : 0) + (canTranslateDraft ? 1 : 0)),
                height: SocoTokens.touch,
              ),
              suffixIcon: Row(
                children: [
                  if (canTranslateDraft)
                    IconButton(
                      key: const ValueKey('composer-translate-action'),
                      tooltip: tr(context, 'chat.translateDraft'),
                      style: action(sovo.text2),
                      onPressed: disabled ? null : _translateDraft,
                      icon: const AppIcon(LucideIcons.languages),
                    ),
                  IconButton(
                    key: const ValueKey('composer-emoji-action'),
                    tooltip: _emojiTooltip(),
                    style: action(sovo.text2),
                    onPressed: disabled
                        ? null
                        : () => _showComposerMenu(emojiOnly: true),
                    icon: const AppIcon(LucideIcons.smile),
                  ),
                  if (showsMedia)
                    IconButton(
                      key: const ValueKey('composer-quick-media'),
                      tooltip: tr(context, 'ui.attachMedia'),
                      style: action(sovo.text2),
                      onPressed: disabled
                          ? null
                          : () => _pickAttachment(mediaOnly: true),
                      icon: const AppIcon(LucideIcons.image),
                    ),
                ],
              ),
              border: inputBorder,
              enabledBorder: inputBorder,
              focusedBorder: inputBorder,
              disabledBorder: inputBorder,
            ),
          ),
        ),
        if (hasContent)
          IconButton(
            key: const ValueKey('composer-primary-action'),
            tooltip: tr(context, 'chat.composer.send'),
            style: action(Colors.white),
            onPressed: disabled ? null : () => _send(),
            // 40 px disc inside the 44 px touch target.
            icon: Container(
              width: SocoTokens.controlMd,
              height: SocoTokens.controlMd,
              decoration: BoxDecoration(
                color: disabled ? sovo.text2 : sovo.primary,
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: AppIcon(LucideIcons.sendHorizontal, color: Colors.white),
              ),
            ),
          )
        else
          IconButton(
            key: const ValueKey('composer-voice-action'),
            tooltip: _voiceTooltip(),
            style: action(sovo.accent),
            onPressed: disabled ? null : _recordVoice,
            icon: const AppIcon(LucideIcons.mic, size: SocoTokens.iconLg),
          ),
      ],
    );
  }
}
