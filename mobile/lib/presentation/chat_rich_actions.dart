import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_providers.dart';
import '../core/theme/soco_tokens.dart';
import '../core/theme/sovo_colors.dart';
import '../core/widgets/app_icon.dart';
import '../core/widgets/sky_app_bar.dart';
import '../core/widgets/sky_scene.dart';
import '../core/widgets/sovo_card.dart';
import '../api.dart';
import '../data/chat_local_state.dart';
import '../localization.dart';
import '../features/chat/presentation/widgets/group_poll_choice.dart';

// Group-scoped activity snapshot shared by timeline and pinned preview.
final groupActivitySnapshotProvider = FutureProvider.autoDispose
    .family<Json, int>((ref, roomId) async {
      final api = ref.watch(apiProvider);
      final epoch = api.generation;
      ref.listen(realtimeEventProvider, (previous, next) {
        final event = next.value;
        if (event != null &&
            event['_revision'] != previous?.value?['_revision'] &&
            (event['type'] == 'reconnect' ||
                (event['type'] == 'group.activity' &&
                    event['conversationId'] == roomId))) {
          ref.invalidateSelf();
        }
      });
      final data = object(
        await api.request('GET', '/api/conversations/$roomId/activities'),
      );
      if (api.generation != epoch) throw const ApiError('Phiên đã thay đổi.');
      return data;
    });
String activityLabel(String kind) => switch (kind) {
  'poll' => 'Bình chọn',
  'note' => 'Ghi chú nhóm',
  'reminder' => 'Nhắc hẹn nhóm',
  _ => 'Hoạt động nhóm',
};
String chatDateTime(BuildContext context, DateTime value) {
  final t = value.toLocal();
  String pad(int n) => n.toString().padLeft(2, '0');
  final day = MaterialLocalizations.of(context).formatCompactDate(t);
  return '$day · ${pad(t.hour)}:${pad(t.minute)}';
}

bool validScheduleTime(DateTime value, DateTime now) =>
    value.isAfter(now) && !value.isAfter(now.add(const Duration(days: 365)));

Future<DateTime?> pickChatDateTime(
  BuildContext context,
  DateTime initial,
) async {
  final now = DateTime.now();
  final last = now.add(const Duration(days: 365));
  final base = initial.isBefore(now)
      ? now
      : initial.isAfter(last)
      ? last
      : initial;
  final date = await showDatePicker(
    context: context,
    initialDate: base,
    firstDate: DateUtils.dateOnly(now),
    lastDate: DateUtils.dateOnly(last),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(base),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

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

Future<void> showGroupActivities(
  BuildContext context, {
  required Api api,
  required int roomId,
  String? createKind,
  int? focusId,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (_) => _Activities(
      api: api,
      roomId: roomId,
      createKind: createKind,
      focusId: focusId,
    ),
  ),
);

class _Activities extends ConsumerStatefulWidget {
  const _Activities({
    required this.api,
    required this.roomId,
    this.createKind,
    this.focusId,
  });
  final Api api;
  final int roomId;
  final String? createKind;
  final int? focusId;
  @override
  ConsumerState<_Activities> createState() => _ActivitiesState();
}

class _ActivitiesState extends ConsumerState<_Activities> {
  late final epoch = widget.api.generation;
  final body = TextEditingController();
  final options = [TextEditingController(), TextEditingController()];
  late String? kind = widget.createKind;
  late int? focusId = widget.focusId;
  String filter = 'all', error = '';
  bool pinned = false, busy = false, loading = true;

  /// The form was opened from the list, so back returns to the list.
  bool fromList = false;
  DateTime remindAt = DateTime.now().add(const Duration(hours: 1));
  List<Json> items = [];
  String get path => '/api/conversations/${widget.roomId}/activities';
  bool get current => mounted && epoch == widget.api.generation;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    body.dispose();
    for (final c in options) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = object(await widget.api.request('GET', path));
      if (current) {
        setState(() {
          items = objects(data['activities']);
          loading = false;
          error = '';
        });
      }
    } catch (e) {
      if (current) {
        setState(() {
          loading = false;
          error = e.toString();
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
      if (current) {
        ref.invalidate(groupActivitySnapshotProvider(widget.roomId));
        await _load();
      }
    } catch (e) {
      if (current) setState(() => error = e.toString());
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Future<void> _create() async {
    final selected = kind;
    if (selected == null) return;
    final cleaned = options.map((c) => c.text.trim()).toList();
    if ((selected == 'poll' &&
            (cleaned.any((v) => v.isEmpty) ||
                cleaned.toSet().length != cleaned.length)) ||
        (selected == 'note' && body.text.trim().isEmpty) ||
        (selected == 'reminder' &&
            !validScheduleTime(remindAt, DateTime.now()))) {
      setState(() => error = tr(context, 'activity.invalid'));
      return;
    }
    await _perform(() async {
      await widget.api.request('POST', path, {
        'kind': selected,
        'title': activityLabel(selected),
        'body': body.text.trim(),
        'options': selected == 'poll' ? cleaned : <String>[],
        'pin': pinned,
        if (selected == 'reminder')
          'scheduledAt': remindAt.toUtc().toIso8601String(),
      });
      if (current) {
        setState(() {
          kind = null;
          body.clear();
          pinned = false;
          for (final c in options) {
            c.clear();
          }
        });
      }
    });
  }

  Widget _activity(Json item) {
    final kind = item['kind']?.toString() ?? '';
    final choices = (item['options'] as List?) ?? [];
    final rawCounts = (item['counts'] as List?) ?? [];
    final counts = [
      for (var i = 0; i < choices.length; i++)
        if (i < rawCounts.length &&
            rawCounts[i] is num &&
            (rawCounts[i] as num) >= 0)
          (rawCounts[i] as num).toInt()
        else
          0,
    ];
    final total = counts.fold<int>(0, (a, b) => a + b);
    final isPinned =
        item['pinnedAt'] != null && item['pinnedAt'].toString().isNotEmpty;
    final date = DateTime.tryParse(item['scheduledAt']?.toString() ?? '');
    return Padding(
      padding: const EdgeInsets.only(top: SocoTokens.space3),
      child: SovoCard(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          SocoTokens.space1,
          SocoTokens.space4,
          SocoTokens.space4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(context, 'chat.composerMenu.$kind'),
                    style: TextStyle(
                      fontSize: SocoTokens.label,
                      fontWeight: FontWeight.w600,
                      color: context.sovo.accent,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr(
                    context,
                    isPinned ? 'activity.unpin' : 'activity.pin',
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                  ),
                  onPressed: busy
                      ? null
                      : () => _perform(() async {
                          await widget.api.request(
                            isPinned ? 'DELETE' : 'PUT',
                            '$path/${item['id']}/pin',
                          );
                        }),
                  icon: AppIcon(
                    isPinned ? LucideIcons.pinOff : LucideIcons.pin,
                    size: SocoTokens.iconMd,
                    color: context.sovo.accent,
                  ),
                ),
              ],
            ),
            if (item['body']?.toString().isNotEmpty == true)
              Text(
                item['body'].toString(),
                style: TextStyle(
                  fontSize: SocoTokens.subtitle,
                  fontWeight: kind == 'note'
                      ? FontWeight.w400
                      : FontWeight.w600,
                  color: context.sovo.text,
                ),
              ),
            if (date != null)
              Text(
                chatDateTime(context, date),
                style: TextStyle(color: context.sovo.text2),
              ),
            if (kind == 'poll') ...[
              Text(
                tr(context, 'activity.votes').replaceAll('{count}', '$total'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  color: context.sovo.text2,
                ),
              ),
              for (var i = 0; i < choices.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: GroupPollChoice(
                    key: ValueKey('group-poll-${item['id']}-$i'),
                    label: choices[i].toString(),
                    count: counts[i],
                    total: total,
                    selected: item['myVote'] == i,
                    onVote: busy || item['myVote'] == i
                        ? null
                        : () => _perform(() async {
                            await widget.api.request(
                              'POST',
                              '$path/${item['id']}/vote',
                              {'optionIndex': i},
                            );
                          }),
                  ),
                ),
            ],
            if (item['creatorName'] != null)
              Padding(
                padding: const EdgeInsets.only(top: SocoTokens.space2),
                child: Text(
                  tr(
                    context,
                    'activity.by',
                  ).replaceAll('{name}', '${item['creatorName']}'),
                  style: TextStyle(
                    color: context.sovo.text2,
                    fontSize: SocoTokens.caption,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<Json>>(realtimeEventProvider, (previous, next) {
      final event = next.value;
      if (event != null &&
          event['_revision'] != previous?.value?['_revision'] &&
          (event['type'] == 'reconnect' ||
              (event['type'] == 'group.activity' &&
                  event['conversationId'] == widget.roomId)) &&
          !busy) {
        _load();
      }
    });
    final creating = kind;
    final toList = creating != null && fromList;
    final visible = items.where(
      (item) =>
          (focusId == null || item['id'] == focusId) &&
          (filter == 'all' || item['kind'] == filter),
    );
    return PopScope(
      canPop: !busy && !toList,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy && toList) setState(() => kind = null);
      },
      child: Scaffold(
        key: const ValueKey('group-activities-screen'),
        backgroundColor: context.sovo.bg,
        resizeToAvoidBottomInset: false,
        appBar: SkyAppBar(
          scene: SkyScene.explore,
          title: tr(
            context,
            creating == null ? 'activity.title' : 'activity.new.$creating',
          ),
        ),
        bottomNavigationBar: creating == null
            ? null
            : SovoBottomBar(
                child: FilledButton(
                  onPressed: busy || loading ? null : _create,
                  child: Text(tr(context, 'activity.create')),
                ),
              ),
        body: ListView(
          // The list and each form keep their own scroll position.
          key: ValueKey('activities-${creating ?? 'list'}'),
          padding: EdgeInsets.fromLTRB(
            SocoTokens.space4,
            0,
            SocoTokens.space4,
            SocoTokens.space6 +
                (creating == null ? MediaQuery.paddingOf(context).bottom : 0),
          ),
          children: [
            if (busy || loading) const LinearProgressIndicator(),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: SocoTokens.space2,
                ),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (creating != null)
              ..._form(creating)
            else ...[
              SovoSegmented<String>(
                items: {
                  'all': tr(context, 'calls.history.filterAll'),
                  for (final type in ['poll', 'note', 'reminder'])
                    type: tr(context, 'chat.composerMenu.$type'),
                },
                value: filter,
                onChanged: (value) => setState(() {
                  filter = value;
                  focusId = null;
                }),
              ),
              const SizedBox(height: SocoTokens.space3),
              Wrap(
                spacing: SocoTokens.space2,
                runSpacing: SocoTokens.space2,
                children: [
                  for (final type in ['poll', 'note', 'reminder'])
                    if (filter == 'all' || filter == type)
                      FilledButton.icon(
                        key: ValueKey('activity-new-$type'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: SocoTokens.space3,
                          ),
                          backgroundColor: context.sovo.primarySoft,
                          foregroundColor: context.sovo.onPrimarySoft,
                        ),
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                kind = type;
                                fromList = true;
                                error = '';
                              }),
                        icon: const AppIcon(
                          LucideIcons.plus,
                          size: SocoTokens.iconSm,
                        ),
                        label: Text(tr(context, 'activity.new.$type')),
                      ),
                ],
              ),
              if (focusId != null)
                TextButton(
                  onPressed: () => setState(() => focusId = null),
                  child: Text(tr(context, 'activity.showAll')),
                ),
              if (!loading && visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(SocoTokens.space6),
                  child: Text(
                    tr(context, 'activity.empty'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.sovo.text2),
                  ),
                ),
              for (final item in visible) _activity(item),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _form(String type) => [
    const SizedBox(height: SocoTokens.space2),
    TextField(
      key: const ValueKey('activity-body'),
      controller: body,
      enabled: !busy,
      maxLength: 5000,
      minLines: type == 'poll' ? 1 : 3,
      maxLines: 4,
      decoration: InputDecoration(
        labelText: tr(
          context,
          type == 'poll' ? 'activity.question' : 'activity.body',
        ),
      ),
    ),
    if (type == 'poll') ...[
      SovoSectionTitle(tr(context, 'activity.options')),
      for (var i = 0; i < options.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: SocoTokens.space2),
          child: TextField(
            key: ValueKey('poll-option-$i'),
            controller: options[i],
            enabled: !busy,
            maxLength: 120,
            decoration: InputDecoration(
              counterText: '',
              labelText: tr(
                context,
                'activity.option',
              ).replaceAll('{n}', '${i + 1}'),
            ),
          ),
        ),
      if (options.length < 10)
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: context.sovo.accent),
          onPressed: busy
              ? null
              : () => setState(() => options.add(TextEditingController())),
          icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconSm),
          label: Text(tr(context, 'activity.addOption')),
        ),
    ],
    if (type == 'reminder')
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: context.sovo.accent),
        onPressed: busy
            ? null
            : () async {
                final value = await pickChatDateTime(context, remindAt);
                if (current && value != null) setState(() => remindAt = value);
              },
        icon: const AppIcon(LucideIcons.calendarClock, size: SocoTokens.iconSm),
        label: Text(chatDateTime(context, remindAt)),
      ),
    const SizedBox(height: SocoTokens.space3),
    SovoCard(
      child: SwitchListTile(
        value: pinned,
        onChanged: busy ? null : (value) => setState(() => pinned = value),
        title: Text(tr(context, 'activity.pinTop')),
      ),
    ),
    const SizedBox(height: SocoTokens.space3),
    Text(
      tr(context, 'activity.permanent'),
      style: TextStyle(fontSize: SocoTokens.caption, color: context.sovo.text2),
    ),
  ];
}
