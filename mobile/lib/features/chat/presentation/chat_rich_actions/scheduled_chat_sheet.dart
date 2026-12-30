part of '../../../../presentation/chat_rich_actions.dart';

Future<void> showScheduledChat(
  BuildContext context, {
  required Api api,
  required int roomId,
  required int channelId,
  required String draft,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _ScheduledChat(
    api: api,
    roomId: roomId,
    channelId: channelId,
    draft: draft,
  ),
);

class _ScheduledChat extends StatefulWidget {
  const _ScheduledChat({
    required this.api,
    required this.roomId,
    required this.channelId,
    required this.draft,
  });
  final Api api;
  final int roomId, channelId;
  final String draft;
  @override
  State<_ScheduledChat> createState() => _ScheduledChatState();
}

class _ScheduledChatState extends State<_ScheduledChat> {
  late final epoch = widget.api.generation;
  late final text = TextEditingController(text: widget.draft);
  DateTime sendAt = DateTime.now().add(const Duration(minutes: 10));
  List<Json> rows = [];
  bool busy = false, loading = true;
  String error = '';
  String? pendingSignature, pendingId;
  String get path => '/api/conversations/${widget.roomId}/scheduled-messages';
  bool get current => mounted && epoch == widget.api.generation;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await widget.api.request('GET', path);
      if (current) {
        setState(() {
          rows = objects(result)
              .where(
                (row) =>
                    ((row['channelId'] as num?)?.toInt() ?? 0) ==
                    widget.channelId,
              )
              .toList();
          loading = false;
          error = '';
        });
      }
    } catch (_) {
      if (current) {
        setState(() {
          loading = false;
          error = 'schedule.loadFailed';
        });
      }
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (!current || busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
      if (current) await _load();
    } catch (_) {
      if (current) setState(() => error = 'schedule.actionFailed');
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Future<void> _create() async {
    final body = text.text.trim();
    if (body.isEmpty ||
        body.length > 4000 ||
        !validScheduleTime(sendAt, DateTime.now())) {
      setState(() => error = 'schedule.invalidInput');
      return;
    }
    final instant = sendAt.toUtc().toIso8601String();
    final signature = '$instant:$body';
    if (pendingSignature != signature) {
      pendingSignature = signature;
      pendingId = ChatLocalState.clientId();
    }
    await _perform(() async {
      await widget.api.request('POST', path, {
        'text': body,
        'sendAt': instant,
        'channelId': widget.channelId,
        'clientId': pendingId,
      });
      if (current) {
        text.clear();
        pendingSignature = null;
        pendingId = null;
      }
    });
  }

  Future<void> _reschedule(Json row) async {
    final value = await pickChatDateTime(
      context,
      DateTime.tryParse(row['sendAt'].toString())?.toLocal() ?? sendAt,
    );
    if (!current || value == null) return;
    if (!validScheduleTime(value, DateTime.now())) {
      setState(() => error = 'schedule.invalidTime');
      return;
    }
    await _perform(() async {
      await widget.api.request('PATCH', '$path/${row['id']}', {
        'sendAt': value.toUtc().toIso8601String(),
      });
    });
  }

  Future<void> _cancel(Json row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'schedule.confirmTitle')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'schedule.keep')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, 'schedule.confirmCancel')),
          ),
        ],
      ),
    );
    if (yes == true && current) {
      await _perform(() async {
        await widget.api.request('DELETE', '$path/${row['id']}');
      });
    }
  }

  Widget _scheduledRow(Json row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final instant = DateTime.tryParse(row['sendAt']?.toString() ?? '');
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          row['text']?.toString() ?? '',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        ),
        if (instant != null)
          Text(
            chatDateTime(context, instant),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
      ],
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tr(context, 'schedule.reschedule'),
          style: IconButton.styleFrom(minimumSize: const Size.square(44)),
          onPressed: busy ? null : () => _reschedule(row),
          icon: const AppIcon(LucideIcons.calendarClock),
        ),
        IconButton(
          tooltip: tr(context, 'schedule.cancel'),
          style: IconButton.styleFrom(minimumSize: const Size.square(44)),
          onPressed: busy ? null : () => _cancel(row),
          icon: const AppIcon(LucideIcons.trash2),
        ),
      ],
    );
    return Padding(
      key: ValueKey('scheduled-message-${row['id']}'),
      padding: const EdgeInsets.only(top: SocoTokens.space2),
      child: SovoCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stack =
                constraints.maxWidth < 320 ||
                MediaQuery.textScalerOf(context).scale(14) > 17;
            return stack
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      content,
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: actions,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: content),
                      actions,
                    ],
                  );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .86,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr(context, 'schedule.title'),
                      style: TextStyle(
                        fontSize: SocoTokens.section,
                        fontWeight: FontWeight.w700,
                        color: context.sovo.text,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'schedule.close'),
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const AppIcon(LucideIcons.x),
                  ),
                ],
              ),
              Text(
                tr(context, 'schedule.hint'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  color: context.sovo.text2,
                ),
              ),
              const SizedBox(height: SocoTokens.space3),
              TextField(
                controller: text,
                enabled: !busy,
                maxLength: 4000,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: tr(context, 'schedule.body'),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: context.sovo.accent,
                ),
                onPressed: busy
                    ? null
                    : () async {
                        final value = await pickChatDateTime(context, sendAt);
                        if (current && value != null) {
                          setState(() => sendAt = value);
                        }
                      },
                icon: const AppIcon(LucideIcons.calendarClock),
                label: Text(chatDateTime(context, sendAt)),
              ),
              const SizedBox(height: SocoTokens.space2),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: busy || loading ? null : _create,
                child: Text(tr(context, 'schedule.create')),
              ),
              SovoSectionTitle(tr(context, 'schedule.pending')),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    tr(context, error),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (loading || busy) const LinearProgressIndicator(),
              if (!loading && rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(tr(context, 'schedule.empty')),
                ),
              for (final row in rows) _scheduledRow(row),
            ],
          ),
        ),
      ),
    ),
  );
}
