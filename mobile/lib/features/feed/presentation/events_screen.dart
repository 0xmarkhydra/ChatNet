import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/soco_skeleton.dart';
import '../../../localization.dart';

/// FD-09: Social events & RSVP synced with `/api/feed/events`.
class SocialEventsScreen extends StatefulWidget {
  const SocialEventsScreen({super.key, required this.api});

  final Api api;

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
    final prev = event['myRsvp']?.toString() ?? '';
    setState(() {
      if (prev == 'going') {
        event['goingCount'] = ((event['goingCount'] as num?)?.toInt() ?? 1) - 1;
      } else if (prev == 'interested') {
        event['interestedCount'] =
            ((event['interestedCount'] as num?)?.toInt() ?? 1) - 1;
      }
      if (status == 'going') {
        event['goingCount'] = ((event['goingCount'] as num?)?.toInt() ?? 0) + 1;
      } else if (status == 'interested') {
        event['interestedCount'] =
            ((event['interestedCount'] as num?)?.toInt() ?? 0) + 1;
      }
      event['myRsvp'] = status;
    });
    if (!widget.api.isDemo) {
      try {
        await widget.api.request('POST', '/api/feed/events/$id/rsvp', {
          'status': status,
        });
      } catch (_) {
        await _load();
      }
    }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Container(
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
                    tooltip: tr(context, 'common.back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    style: IconButton.styleFrom(
                      backgroundColor: dark
                          ? colors.surfaceContainer
                          : theme.scaffoldBackgroundColor,
                      foregroundColor: colors.onSurface,
                      minimumSize: const Size.square(SocoTokens.touch),
                      shape: const CircleBorder(),
                    ),
                    icon: const AppIcon(LucideIcons.arrowLeft, size: 18),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Text(
                      tr(context, 'events.title'),
                      style: TextStyle(
                        fontSize: SocoTokens.subtitle,
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('events-create-btn'),
                    tooltip: tr(context, 'events.createTitle'),
                    onPressed: _createEvent,
                    style: IconButton.styleFrom(
                      backgroundColor: dark
                          ? colors.surfaceContainer
                          : SocoTokens.accentSoft,
                      foregroundColor: dark ? colors.secondary : colors.primary,
                      minimumSize: const Size.square(SocoTokens.touch),
                      shape: const CircleBorder(),
                    ),
                    icon: const AppIcon(LucideIcons.plus, size: 18),
                  ),
                ],
              ),
            ),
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
                        style: TextStyle(color: colors.onSurfaceVariant),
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
                        return Container(
                          key: ValueKey('social-event-${ev['id']}'),
                          padding: const EdgeInsets.all(SocoTokens.space4),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusLg,
                            ),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                ev['title']?.toString() ?? '',
                                style: TextStyle(
                                  fontSize: SocoTokens.subtitle,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onSurface,
                                ),
                              ),
                              if ((ev['location']?.toString() ?? '')
                                  .isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  ev['location'].toString(),
                                  style: TextStyle(
                                    fontSize: SocoTokens.caption,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              if ((ev['description']?.toString() ?? '')
                                  .isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  ev['description'].toString(),
                                  style: TextStyle(
                                    fontSize: SocoTokens.body,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Text(
                                tr(context, 'events.counts')
                                    .replaceAll('{going}', '$going')
                                    .replaceAll('{interested}', '$interested'),
                                style: TextStyle(
                                  fontSize: SocoTokens.caption,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  for (final st in const [
                                    'going',
                                    'interested',
                                    'declined',
                                  ]) ...[
                                    if (st != 'going') const SizedBox(width: 6),
                                    Expanded(
                                      child: myRsvp == st
                                          ? FilledButton(
                                              key: ValueKey(
                                                'event-rsvp-${ev['id']}-$st',
                                              ),
                                              style: FilledButton.styleFrom(
                                                minimumSize:
                                                    const Size.fromHeight(
                                                      SocoTokens.touch,
                                                    ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                    ),
                                              ),
                                              onPressed: () => _rsvp(ev, st),
                                              child: Text(
                                                tr(context, 'events.rsvp.$st'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            )
                                          : OutlinedButton(
                                              key: ValueKey(
                                                'event-rsvp-${ev['id']}-$st',
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                minimumSize:
                                                    const Size.fromHeight(
                                                      SocoTokens.touch,
                                                    ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                    ),
                                              ),
                                              onPressed: () => _rsvp(ev, st),
                                              child: Text(
                                                tr(context, 'events.rsvp.$st'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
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
