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
import 'features/chat/data/conversation_settings_repository.dart';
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

part 'features/chat/presentation/chat_screen/chat_screen_sync.dart';
part 'features/chat/presentation/chat_screen/chat_screen_loading.dart';
part 'features/chat/presentation/chat_screen/chat_screen_room.dart';
part 'features/chat/presentation/chat_screen/chat_screen_send.dart';
part 'features/chat/presentation/chat_screen/chat_screen_message_edits.dart';
part 'features/chat/presentation/chat_screen/chat_screen_inbox_actions.dart';
part 'features/chat/presentation/chat_screen/chat_screen_channels.dart';
part 'features/chat/presentation/chat_screen/chat_screen_inbox_rail.dart';
part 'features/chat/presentation/chat_screen/chat_screen_inbox_list.dart';
part 'features/chat/presentation/chat_screen/chat_screen_conversation.dart';
part 'features/chat/presentation/chat_screen/chat_screen_timeline.dart';
part 'features/chat/presentation/chat_screen/chat_screen_top_bar.dart';
part 'features/chat/presentation/chat_screen/chat_screen_bubble.dart';
part 'features/chat/presentation/chat_screen/chat_screen_composer.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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

  late ChatLocalState localChat;
  bool localReady = false;
  StreamSubscription<Json?>? outboxChanges;
  Timer? draftTimer, retryTimer, reconcileTimer;
  bool reconciling = false;
  final pendingEvents = <Json>[];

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

  List<Json> pendingAttachments = [];
  String? _dismissedStickerDraft;
  List<StickerPack> _stickerPacks = defaultStickerPacks;
  List<Json> channels = [];
  final channelWarm = <String, ({DateTime at, List<Json> rows})>{};
  final channelRequests = <String, Future<List<Json>>>{};
  int channelCacheRevision = 0;

  Json? generalChannel;
  List<Json> pinnedMessages = [];
  final _pinAnimationStarts = <num, DateTime>{};

  /// When the user added a reaction, keyed `messageId:emoji`.
  final _reactionBursts = <String, DateTime>{};

  ({Object? roomId, int epoch, num id, bool desired})? _pendingMessagePin;
  Object? _pinsLoadedRoom;
  int _pinsReadRevision = 0;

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

  int railNavigationGeneration = 0;
  int selectedChannelId = 0;
  bool channelsLoading = false;
  ChatListFilter roomFilter = ChatListFilter.all;
  Json? replyingTo;
  Object? _timeShownKey;
  final _reloadedReaders = <(Object?, Object)>{};
  bool loading = true;
  bool uploading = false;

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

  bool railExpandedTarget = true;

  Json? _pendingGroupSwitch;
  int _groupSwitchRevision = 0;

  final _pendingReactions = <String, List<Json>>{};

  /// The reaction the viewer wants on each message while requests run,
  /// keyed like [_pendingReactions]; null means "no reaction".
  final _reactionTargets = <String, String?>{};
  final _reactionsInFlight = <String>{};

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
}

const unreadCenterKey = ValueKey('unread-timeline-center');

/// What a conversation uses: its own setting, else the account's.
(String, bool) _effectiveTranslation(
  Json? room,
  String accountTarget,
  bool accountAuto,
) => switch (room?['mode']) {
  'on' => (room!['targetLanguage']?.toString() ?? accountTarget, true),
  'off' => (accountTarget, false),
  _ => (accountTarget, accountAuto),
};

const _railCurve = Cubic(.22, 1, .36, 1);

final _translationLetters = RegExp(r'\p{L}', unicode: true);

const _defaultWallpaper = Color(0xFFF4F6FC);

const _wallpapers = <String, Color>{
  'default': _defaultWallpaper,
  'blue': Color(0xFFDCECFF),
  'green': Color(0xFFDCEEE2),
  'rose': Color(0xFFF9E3EB),
  'sand': Color(0xFFF7ECDA),
};

/// Messages made of emoji alone are shown large, without a bubble.
final _emojiOnlyText = RegExp(
  r'^(?!.*[©®™](?!\uFE0F))(?=.*[\p{Extended_Pictographic}\u{1F1E6}-\u{1F1FF}])[\p{Extended_Pictographic}\p{Emoji_Modifier}\u{1F1E6}-\u{1F1FF}\u{E0020}-\u{E007F}\u{200D}\u{FE0F}\s]+$',
  unicode: true,
);

const _darkWallpapers = <String, Color>{
  'blue': Color(0xFF0E1C33),
  'green': Color(0xFF0F2219),
  'rose': Color(0xFF24141C),
  'sand': Color(0xFF231C12),
};
