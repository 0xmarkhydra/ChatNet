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
    if (_missed(call)) return tr(context, 'callHistory.missed');
    if (call['declined'] == true) return tr(context, 'callHistory.declined');
    if (call['joined'] == true && call['startedAt'] != null) {
      return tr(
        context,
        _outgoing(call) ? 'callHistory.called' : 'callHistory.received',
      );
    }
    return tr(context, 'callHistory.notConnected');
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
    if (room?['name'] case final name?) return name.toString();
    return tr(
      context,
      call['isGroup'] == true ? 'calls.detail.group' : 'callHistory.unknown',
    );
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
        final muted = dark ? colors.onSurfaceVariant : socoMuted;
        String t(String key) => tr(dialogContext, 'calls.detail.$key');
        Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: SocoTokens.caption, color: muted),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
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
          icon: AppIcon(icon, size: SocoTokens.iconSm),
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
                            fontSize: SocoTokens.subtitle,
                            fontWeight: FontWeight.w700,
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
                        icon: const AppIcon(LucideIcons.x, size: 20),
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
                      fontSize: SocoTokens.subtitle,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${tr(context, call['mediaType'] == 'video' ? 'callHistory.video' : 'callHistory.voice')} · ${_status(call)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: missed
                          ? (dark ? colors.error : SovoTileColors.red)
                          : (dark ? colors.tertiary : SovoTileColors.teal),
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
                          LucideIcons.phone,
                          blocked ? null : () => callAgain(false),
                        ),
                        action(
                          'call-details-video',
                          t('video'),
                          LucideIcons.video,
                          blocked ? null : () => callAgain(true),
                        ),
                        action(
                          'call-details-chat',
                          t('chat'),
                          LucideIcons.messageCircle,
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
                        fontSize: SocoTokens.caption,
                        color: dark ? colors.onSurfaceVariant : socoMuted,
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

  Widget _stat(String count, String key, {Color? color}) => Expanded(
    child: SovoCard(
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space2,
        vertical: SocoTokens.space3,
      ),
      child: Column(
        children: [
          Text(
            count,
            maxLines: 1,
            style: TextStyle(
              fontSize: SocoTokens.page,
              fontWeight: FontWeight.w700,
              color: color ?? context.sovo.text,
            ),
          ),
          Text(
            tr(context, key),
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: context.sovo.text2,
            ),
          ),
        ],
      ),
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
        icon: LucideIcons.phoneOff,
        title: tr(context, 'callHistory.loadFailed'),
        description: error,
        action: FilledButton(
          onPressed: _refresh,
          child: Text(tr(context, 'common.retry')),
        ),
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
      color: context.sovo.bg,
      child: Column(
        children: [
          SingleChildScrollView(
            key: const ValueKey('call-history-filters'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              SocoTokens.space4,
              0,
              SocoTokens.space4,
              SocoTokens.space2,
            ),
            child: Row(
              children: [
                for (final (value, key) in const [
                  ('all', 'callHistory.filterAll'),
                  ('missed', 'callHistory.missed'),
                  ('outgoing', 'callHistory.outgoing'),
                  ('group', 'callHistory.group'),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: SocoTokens.space2,
                    ),
                    child: ChoiceChip(
                      key: ValueKey('call-history-filter-$value'),
                      label: Text(
                        value == 'missed' && missedCount > 0
                            ? '${tr(context, key)} $missedCount'
                            : tr(context, key),
                      ),
                      selected: filter == value,
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      side: BorderSide(
                        color: filter == value
                            ? context.sovo.primary
                            : context.sovo.line,
                      ),
                      selectedColor: context.sovo.primary,
                      backgroundColor: context.sovo.surface,
                      labelStyle: TextStyle(
                        fontSize: SocoTokens.label,
                        fontWeight: FontWeight.w600,
                        color: filter == value
                            ? Colors.white
                            : context.sovo.text,
                      ),
                      onSelected: (_) {
                        if (filter == value) return;
                        widget.onSearchScopeChanged?.call();
                        setState(() => filter = value);
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  SocoTokens.space4,
                  SocoTokens.space1,
                  SocoTokens.space4,
                  SocoTokens.space6,
                ),
                children: [
                  if (visible.isEmpty)
                    EmptyState(
                      icon: LucideIcons.phone,
                      title: tr(
                        context,
                        query.isNotEmpty || filter != 'all'
                            ? 'callHistory.noMatch'
                            : 'callHistory.empty',
                      ),
                      description: tr(context, 'callHistory.emptyHint'),
                      action: widget.onOpenContacts == null
                          ? null
                          : TextButton(
                              onPressed: widget.onOpenContacts,
                              child: Text(
                                tr(context, 'callHistory.openContacts'),
                              ),
                            ),
                    )
                  else
                    SovoCard(
                      child: Column(
                        children: [for (final call in visible) _row(call)],
                      ),
                    ),
                  const SizedBox(height: SocoTokens.space3),
                  IntrinsicHeight(
                    key: const ValueKey('calls-statistics'),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _stat('$monthCount', 'callHistory.monthCount'),
                        const SizedBox(width: SocoTokens.space2),
                        _stat(
                          '$missedCount',
                          'callHistory.missedCount',
                          color: missedCount > 0 ? _scheme.error : null,
                        ),
                        const SizedBox(width: SocoTokens.space2),
                        _stat(
                          calls.isEmpty ? '00:00' : _duration(calls.first),
                          'callHistory.lastDuration',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(Json call) {
    final missed = _missed(call);
    final video = call['mediaType'] == 'video';
    final duration = _duration(call);
    return ListTile(
      key: ValueKey('call-history-row-${call['id']}'),
      minTileHeight: 68,
      contentPadding: const EdgeInsets.symmetric(horizontal: SocoTokens.space3),
      onTap: () => _openDetails(call),
      leading: UserAvatar(
        name: _callName(call),
        username: _room(call)?['otherUsername']?.toString(),
        group: call['isGroup'] == true,
        size: 44,
        circular: true,
        fetchProfileImage: !widget.api.isDemo,
      ),
      title: Text(
        _callName(call),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: missed ? _scheme.error : context.sovo.text,
        ),
      ),
      subtitle: Text(
        [
          tr(context, video ? 'callHistory.video' : 'callHistory.voice'),
          _status(call),
          if (duration != '00:00') duration,
          displayTime(call['createdAt']),
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: SocoTokens.caption,
          color: context.sovo.text2,
        ),
      ),
      trailing: AppIcon(
        video ? LucideIcons.video : LucideIcons.phone,
        size: SocoTokens.iconMd,
        color: context.sovo.accent,
      ),
    );
  }
}
