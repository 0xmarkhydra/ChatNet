import 'dart:async';

import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/sovo_hues.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../language_picker.dart';
import '../../../localization.dart';
import '../../../presentation/conversation_avatar.dart';
import '../../../widgets.dart';
import '../data/chat_records.dart';
import 'group_admin_screens.dart';
import 'group_invites_screen.dart';
import 'group_nicknames_screen.dart';
import 'widgets/report_sheet.dart';

enum ChatInfoAction {
  viewProfile,
  call,
  video,
  search,
  translation,
  callHistory,
  shared,
  editPhoto,
  notifications,
  manageGroup,
  leaveGroup,
  pinnedMessages,
  nickname,
  commonGroups,
  groupBoard,
  wallpaper,
  topics,
  clearHistory,
  folder,
  archive,
  renameChannel,
  editChannelTopic,
  channelNotifications,
  deleteChannel,
}

/// Round glass shortcut button shown on the header scene of the info panels.
class ChatInfoShortcut extends StatelessWidget {
  const ChatInfoShortcut({
    super.key,
    required this.action,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final ChatInfoAction action;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      key: ValueKey('chat-info-shortcut-${action.name}'),
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: SocoTokens.touch,
            height: SocoTokens.touch,
            decoration: BoxDecoration(
              color: SkyColors.glass,
              shape: BoxShape.circle,
              border: Border.all(color: SkyColors.glassLine),
            ),
            child: Center(
              child: AppIcon(
                icon,
                size: SocoTokens.iconMd,
                color: SkyColors.ink,
              ),
            ),
          ),
          const SizedBox(height: SocoTokens.space1),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w600,
              color: SkyColors.ink,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Group settings panel shown when a group (not one of its channels) opens its
/// information overlay.
class GroupSettingsPanel extends StatefulWidget {
  const GroupSettingsPanel({
    super.key,
    required this.api,
    required this.conversation,
    required this.isDemo,
    this.canEditPhoto = false,
    this.canManage = false,
    this.isOwner = false,
    this.pinnedCount = 0,
    required this.onChoose,
    required this.onClose,
  });

  final Api api;
  final Json conversation;
  final bool isDemo;
  final bool canEditPhoto;
  final bool canManage;
  final bool isOwner;
  final int pinnedCount;
  final ValueChanged<ChatInfoAction> onChoose;
  final VoidCallback onClose;

  @override
  State<GroupSettingsPanel> createState() => _GroupSettingsPanelState();
}

class _GroupSettingsPanelState extends State<GroupSettingsPanel> {
  static const _settingKeys = [
    'requireApproval',
    'adminCanInvite',
    'adminCanApprove',
    'adminCanEditInfo',
  ];

  /// Scroll offset where the group name has gone under the compact bar.
  static const _compactOffset = 120.0;

  final _scroll = ScrollController();
  bool _compact = false;
  List<Json>? _members;
  int _openPolls = 0;
  int _topicCount = 0;
  Json? _translation;
  int _pendingRequests = 0;
  int? _sharedCount;
  Map<String, bool>? _settings;
  bool _savingSettings = false;
  String? _e2eeMode;
  late bool _muted = widget.conversation['muted'] == true;

  int? get _roomId => (widget.conversation['id'] as num?)?.toInt();
  String get _groupName =>
      widget.conversation['name']?.toString() ??
      tr(context, 'callUi.conversation');

  int get _memberCount =>
      _members?.length ??
      (widget.conversation['memberCount'] as num?)?.toInt() ??
      0;

  int get _activeCount =>
      _members?.where((member) => member['online'] == true).length ?? 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final compact = _scroll.offset > _compactOffset;
      if (compact != _compact) setState(() => _compact = compact);
    });
    unawaited(_loadMembers());
    if (widget.canManage) {
      unawaited(_loadJoinRequests());
      unawaited(_loadSettings());
    }
    unawaited(_loadSharedStats());
    unawaited(_loadE2eeStatus());
    unawaited(_loadOpenPolls());
    unawaited(_loadTopicCount());
    unawaited(_loadTranslation());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Map<String, bool> _readSettings(Object? value) {
    final data = object(value);
    return {for (final key in _settingKeys) key: data[key] == true};
  }

  Future<void> _loadMembers() async {
    final id = _roomId;
    if (id == null) return;
    try {
      final data = await ChatRecords(widget.api).members(id);
      if (mounted) setState(() => _members = data);
    } catch (_) {
      // Keep conversation memberCount and omit active count.
    }
  }

  Future<void> _loadJoinRequests() async {
    final id = _roomId;
    if (id == null || !widget.canManage) return;
    try {
      final data = objects(
        await widget.api.request('GET', '/api/conversations/$id/join-requests'),
      );
      if (mounted) setState(() => _pendingRequests = data.length);
    } catch (_) {
      if (mounted) setState(() => _pendingRequests = 0);
    }
  }

  Future<void> _loadSharedStats() async {
    final id = _roomId;
    if (id == null) return;
    try {
      final stats = await ChatRecords(widget.api).sharedStats(id, 0);
      final total = stats['total'];
      final count = total is Map ? (total['count'] as num?)?.toInt() : null;
      if (mounted && count != null) setState(() => _sharedCount = count);
    } catch (_) {
      // Leave the shared count hidden.
    }
  }

  Future<void> _loadOpenPolls() async {
    final id = _roomId;
    if (id == null) return;
    try {
      final data = object(
        await widget.api.request('GET', '/api/conversations/$id/activities'),
      );
      final open = objects(
        data['activities'],
      ).where((item) => item['kind'] == 'poll' && item['closed'] != true);
      if (mounted) setState(() => _openPolls = open.length);
    } catch (_) {
      // Leave the poll count hidden.
    }
  }

  Future<void> _loadTopicCount() async {
    final id = _roomId;
    if (id == null) return;
    try {
      final rows = objects(
        await widget.api.request('GET', '/api/conversations/$id/channels'),
      );
      // Row 0 is the general chat, not a topic.
      final count = rows
          .where((item) => (item['id'] as num?)?.toInt() != 0)
          .length;
      if (mounted) setState(() => _topicCount = count);
    } catch (_) {
      // Leave the topic count hidden.
    }
  }

  Future<void> _loadTranslation() async {
    final id = _roomId;
    if (id == null) return;
    try {
      final data = await ChatRecords(widget.api).translation(id);
      if (mounted) setState(() => _translation = data);
    } catch (_) {
      // Leave the translation value hidden.
    }
  }

  Future<void> _loadSettings() async {
    final id = _roomId;
    if (id == null || !widget.canManage) return;
    try {
      final data = _readSettings(
        await widget.api.request(
          'GET',
          '/api/conversations/$id/group-settings',
        ),
      );
      if (mounted) setState(() => _settings = data);
    } catch (_) {
      // Keep the requireApproval row hidden until settings load.
    }
  }

  Future<void> _loadE2eeStatus() async {
    final id = _roomId;
    if (id == null) return;
    try {
      final data = object(
        await widget.api.request('GET', '/api/conversations/$id/e2ee/status'),
      );
      final mode = data['mode']?.toString();
      if (mounted) {
        setState(
          () => _e2eeMode = mode == 'legacy' || mode == 'e2ee' ? mode : null,
        );
      }
    } catch (_) {
      // Hide the encryption row whenever status cannot be confirmed.
    }
  }

  Future<void> _reloadMuted() async {
    try {
      final data = object(
        await widget.api.request(
          'GET',
          '/api/conversations/$_roomId/notification-settings',
        ),
      );
      if (mounted) {
        setState(() => _muted = data['messageNotifications'] != true);
      }
    } catch (_) {
      // Keep the last known value.
    }
  }

  Future<void> _setRequireApproval(bool value) async {
    final id = _roomId;
    final before = _settings;
    if (id == null || before == null || _savingSettings || !widget.isOwner) {
      return;
    }
    final next = {...before, 'requireApproval': value};
    setState(() {
      _savingSettings = true;
      _settings = next;
    });
    try {
      // The server replaces every field, so always send all four.
      final saved = _readSettings(
        await widget.api.request(
          'PATCH',
          '/api/conversations/$id/group-settings',
          next,
        ),
      );
      if (mounted) setState(() => _settings = saved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _settings = before);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'groupAdmin.saveFailed'))),
      );
    } finally {
      if (mounted) setState(() => _savingSettings = false);
    }
  }

  Future<void> _open(Widget screen) => Navigator.of(
    context,
  ).push<void>(MaterialPageRoute<void>(builder: (_) => screen));

  Future<void> _report() async {
    final id = _roomId;
    if (id == null) return;
    final sent = await showReportSheet(
      context,
      title: tr(context, 'chatx.reportGroup'),
      send: (reason, details) =>
          ChatRecords(widget.api).reportGroup(id, reason, details),
    );
    if (!sent || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr(context, 'friend.reportSent'))));
  }

  String _wallpaperLabel(BuildContext context) {
    final raw = widget.conversation['wallpaper']?.toString().trim() ?? '';
    final key = 'chat.wallpaper.${raw.isEmpty ? 'default' : raw}';
    final label = tr(context, key);
    return label == key ? '' : label;
  }

  String _translationLabel(BuildContext context) {
    final mode = _translation?['mode'];
    final target = _translation?['targetLanguage']?.toString() ?? '';
    if (mode == 'on' && target.isNotEmpty) return languageName(target);
    return mode is String ? tr(context, 'chatx.translate.$mode') : '';
  }

  /// The design shows the group photo as a circle on this screen only.
  Widget _avatar() {
    final room = widget.conversation;
    final photo = room['avatarUrl']?.toString() ?? '';
    final members = room['avatarMembers'];
    if (photo.isEmpty && members is List && members.isNotEmpty) {
      return ConversationAvatarView(
        room: room,
        showStoryRing: false,
        size: 76,
        fetchProfileImage: !widget.isDemo,
      );
    }
    return UserAvatar(
      name: _groupName,
      group: true,
      circular: true,
      imageUrl: photo,
      size: 76,
      fetchProfileImage: false,
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      _list(context),
      if (_compact)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SkyAppBar(
            key: const ValueKey('group-settings-compact-bar'),
            title: tr(context, 'ui.groupSettings'),
            subtitle: _groupName,
            scene: SkyScene.explore,
            backTooltip: tr(context, 'chat.closeConversationInfo'),
            onBack: widget.onClose,
          ),
        ),
    ],
  );

  Widget _list(BuildContext context) {
    final muted = _muted;
    final nicknames =
        _members
            ?.where((member) => '${member['nickname'] ?? ''}'.trim().isNotEmpty)
            .length ??
        0;
    final roomId = _roomId;
    final groupName = _groupName;
    final memberLine = [
      tr(context, 'feedx.members').replaceFirst('{n}', '$_memberCount'),
      if (_members != null && _activeCount > 0)
        tr(
          context,
          'groupSettings.activeCount',
        ).replaceFirst('{n}', '$_activeCount'),
    ].join(' · ');

    final privacyRows = <Widget>[
      if (widget.canManage && _settings != null)
        _GroupSettingsRow(
          key: const ValueKey('group-settings-approve-members'),
          icon: LucideIcons.userCheck,
          title: tr(context, 'groupAdmin.requireApproval'),
          trailing: Switch(
            key: const ValueKey('group-settings-approve-switch'),
            value: _settings!['requireApproval'] ?? false,
            onChanged: widget.isOwner && !_savingSettings
                ? _setRequireApproval
                : null,
          ),
        ),
      if (widget.canManage && roomId != null)
        _GroupSettingsRow(
          key: const ValueKey('group-settings-permissions'),
          icon: LucideIcons.shield,
          title: tr(context, 'groupAdmin.permissions'),
          onTap: () async {
            await _open(
              GroupPermissionsScreen(
                api: widget.api,
                conversationId: roomId,
                groupName: groupName,
                isOwner: widget.isOwner,
              ),
            );
            if (mounted && widget.canManage) unawaited(_loadSettings());
          },
        ),
      if (_e2eeMode != null)
        _GroupSettingsRow(
          key: const ValueKey('group-settings-e2ee'),
          icon: LucideIcons.lock,
          title: tr(context, 'groupSettings.encryption'),
          value: tr(
            context,
            _e2eeMode == 'e2ee' ? 'account.on' : 'groupSettings.off',
          ),
        ),
      if (widget.canManage && roomId != null)
        _GroupSettingsRow(
          key: const ValueKey('group-settings-audit'),
          icon: LucideIcons.scrollText,
          title: tr(context, 'groupAdmin.audit'),
          onTap: () => _open(
            GroupAuditScreen(
              api: widget.api,
              conversationId: roomId,
              groupName: groupName,
            ),
          ),
        ),
    ];

    return ListView(
      controller: _scroll,
      padding: EdgeInsets.only(
        bottom: SocoTokens.space5 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            // The empty part of the wave sits behind the first heading.
            const Positioned.fill(
              bottom: -12,
              child: SkyBackdrop(scene: SkyScene.explore),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                SocoTokens.space1,
                MediaQuery.paddingOf(context).top + SocoTokens.space2,
                SocoTokens.space1,
                SocoTokens.space8,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        key: const ValueKey('chat-info-close'),
                        tooltip: tr(context, 'chat.closeConversationInfo'),
                        style: skyBarButtonStyle,
                        onPressed: widget.onClose,
                        icon: const AppIcon(LucideIcons.chevronLeft),
                      ),
                      Expanded(
                        child: Text(
                          tr(context, 'ui.groupSettings'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SkyColors.ink,
                            fontSize: SocoTokens.section,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: SocoTokens.space1),
                  SizedBox.square(
                    key: const ValueKey('chat-info-avatar'),
                    dimension: 80,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        _avatar(),
                        if (widget.canEditPhoto)
                          Positioned(
                            right: -12,
                            bottom: -12,
                            child: IconButton(
                              style: skyBarButtonStyle,
                              tooltip: tr(context, 'ui.changeGroupPhoto'),
                              onPressed: () =>
                                  widget.onChoose(ChatInfoAction.editPhoto),
                              // 28 px badge inside the 44 px touch target.
                              icon: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: SkyColors.ink,
                                  shape: BoxShape.circle,
                                ),
                                child: SizedBox.square(
                                  dimension: 28,
                                  child: Center(
                                    child: AppIcon(
                                      LucideIcons.camera,
                                      size: SocoTokens.iconSm,
                                      color: SovoHues.blue600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SocoTokens.space4,
                    ),
                    child: Text(
                      groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: SocoTokens.titleSm,
                        fontWeight: FontWeight.w700,
                        color: SkyColors.ink,
                      ),
                    ),
                  ),
                  Text(
                    memberLine,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: SocoTokens.label,
                      color: SkyColors.inkSoft,
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Row(
                      children: [
                        ChatInfoShortcut(
                          action: ChatInfoAction.call,
                          icon: LucideIcons.phone,
                          label: tr(context, 'chat.info.call'),
                          onTap: () => widget.onChoose(ChatInfoAction.call),
                        ),
                        ChatInfoShortcut(
                          action: ChatInfoAction.video,
                          icon: LucideIcons.video,
                          label: tr(context, 'chat.info.video'),
                          onTap: () => widget.onChoose(ChatInfoAction.video),
                        ),
                        ChatInfoShortcut(
                          action: ChatInfoAction.manageGroup,
                          icon: LucideIcons.userPlus,
                          label: tr(context, 'chat.info.add'),
                          onTap: () =>
                              widget.onChoose(ChatInfoAction.manageGroup),
                        ),
                        ChatInfoShortcut(
                          action: ChatInfoAction.notifications,
                          icon: muted ? LucideIcons.bell : LucideIcons.bellOff,
                          label: tr(
                            context,
                            muted ? 'chat.info.unmute' : 'chat.info.mute',
                          ),
                          onTap: () =>
                              widget.onChoose(ChatInfoAction.notifications),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SovoSectionTitle(tr(context, 'groupSettings.customize')),
              SovoCard(
                child: Column(
                  children: [
                    if (widget.canManage)
                      _GroupSettingsRow(
                        key: const ValueKey('group-settings-rename-photo'),
                        icon: LucideIcons.image,
                        title: tr(context, 'groupSettings.renameAndPhoto'),
                        onTap: () =>
                            widget.onChoose(ChatInfoAction.manageGroup),
                      ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-theme'),
                      icon: LucideIcons.palette,
                      title: tr(context, 'groupSettings.theme'),
                      value: _wallpaperLabel(context),
                      onTap: () => widget.onChoose(ChatInfoAction.wallpaper),
                    ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-quick-reaction'),
                      icon: LucideIcons.heart,
                      title: tr(context, 'groupSettings.quickReaction'),
                      value: '❤️',
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(tr(context, 'groupSettings.quickReaction')),
                          content: Text(tr(context, 'groupSettings.quickReactionHint')),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(tr(context, 'common.close')),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (roomId != null)
                      _GroupSettingsRow(
                        key: const ValueKey('group-settings-nicknames'),
                        icon: LucideIcons.atSign,
                        title: tr(context, 'chatx.nicknames'),
                        value: nicknames > 0
                            ? tr(
                                context,
                                'groupSettings.peopleCount',
                              ).replaceFirst('{n}', '$nicknames')
                            : '',
                        onTap: () async {
                          await _open(
                            GroupNicknamesScreen(
                              api: widget.api,
                              conversationId: roomId,
                              groupName: groupName,
                            ),
                          );
                          if (mounted) unawaited(_loadMembers());
                        },
                      ),
                  ],
                ),
              ),
              SovoSectionTitle(tr(context, 'groupSettings.chatInfo')),
              SovoCard(
                child: Column(
                  children: [
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-members'),
                      icon: LucideIcons.users,
                      title: tr(context, 'groupSettings.viewMembers'),
                      value: '$_memberCount',
                      onTap: () => widget.onChoose(ChatInfoAction.manageGroup),
                    ),
                    if (widget.canManage && roomId != null)
                      _GroupSettingsRow(
                        key: const ValueKey('group-settings-invites'),
                        icon: LucideIcons.link,
                        title: tr(context, 'groupSettings.invitesAndRequests'),
                        value: _pendingRequests > 0
                            ? tr(
                                context,
                                'groupSettings.pendingCount',
                              ).replaceFirst('{n}', '$_pendingRequests')
                            : '',
                        onTap: () async {
                          await _open(
                            GroupInvitesScreen(
                              api: widget.api,
                              conversationId: roomId,
                              groupName: groupName,
                            ),
                          );
                          if (mounted && widget.canManage) {
                            unawaited(_loadJoinRequests());
                          }
                        },
                      ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-board'),
                      icon: LucideIcons.chartNoAxesColumn,
                      title: tr(context, 'groupSettings.pollsAndPinnedNotes'),
                      value: _openPolls > 0
                          ? tr(
                              context,
                              'groupSettings.openCount',
                            ).replaceFirst('{n}', '$_openPolls')
                          : '',
                      onTap: () => widget.onChoose(ChatInfoAction.groupBoard),
                    ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-topics'),
                      icon: LucideIcons.hash,
                      title: tr(context, 'groupSettings.topics'),
                      value: _topicCount > 0 ? '$_topicCount' : '',
                      onTap: () => widget.onChoose(ChatInfoAction.topics),
                    ),
                  ],
                ),
              ),
              SovoSectionTitle(tr(context, 'groupSettings.moreActions')),
              SovoCard(
                child: Column(
                  children: [
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-shared'),
                      icon: LucideIcons.images,
                      title: tr(context, 'chat.options.shared'),
                      value: _sharedCount == null
                          ? ''
                          : tr(
                              context,
                              'chatx.itemCount',
                            ).replaceFirst('{n}', '$_sharedCount'),
                      onTap: () => widget.onChoose(ChatInfoAction.shared),
                    ),
                    if (widget.pinnedCount > 0)
                      _GroupSettingsRow(
                        key: const ValueKey('group-settings-pinned'),
                        icon: LucideIcons.pin,
                        title: tr(context, 'chat.pins.title'),
                        value: tr(
                          context,
                          'groupSettings.messageCount',
                        ).replaceFirst('{n}', '${widget.pinnedCount}'),
                        onTap: () =>
                            widget.onChoose(ChatInfoAction.pinnedMessages),
                      ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-search'),
                      icon: LucideIcons.search,
                      title: tr(context, 'groupSettings.searchChat'),
                      onTap: () => widget.onChoose(ChatInfoAction.search),
                    ),
                    if (roomId != null)
                      _GroupSettingsRow(
                        key: const ValueKey('group-settings-notifications'),
                        icon: LucideIcons.bell,
                        title: tr(
                          context,
                          'groupSettings.notificationsAndSound',
                        ),
                        value: tr(
                          context,
                          muted ? 'groupSettings.off' : 'account.on',
                        ),
                        onTap: () async {
                          await _open(
                            GroupNotificationsScreen(
                              api: widget.api,
                              conversationId: roomId,
                              groupName: groupName,
                            ),
                          );
                          if (mounted) unawaited(_reloadMuted());
                        },
                      ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-translation'),
                      icon: LucideIcons.languages,
                      title: tr(context, 'groupSettings.autoTranslateGroup'),
                      value: _translationLabel(context),
                      onTap: () => widget.onChoose(ChatInfoAction.translation),
                    ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-call-history'),
                      icon: LucideIcons.phone,
                      title: tr(context, 'chat.callHistory'),
                      onTap: () => widget.onChoose(ChatInfoAction.callHistory),
                    ),
                  ],
                ),
              ),
              if (privacyRows.isNotEmpty) ...[
                SovoSectionTitle(tr(context, 'groupSettings.privacySupport')),
                SovoCard(child: Column(children: privacyRows)),
              ],
              const SizedBox(height: SocoTokens.space4),
              SovoCard(
                child: Column(
                  children: [
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-archive'),
                      icon: LucideIcons.archive,
                      title: tr(context, 'chatx.archive'),
                      showChevron: false,
                      onTap: () => widget.onChoose(ChatInfoAction.archive),
                    ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-report'),
                      icon: LucideIcons.flag,
                      title: tr(context, 'chatx.reportGroup'),
                      danger: true,
                      showChevron: false,
                      onTap: _report,
                    ),
                    _GroupSettingsRow(
                      key: const ValueKey('group-settings-leave'),
                      icon: LucideIcons.logOut,
                      title: tr(context, 'groupSettings.leaveGroup'),
                      danger: true,
                      showChevron: false,
                      onTap: () => widget.onChoose(ChatInfoAction.leaveGroup),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupSettingsRow extends StatelessWidget {
  const _GroupSettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.value = '',
    this.trailing,
    this.danger = false,
    this.showChevron = true,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final Widget? trailing;
  final bool danger;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final error = Theme.of(context).colorScheme.error;
    final fg = danger ? error : sovo.text;
    final iconColor = danger ? error : sovo.text2;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        // A switch already brings its own 48 px touch height.
        padding: EdgeInsets.symmetric(
          horizontal: SocoTokens.space4,
          vertical: trailing == null ? SocoTokens.space2 : 0,
        ),
        child: Row(
          children: [
            AppIcon(icon, size: SocoTokens.iconMd, color: iconColor),
            const SizedBox(width: SocoTokens.space3),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SocoTokens.body,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            if (value.isNotEmpty)
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: SocoTokens.space2,
                    ),
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        color: sovo.text2,
                      ),
                    ),
                  ),
                ),
              ),
            if (trailing != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: SocoTokens.space2,
                ),
                child: trailing!,
              )
            else if (onTap != null && showChevron)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: SocoTokens.space2,
                ),
                child: AppIcon(
                  LucideIcons.chevronRight,
                  size: SocoTokens.iconSm,
                  color: sovo.text2,
                ),
              ),
          ],
        ),
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}
