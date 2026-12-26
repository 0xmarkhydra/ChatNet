import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/soco_skeleton.dart';
import '../../../localization.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../data/social_events.dart';
import 'screens/event_detail_screen.dart';

/// FD-09: Social events & RSVP synced with `/api/feed/events`.
class SocialEventsScreen extends StatefulWidget {
  const SocialEventsScreen({
    super.key,
    required this.api,
    this.onOpenConversation,
  });

  final Api api;
  final ValueChanged<Json>? onOpenConversation;

  @override
  State<SocialEventsScreen> createState() => _SocialEventsScreenState();
}

class _SocialEventsScreenState extends State<SocialEventsScreen> {
  List<Json> _events = [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    if (widget.api.isDemo) {
      setState(() {
        _events = [
          {
            'id': 1,
            'title': 'Cà phê cuối tuần · Thảo Điền',
            'location': 'Thảo Điền, TP. Thủ Đức',
            'description': 'Gặp gỡ giao lưu thành viên Sovo.',
            'startsAt': DateTime.now()
                .add(const Duration(days: 2))
                .toIso8601String(),
            'goingCount': 12,
            'interestedCount': 5,
            'myRsvp': 'going',
          },
        ];
        _loading = false;
      });
      return;
    }
    try {
      final raw = await widget.api.request('GET', '/api/feed/events');
      if (!mounted) return;
      setState(() {
        _events = objects(raw);
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _rsvp(Json event, String status) async {
    final id = (event['id'] as num?)?.toInt();
    if (id == null) return;
    setState(() => applyEventRsvp(event, status));
    if (!widget.api.isDemo) {
      try {
        await SocialEvents(widget.api).rsvp(id, status);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(tr(context, eventRsvpErrorKey(error)))),
        );
        await _load();
      }
    }
  }

  Future<void> _openEvent(Json event) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EventDetailScreen(
          api: widget.api,
          eventId: (event['id'] as num).toInt(),
          event: event,
          onOpenConversation: widget.onOpenConversation,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _createEvent() async {
    final titleCtrl = TextEditingController();
    final locationCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr(dialogContext, 'events.createTitle')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'events.fieldTitle'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: locationCtrl,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'events.fieldLocation'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: tr(dialogContext, 'events.fieldDesc'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr(dialogContext, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr(dialogContext, 'events.create')),
          ),
        ],
      ),
    );
    final title = titleCtrl.text.trim();
    final location = locationCtrl.text.trim();
    final desc = descCtrl.text.trim();
    titleCtrl.dispose();
    locationCtrl.dispose();
    descCtrl.dispose();
    if (ok != true || title.isEmpty || !mounted) return;
    final startsAt = DateTime.now()
        .add(const Duration(days: 3))
        .toUtc()
        .toIso8601String();
    if (widget.api.isDemo) {
      setState(
        () => _events = [
          {
            'id': DateTime.now().millisecondsSinceEpoch,
            'title': title,
            'location': location,
            'description': desc,
            'startsAt': startsAt,
            'goingCount': 1,
            'interestedCount': 0,
            'myRsvp': 'going',
          },
          ..._events,
        ],
      );
      return;
    }
    try {
      final created = object(
        await widget.api.request('POST', '/api/feed/events', {
          'title': title,
          'location': location,
          'description': desc,
          'startsAt': startsAt,
        }),
      );
      if (mounted) setState(() => _events = [created, ..._events]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(tr(context, 'events.createFailed'))),
        );
      }
    }
  }

  String? _formatEventSchedule(BuildContext context, Json event) {
    final startRaw = event['startsAt']?.toString();
    final start = startRaw == null
        ? null
        : DateTime.tryParse(startRaw)?.toLocal();
    if (start == null) return null;
    final loc = MaterialLocalizations.of(context);
    final use24h = MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false;
    final startDate = loc.formatMediumDate(start);
    final startTime = loc.formatTimeOfDay(
      TimeOfDay.fromDateTime(start),
      alwaysUse24HourFormat: use24h,
    );
    final endRaw = event['endsAt']?.toString();
    final end = endRaw == null ? null : DateTime.tryParse(endRaw)?.toLocal();
    if (end != null && end.isAfter(start)) {
      final endTime = loc.formatTimeOfDay(
        TimeOfDay.fromDateTime(end),
        alwaysUse24HourFormat: use24h,
      );
      if (DateUtils.isSameDay(start, end)) {
        return '$startDate · $startTime – $endTime';
      }
      final endDate = loc.formatMediumDate(end);
      return '$startDate $startTime – $endDate $endTime';
    }
    return '$startDate · $startTime';
  }

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    return Scaffold(
      backgroundColor: sovo.bg,
      appBar: SkyAppBar(
        title: tr(context, 'events.title'),
        scene: SkyScene.feed,
        actions: [
          IconButton(
            key: const ValueKey('events-create-btn'),
            tooltip: tr(context, 'events.createTitle'),
            onPressed: _createEvent,
            icon: const AppIcon(LucideIcons.plus),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: _loading
                  ? const SocoInboxSkeletonList(count: 3)
                  : _failed
                  ? Center(
                      child: TextButton(
                        onPressed: _load,
                        child: Text(tr(context, 'common.retry')),
                      ),
                    )
                  : _events.isEmpty
                  ? Center(
                      child: Text(
                        tr(context, 'events.empty'),
                        style: TextStyle(color: sovo.text2),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      itemCount: _events.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: SocoTokens.space3),
                      itemBuilder: (context, index) {
                        final ev = _events[index];
                        final myRsvp = ev['myRsvp']?.toString() ?? '';
                        final going = (ev['goingCount'] as num?)?.toInt() ?? 0;
                        final interested =
                            (ev['interestedCount'] as num?)?.toInt() ?? 0;
                        final schedule = _formatEventSchedule(context, ev);
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _openEvent(ev),
                          child: Container(
                            key: ValueKey('social-event-${ev['id']}'),
                            padding: const EdgeInsets.all(SocoTokens.space4),
                            decoration: BoxDecoration(
                              color: sovo.surface,
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusLg,
                              ),
                              border: Border.all(color: sovo.line),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  ev['title']?.toString() ?? '',
                                  style: TextStyle(
                                    fontSize: SocoTokens.subtitle,
                                    fontWeight: FontWeight.w700,
                                    color: sovo.text,
                                  ),
                                ),
                                if (schedule != null) ...[
                                  const SizedBox(height: SocoTokens.space1),
                                  Row(
                                    children: [
                                      AppIcon(
                                        LucideIcons.calendar,
                                        size: SocoTokens.iconSm,
                                        color: sovo.accent,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          schedule,
                                          key: ValueKey(
                                            'event-time-${ev['id']}',
                                          ),
                                          style: TextStyle(
                                            fontSize: SocoTokens.caption,
                                            fontWeight: FontWeight.w600,
                                            color: sovo.text2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                if ((ev['location']?.toString() ?? '')
                                    .isNotEmpty) ...[
                                  const SizedBox(height: SocoTokens.space1),
                                  Row(
                                    children: [
                                      AppIcon(
                                        LucideIcons.mapPin,
                                        size: SocoTokens.iconSm,
                                        color: sovo.accent,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          ev['location'].toString(),
                                          style: TextStyle(
                                            fontSize: SocoTokens.caption,
                                            color: sovo.text2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                if ((ev['description']?.toString() ?? '')
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    ev['description'].toString(),
                                    style: TextStyle(
                                      fontSize: SocoTokens.body,
                                      color: sovo.text,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: SocoTokens.space2),
                                Text(
                                  tr(context, 'events.counts')
                                      .replaceAll('{going}', '$going')
                                      .replaceAll(
                                        '{interested}',
                                        '$interested',
                                      ),
                                  style: TextStyle(
                                    fontSize: SocoTokens.caption,
                                    fontWeight: FontWeight.w600,
                                    color: sovo.text2,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                LayoutBuilder(
                                  builder: (context, box) {
                                    // A third of the row each; a longer label
                                    // moves the button to the next line.
                                    const gap = 6.0;
                                    final buttonSize = Size(
                                      (box.maxWidth - gap * 2) / 3,
                                      SocoTokens.touch,
                                    );
                                    return Wrap(
                                      spacing: gap,
                                      runSpacing: gap,
                                      children: [
                                        for (final st in const [
                                          'going',
                                          'interested',
                                          'declined',
                                        ])
                                          myRsvp == st
                                              ? FilledButton(
                                                  key: ValueKey(
                                                    'event-rsvp-${ev['id']}-$st',
                                                  ),
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor:
                                                        sovo.primary,
                                                    foregroundColor:
                                                        Colors.white,
                                                    minimumSize: buttonSize,
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 4,
                                                        ),
                                                  ),
                                                  onPressed: () =>
                                                      _rsvp(ev, st),
                                                  child: Text(
                                                    tr(
                                                      context,
                                                      'events.rsvp.$st',
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                )
                                              : OutlinedButton(
                                                  key: ValueKey(
                                                    'event-rsvp-${ev['id']}-$st',
                                                  ),
                                                  style: OutlinedButton.styleFrom(
                                                    foregroundColor: sovo.text,
                                                    side: BorderSide(
                                                      color: sovo.line,
                                                    ),
                                                    minimumSize: buttonSize,
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 4,
                                                        ),
                                                  ),
                                                  onPressed: () =>
                                                      _rsvp(ev, st),
                                                  child: Text(
                                                    tr(
                                                      context,
                                                      'events.rsvp.$st',
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
