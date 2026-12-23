import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';

import 'api.dart';
import 'call_surface.dart';
import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sovo_card.dart';
import 'localization.dart';
import 'theme.dart';
import 'widgets.dart';

/// UP-07/PL-02: opens one conversation's call history as a full page with
/// the Sovo page header, from chat information or a contact profile.
Future<void> openConversationCallHistory(
  BuildContext context, {
  required Api api,
  required Json conversation,
}) async {
  final conversationId = (conversation['id'] as num?)?.toInt();
  if (conversationId == null) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (routeContext) => Scaffold(
        backgroundColor: routeContext.sovo.bg,
        body: SafeArea(
          bottom: false,
          child: CallHistoryScreen(
            api: api,
            conversationId: conversationId,
            conversationTitle: conversation['name']?.toString(),
            onBack: () => Navigator.of(routeContext).pop(),
            onStartCall: () {
              Navigator.of(routeContext).pop();
              if (!context.mounted) return;
              showCallSurface(
                context,
                api: api,
                conversation: conversation,
                video: false,
              );
            },
            onStartVideoCall: () {
              Navigator.of(routeContext).pop();
              if (!context.mounted) return;
              showCallSurface(
                context,
                api: api,
                conversation: conversation,
                video: true,
              );
            },
            onOpenConversation: (_) => Navigator.of(routeContext).pop(),
          ),
        ),
      ),
    ),
  );
}

/// Call history lives in Contacts, as it does in the mobile PWA.
class CallHistoryScreen extends ConsumerStatefulWidget {
  const CallHistoryScreen({
    super.key,
    required this.api,
    required this.onOpenConversation,
    this.query = '',
    this.onOpenContacts,
    this.onSearchScopeChanged,
    this.conversationId,
    this.conversationTitle,
    this.onBack,
    this.onStartCall,
    this.onStartVideoCall,
  });

  /// UP-07: the scoped view draws its own Sovo page header with this name.
  final String? conversationTitle;
  final VoidCallback? onBack;

  /// Scoped history offers to start a new call.
  final VoidCallback? onStartCall;
  final VoidCallback? onStartVideoCall;

  /// MSG-012: when set, only calls of this conversation are listed, so the
  /// same history opens from a chat's information panel.
  final int? conversationId;
  final Api api;
  final ValueChanged<Json> onOpenConversation;
  final String query;
  final VoidCallback? onOpenContacts;
  final VoidCallback? onSearchScopeChanged;

  @override
  ConsumerState<CallHistoryScreen> createState() => _CallHistoryScreenState();
}

class _CallHistoryScreenState extends ConsumerState<CallHistoryScreen> {
  List<Json> calls = [];
  List<Json> conversations = [];
  String filter = 'all';
  String error = '';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      // A room-list failure must not hide an otherwise available call history.
      ref.invalidate(callHistoryProvider);
      final history = await ref.read(callHistoryProvider.future);
      List<Json> rooms = conversations;
      try {
        rooms = objects(
          await widget.api.request('GET', '/api/conversations?limit=100'),
        );
      } catch (_) {
        // Entries remain available, even without matching room metadata.
      }
      if (!mounted) return;
      setState(() {
        calls = history.map((call) => call.toJson()).toList();
        conversations = rooms;
        loading = false;
        error = '';
      });
    } catch (cause) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = cause.toString();
      });
    }
  }

  Json? _room(Json call) {
    final id = call['conversationId'];
    for (final room in conversations) {
      if (room['id'] == id) return room;
    }
    return null;
  }

  bool _missed(Json call) =>
      call['createdBy'] != widget.api.user['id'] &&
      call['joined'] != true &&
      call['declined'] != true;

  bool _outgoing(Json call) => call['createdBy'] == widget.api.user['id'];

  String _status(Json call) {
    if (_missed(call)) return 'Gọi nhỡ';
    if (call['declined'] == true) return 'Đã từ chối';
    if (call['joined'] == true && call['startedAt'] != null) {
      return _outgoing(call) ? 'Đã gọi' : 'Đã nhận';
    }
    return 'Không kết nối';
  }

  String _duration(Json call) {
    if (call['joined'] != true || call['status'] != 'ended') return '00:00';
    final start = DateTime.tryParse(call['startedAt']?.toString() ?? '');
    final end = DateTime.tryParse(call['endedAt']?.toString() ?? '');
    if (start == null || end == null || end.isBefore(start)) return '00:00';
    final elapsed = end.difference(start);
    final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _callName(Json call) {
    final room = _room(call);
    if (room != null) return room['name']?.toString() ?? 'Cuộc gọi';
    return call['isGroup'] == true ? 'Cuộc gọi nhóm' : 'Cuộc gọi';
  }

  String _formatDate(Object? date) {
    final value = DateTime.tryParse(date?.toString() ?? '')?.toLocal();
    if (value == null) return date?.toString() ?? '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(value.day)}/${two(value.month)} '
        '${two(value.hour)}:${two(value.minute)}';
  }

  Future<void> _openDetails(Json call) async {
    final room = _room(call);
    final blocked =
        room?['blockedByMe'] == true || room?['blockedByOther'] == true;
    final missed = _missed(call);
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: const Color(0x8A0D1A36),
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final dark = theme.brightness == Brightness.dark;
        final colors = theme.colorScheme;
        final ink = dark ? colors.onSurface : socoNavy;
        final muted = dark ? colors.onSurfaceVariant : const Color(0xFF8A9CB8);
        String t(String key) => tr(dialogContext, 'calls.detail.$key');
        Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
        );
        Widget action(
          String key,
          String tooltip,
          IconData icon,
          VoidCallback? onPressed, {
          bool chat = false,
        }) => IconButton(
          key: ValueKey(key),
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: chat
                ? (dark ? colors.surfaceContainer : const Color(0xFFEDF1FF))
                : (dark ? colors.primary : const Color(0xFF2963F0)),
            foregroundColor: chat
                ? (dark ? colors.secondary : const Color(0xFF315FE8))
                : (dark ? colors.onPrimary : Colors.white),
            disabledBackgroundColor: dark
                ? colors.surfaceContainer
                : const Color(0xFFE7EBF3),
            disabledForegroundColor: dark ? colors.onSurfaceVariant : null,
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            maximumSize: const Size.square(44),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: Icon(icon, size: 19),
        );
        void callAgain(bool video) {
          if (room == null || blocked) return;
          Navigator.pop(dialogContext);
          showCallSurface(
            context,
            api: widget.api,
            conversation: room,
            video: video,
          );
        }

        return Dialog(
          backgroundColor: dark ? colors.surface : Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            key: const ValueKey('call-details-dialog'),
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              key: const ValueKey('call-details-scroll'),
              padding: const EdgeInsets.fromLTRB(13, 12, 13, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('title'),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('call-details-close'),
                        tooltip: t('close'),
                        onPressed: () => Navigator.pop(dialogContext),
                        style: IconButton.styleFrom(
                          backgroundColor: dark
                              ? colors.surfaceContainer
                              : const Color(0xFFF0F3FC),
                          foregroundColor: dark
                              ? colors.onSurfaceVariant
                              : const Color(0xFF455A7C),
                          fixedSize: const Size.square(44),
                          minimumSize: const Size.square(44),
                          maximumSize: const Size.square(44),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  UserAvatar(
                    name: _callName(call),
                    username: room?['otherUsername']?.toString(),
                    group: call['isGroup'] == true,
                    size: 62,
                    fetchProfileImage: !widget.api.isDemo,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _callName(call),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${call['mediaType'] == 'video' ? 'Video' : 'Gọi thoại'} · ${_status(call)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: missed
                          ? (dark ? colors.error : const Color(0xFFED4E69))
                          : (dark ? colors.tertiary : const Color(0xFF00A884)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('call-details-facts'),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: dark
                          ? colors.surfaceContainer
                          : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        detail(t('started'), _formatDate(call['createdAt'])),
                        detail(t('duration'), _duration(call)),
                        detail(
                          t('participants'),
                          t('joined').replaceFirst(
                            '{count}',
                            '${call['participantCount'] ?? 0}',
                          ),
                        ),
                        detail(
                          t('type'),
                          t(call['isGroup'] == true ? 'group' : 'direct'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),
                  if (room != null)
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        action(
                          'call-details-audio',
                          t('audio'),
                          Icons.call_outlined,
                          blocked ? null : () => callAgain(false),
                        ),
                        action(
                          'call-details-video',
                          t('video'),
                          Icons.videocam_outlined,
                          blocked ? null : () => callAgain(true),
                        ),
                        action(
                          'call-details-chat',
                          t('chat'),
                          Icons.chat_bubble_outline_rounded,
                          () {
                            Navigator.pop(dialogContext);
                            widget.onOpenConversation(room);
                          },
                          chat: true,
                        ),
                      ],
                    )
                  else
                    Text(
                      t('missingRoom'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: dark
                            ? colors.onSurfaceVariant
                            : const Color(0xFF8897B3),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  ColorScheme get _scheme => Theme.of(context).colorScheme;

  Color _callTone(Color light, Color oled) =>
      Theme.of(context).brightness == Brightness.dark ? oled : light;

  Widget _statCard({
    required String count,
    required String label,
    bool danger = false,
    bool teal = false,
  }) => Container(
    constraints: const BoxConstraints(minHeight: 75),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
    decoration: BoxDecoration(
      color: _callTone(Colors.white, _scheme.surface),
      border: Border.all(color: _callTone(socoLine, _scheme.outlineVariant)),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          count,
          style: TextStyle(
            fontSize: 19,
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: danger
                ? _callTone(const Color(0xFFE0525D), _scheme.error)
                : teal
                ? _callTone(const Color(0xFF0EAE94), _scheme.tertiary)
                : _callTone(socoBlue, _scheme.secondary),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            height: 1.2,
            color: _callTone(socoMuted, _scheme.onSurfaceVariant),
          ),
        ),
      ],
    ),
  );

  Widget _scopedView() {
    final scoped = calls
        .where(
          (call) =>
              (call['conversationId'] as num?)?.toInt() ==
              widget.conversationId,
        )
        .toList();
    final missed = scoped.where(_missed).length;
    final visible = filter == 'missed'
        ? scoped.where(_missed).toList()
        : scoped;
    visible.sort(
      (a, b) => (b['createdAt']?.toString() ?? '').compareTo(
        a['createdAt']?.toString() ?? '',
      ),
    );
    final name = widget.conversationTitle?.trim() ?? '';
    final start = widget.onStartCall;
    final video = widget.onStartVideoCall;
    return ColoredBox(
      key: const ValueKey('call-history-canvas'),
      color: context.sovo.bg,
      child: Column(
        children: [
          SkyAppBar(
            key: const ValueKey('call-history-scope-header'),
            title: tr(context, 'chat.callHistory'),
            subtitle: name.isEmpty
                ? ''
                : tr(
                    context,
                    'calls.history.inConversation',
                  ).replaceAll('{name}', name),
            backKey: const ValueKey('call-history-scope-back'),
            onBack: widget.onBack,
          ),
          if (scoped.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space4,
              ),
              child: SovoSegmented<String>(
                items: {
                  'all': tr(context, 'calls.history.filterAll'),
                  'missed': tr(
                    context,
                    'calls.history.filterMissed',
                  ).replaceAll('{count}', '$missed'),
                },
                value: filter,
                onChanged: (value) => setState(() => filter = value),
                itemKey: (value) =>
                    ValueKey('call-history-scope-filter-$value'),
              ),
            ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      children: [
                        if (error.isNotEmpty)
                          EmptyState(
                            icon: LucideIcons.phoneOff,
                            title: tr(context, 'callHistory.loadFailed'),
                            description: error,
                            action: FilledButton(
                              onPressed: _refresh,
                              child: Text(tr(context, 'common.retry')),
                            ),
                          )
                        else if (scoped.isEmpty)
                          _scopedEmpty(name)
                        else if (visible.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(SocoTokens.space6),
                            child: Text(
                              tr(context, 'callHistory.noMissed'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: context.sovo.text2),
                            ),
                          )
                        else
                          SovoCard(
                            child: Column(
                              children: [
                                for (final call in visible) _scopedRow(call),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          if (scoped.isNotEmpty && start != null)
            SovoBottomBar(
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('call-history-scope-voice'),
                      onPressed: start,
                      icon: const AppIcon(
                        LucideIcons.phone,
                        size: SocoTokens.iconSm,
                      ),
                      label: Text(tr(context, 'callHistory.voice')),
                    ),
                  ),
                  if (video != null) ...[
                    const SizedBox(width: SocoTokens.space2),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('call-history-scope-video'),
                        style: FilledButton.styleFrom(
                          backgroundColor: context.sovo.primarySoft,
                          foregroundColor: context.sovo.onPrimarySoft,
                        ),
                        onPressed: video,
                        icon: const AppIcon(
                          LucideIcons.video,
                          size: SocoTokens.iconSm,
                        ),
                        label: Text(tr(context, 'callHistory.video')),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _scopedRow(Json call) {
    final missed = _missed(call);
    final video = call['mediaType'] == 'video';
    final duration = _duration(call);
    return ListTile(
      key: ValueKey('call-history-row-${call['id']}'),
      minTileHeight: 64,
      onTap: () => _openDetails(call),
      leading: SovoIconTile(
        missed
            ? LucideIcons.phoneMissed
            : video
            ? LucideIcons.video
            : _outgoing(call)
            ? LucideIcons.phoneOutgoing
            : LucideIcons.phoneIncoming,
        color: missed
            ? const Color(0xFFBE123C)
            : video
            ? const Color(0xFF2563EB)
            : const Color(0xFF0F766E),
      ),
      title: Text(
        tr(
          context,
          missed
              ? 'callHistory.missed'
              : video
              ? 'callHistory.video'
              : 'callHistory.voice',
        ),
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: missed ? _scheme.error : context.sovo.text,
        ),
      ),
      subtitle: missed || duration == '00:00' ? null : Text(duration),
      trailing: Text(
        displayTime(call['createdAt']),
        style: TextStyle(
          fontSize: SocoTokens.caption,
          color: context.sovo.text2,
        ),
      ),
    );
  }

  Widget _scopedEmpty(String name) => Column(
    key: const ValueKey('call-history-scope-empty'),
    children: [
      const SizedBox(height: SocoTokens.space8),
      Container(
        width: 72,
        height: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.sovo.primarySoft,
          shape: BoxShape.circle,
        ),
        child: AppIcon(
          LucideIcons.phone,
          size: SocoTokens.iconLg,
          color: context.sovo.accent,
        ),
      ),
      const SizedBox(height: SocoTokens.space4),
      Text(
        tr(context, 'callHistory.empty'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: SocoTokens.page,
          fontWeight: FontWeight.w700,
          color: context.sovo.text,
        ),
      ),
      const SizedBox(height: SocoTokens.space2),
      Text(
        name.isEmpty
            ? tr(context, 'calls.history.emptyConversation')
            : tr(context, 'calls.history.emptyWith').replaceAll('{name}', name),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: SocoTokens.label, color: context.sovo.text2),
      ),
      if (widget.onStartCall case final start?) ...[
        const SizedBox(height: SocoTokens.space4),
        FilledButton.icon(
          key: const ValueKey('call-history-scope-call'),
          onPressed: start,
          icon: const AppIcon(LucideIcons.phone, size: SocoTokens.iconSm),
          label: Text(tr(context, 'calls.history.callNow')),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (widget.conversationId != null) return _scopedView();
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && calls.isEmpty) {
      return EmptyState(
        icon: Icons.phone_disabled_outlined,
        title: 'Không tải được lịch sử cuộc gọi',
        description: error,
        action: FilledButton(onPressed: _refresh, child: const Text('Thử lại')),
      );
    }
    final query = widget.query.toLowerCase().trim();
    final visible = calls.where((call) {
      final matches =
          query.isEmpty || _callName(call).toLowerCase().contains(query);
      if (!matches) return false;
      return switch (filter) {
        'missed' => _missed(call),
        'outgoing' => _outgoing(call),
        'group' => call['isGroup'] == true,
        _ => true,
      };
    }).toList();
    visible.sort(
      (a, b) => (b['createdAt']?.toString() ?? '').compareTo(
        a['createdAt']?.toString() ?? '',
      ),
    );
    final now = DateTime.now();
    final monthCount = calls.where((call) {
      final created = DateTime.tryParse(
        call['createdAt']?.toString() ?? '',
      )?.toLocal();
      return created != null &&
          created.year == now.year &&
          created.month == now.month;
    }).length;
    final missedCount = calls.where(_missed).length;

    return ColoredBox(
      key: const ValueKey('call-history-canvas'),
      color: _callTone(socoCanvas, Theme.of(context).scaffoldBackgroundColor),
      child: Column(
        children: [
          Padding(
            key: const ValueKey('calls-statistics'),
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: _statCard(
                    count: '$monthCount',
                    label: 'Cuộc gọi tháng này',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _statCard(
                    count: '$missedCount',
                    label: 'Cuộc gọi nhỡ',
                    danger: true,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _statCard(
                    count: calls.isEmpty ? '00:00' : _duration(calls.first),
                    label: 'Thời lượng cuộc gọi gần nhất',
                    teal: true,
                  ),
                ),
              ],
            ),
          ),
          Container(
            key: const ValueKey('call-history-filters'),
            color: _callTone(Colors.white, _scheme.surface),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in const [
                    ('all', 'Tất cả'),
                    ('missed', 'Gọi nhỡ'),
                    ('outgoing', 'Gọi đi'),
                    ('group', 'Nhóm'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        label: Text(
                          item.$2,
                          style: const TextStyle(fontSize: 11),
                        ),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                        selected: filter == item.$1,
                        showCheckmark: false,
                        selectedColor: _callTone(
                          const Color(0xFFEBF0FF),
                          _scheme.surfaceContainer,
                        ),
                        backgroundColor: _callTone(
                          const Color(0xFFF4F6FA),
                          _scheme.surface,
                        ),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        labelStyle: TextStyle(
                          color: filter == item.$1
                              ? _callTone(socoBlue, _scheme.secondary)
                              : _callTone(socoMuted, _scheme.onSurfaceVariant),
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) {
                          if (filter == item.$1) return;
                          widget.onSearchScopeChanged?.call();
                          setState(() => filter = item.$1);
                        },
                      ),
                    ),
                  IconButton(
                    tooltip: 'Làm mới lịch sử cuộc gọi',
                    onPressed: loading ? null : _refresh,
                    style: IconButton.styleFrom(
                      backgroundColor: _callTone(
                        const Color(0xFFEDF3FF),
                        _scheme.surfaceContainer,
                      ),
                      foregroundColor: _callTone(socoBlue, _scheme.secondary),
                      fixedSize: const Size.square(44),
                      minimumSize: const Size.square(44),
                      maximumSize: const Size.square(44),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: visible.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 40),
                        EmptyState(
                          icon: Icons.call_outlined,
                          title: query.isNotEmpty || filter != 'all'
                              ? 'Không có kết quả phù hợp'
                              : 'Chưa có cuộc gọi',
                          description:
                              'Lịch sử cuộc gọi từ máy chủ sẽ xuất hiện tại đây.',
                          action: widget.onOpenContacts == null
                              ? null
                              : TextButton(
                                  onPressed: widget.onOpenContacts,
                                  child: const Text('Mở danh bạ'),
                                ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      itemCount: visible.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                            child: Text(
                              'Cuộc gọi gần đây',
                              style: TextStyle(
                                fontSize: 16,
                                color: _callTone(socoNavy, _scheme.onSurface),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          );
                        }
                        final call = visible[index - 1];
                        final missed = _missed(call);
                        return Card(
                          margin: EdgeInsets.zero,
                          elevation: 0,
                          color: _callTone(Colors.white, _scheme.surface),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 64),
                            child: ListTile(
                              dense: true,
                              minTileHeight: 64,
                              minVerticalPadding: 6,
                              minLeadingWidth: 42,
                              horizontalTitleGap: 10,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              visualDensity: VisualDensity.standard,
                              key: ValueKey('call-history-row-${call['id']}'),
                              onTap: () => _openDetails(call),
                              leading: UserAvatar(
                                name: _callName(call),
                                username: _room(
                                  call,
                                )?['otherUsername']?.toString(),
                                group: call['isGroup'] == true,
                                size: 42,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                              title: Text(
                                _callName(call),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: missed
                                      ? _callTone(
                                          const Color(0xFFE0525D),
                                          _scheme.error,
                                        )
                                      : _callTone(socoNavy, _scheme.onSurface),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Row(
                                children: [
                                  Icon(
                                    _outgoing(call)
                                        ? Icons.call_made_rounded
                                        : missed
                                        ? Icons.call_missed_rounded
                                        : Icons.call_received_rounded,
                                    size: 15,
                                    color: missed
                                        ? _callTone(
                                            const Color(0xFFE0525D),
                                            _scheme.error,
                                          )
                                        : _callTone(
                                            socoMuted,
                                            _scheme.onSurfaceVariant,
                                          ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      '${call['isGroup'] == true ? 'Nhóm · ' : ''}${call['mediaType'] == 'video' ? 'Video' : 'Thoại'} · ${_status(call)} · ${_duration(call)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              trailing: Flex(
                                direction:
                                    MediaQuery.textScalerOf(
                                          context,
                                        ).scale(11) >=
                                        18
                                    ? Axis.horizontal
                                    : Axis.vertical,
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    call['mediaType'] == 'video'
                                        ? Icons.videocam_outlined
                                        : Icons.call_outlined,
                                    color: _callTone(
                                      socoBlue,
                                      _scheme.secondary,
                                    ),
                                    size: 21,
                                  ),
                                  const SizedBox(width: 3, height: 3),
                                  Text(
                                    displayTime(call['createdAt']),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _callTone(
                                        socoMuted,
                                        _scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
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
}
