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
import 'core/theme/sovo_hues.dart';

part 'features/calls/presentation/call_history_screen/call_history_details.dart';
part 'features/calls/presentation/call_history_screen/call_history_rows.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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
}
