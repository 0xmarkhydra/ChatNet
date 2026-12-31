import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/soco_skeleton.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../../../presentation/chat_rich_media.dart' show roomMessagePreview;
import '../../../../widgets.dart';
import '../../data/social_events.dart';

/// One social event: response, time, place, people and its group chat.
class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({
    super.key,
    required this.api,
    required this.eventId,
    this.event,
    this.onOpenConversation,
  });

  final Api api;
  final int eventId;

  /// Row of the event list. It is updated in place, so the list stays right.
  final Json? event;
  final ValueChanged<Json>? onOpenConversation;

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  late final _events = SocialEvents(widget.api);
  late Json? _event = widget.event;
  Json? _room;
  bool _failed = false;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (widget.api.isDemo && _event != null) return;
    if (_failed) setState(() => _failed = false);
    try {
      final fresh = await _events.event(widget.eventId);
      if (!mounted) return;
      setState(() {
        _event = (_event ?? {})
          ..clear()
          ..addAll(fresh);
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    final group = (_event!['conversationId'] as num?)?.toInt();
    if (group == null) return;
    try {
      final room = await _events.room(group);
      if (mounted) setState(() => _room = room);
    } catch (_) {
      // Only the latest message is missing; the chat still opens.
    }
  }

  void _say(String key) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(tr(context, key))));

  /// Pressing the current response again withdraws it.
  Future<void> _rsvp(Json event, String pressed) async {
    final status = event['myRsvp'] == pressed ? 'declined' : pressed;
    setState(() => applyEventRsvp(event, status));
    if (widget.api.isDemo) return;
    try {
      await _events.rsvp(widget.eventId, status);
    } catch (error) {
      if (!mounted) return;
      _say(eventRsvpErrorKey(error));
      await _load();
    }
  }

  Future<void> _openChat(Json event) async {
    setState(() => _opening = true);
    try {
      final group =
          (event['conversationId'] as num?)?.toInt() ??
          await _events.joinGroup(widget.eventId);
      if (!mounted) return;
      if (group == null) return _say('events.joinPending');
      final room = _room ?? await _events.room(group);
      if (!mounted) return;
      if (room == null) return _say('events.chatFailed');
      widget.onOpenConversation?.call(room);
    } catch (_) {
      if (mounted) _say('events.chatFailed');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openMap(String place) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.https('www.google.com', '/maps/search/', {
          'api': '1',
          'query': place,
        }),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Reported below, like a device without a browser.
    }
    if (!opened && mounted) _say('explore.directionsError');
  }

  Future<void> _share(BuildContext button, List<String> lines) async {
    final box = button.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: lines.where((line) => line.isNotEmpty).join('\n'),
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) _say('events.shareFailed');
    }
  }

  /// The day and the hours of the event.
  (String, String) _schedule(Json event) {
    DateTime? at(String key) =>
        DateTime.tryParse(event[key]?.toString() ?? '')?.toLocal();
    final start = at('startsAt');
    if (start == null) return ('', '');
    final dates = MaterialLocalizations.of(context);
    String time(DateTime value) => dates.formatTimeOfDay(
      TimeOfDay.fromDateTime(value),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    // The locale's own order of weekday and date, with the full weekday name.
    final locale = Localizations.localeOf(context).languageCode;
    final pattern = DateFormat.yMEd(locale).pattern!;
    final day = DateFormat(
      pattern.replaceFirst('EEE', 'EEEE'),
      locale,
    ).format(start);
    final end = at('endsAt');
    if (end == null || !end.isAfter(start)) return (day, time(start));
    return (
      day,
      tr(context, 'events.timeRange')
          .replaceAll('{start}', time(start))
          .replaceAll(
            '{end}',
            DateUtils.isSameDay(start, end)
                ? time(end)
                : '${dates.formatMediumDate(end)}, ${time(end)}',
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    // Neither a cancelled event nor a failed load has a designed page.
    final cancelled = event?['status'] == 'cancelled';
    if (event == null || cancelled) {
      return Scaffold(
        backgroundColor: context.sovo.bg,
        appBar: SkyAppBar(
          title: tr(context, 'events.title'),
          scene: SkyScene.feed,
        ),
        body: cancelled
            ? Center(
                child: Text(
                  tr(context, 'events.cancelled'),
                  style: TextStyle(color: context.sovo.text2),
                ),
              )
            : _failed
            ? Center(
                child: TextButton(
                  onPressed: _load,
                  child: Text(tr(context, 'common.retry')),
                ),
              )
            : const SocoInboxSkeletonList(count: 3),
      );
    }

    String text(String key) => event[key]?.toString().trim() ?? '';
    String count(String key, String field) => tr(
      context,
      key,
    ).replaceAll('{n}', '${(event[field] as num?)?.toInt() ?? 0}');
    final (day, hours) = _schedule(event);
    final place = [
      text('location'),
      text('city'),
    ].where((part) => part.isNotEmpty).toList();
    final member = event['conversationId'] != null;
    final showChat =
        event['groupMemberCount'] != null &&
        (member || event['myRsvp'] == 'going');

    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: _header(event, [text('title'), '$day, $hours', place.join(', ')]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          6,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: _response(
                  event,
                  'going',
                  LucideIcons.check,
                  'events.willGo',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _response(
                  event,
                  'interested',
                  LucideIcons.star,
                  'events.rsvp.interested',
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: Column(
              children: [
                if (day.isNotEmpty)
                  SovoRow(
                    key: const ValueKey('event-time'),
                    icon: LucideIcons.calendar,
                    title: day,
                    subtitle: hours,
                  ),
                if (place.isNotEmpty)
                  SovoRow(
                    key: const ValueKey('event-place'),
                    icon: LucideIcons.mapPin,
                    color: SovoTileColors.orange,
                    title: place.first,
                    subtitle: place.length > 1 ? place.last : '',
                    onTap: () => _openMap(place.join(', ')),
                  ),
                SovoRow(
                  key: const ValueKey('event-people'),
                  icon: LucideIcons.users,
                  color: SovoTileColors.violet,
                  title: count('events.goingCount', 'goingCount'),
                  subtitle: count('events.interestedCount', 'interestedCount'),
                ),
              ],
            ),
          ),
          if (showChat) ..._chat(event, count),
          if (text('description').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: SocoTokens.space3),
              child: Text(
                text('description'),
                style: TextStyle(
                  fontSize: SocoTokens.body,
                  color: context.sovo.text2,
                ),
              ),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _header(Json event, List<String> shared) {
    final cover = event['coverUrl']?.toString() ?? '';
    final city = Image.asset(
      'assets/travel/scenes/${SkyScene.feed.photo}.jpg',
      fit: BoxFit.cover,
    );
    return SkyAppBar(
      title: '',
      // The darker wash of this scene keeps the title readable on any cover.
      scene: SkyScene.chat,
      image: cover.isEmpty
          ? city
          : Image.network(
              cover,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => city,
            ),
      bodyHeight: 180,
      // Places two title lines like the design and still leaves room for three.
      body: Align(
        alignment: const AlignmentDirectional(-1, 1 / 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (event['visibility'] != 'private') ...[
              GlassPill(
                tr(context, 'events.community'),
                icon: LucideIcons.ticket,
              ),
              const SizedBox(height: SocoTokens.space2),
            ],
            Text(
              event['title']?.toString() ?? '',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: SkyColors.ink,
                fontSize: SocoTokens.display,
                height: 1.25,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      actions: [
        Builder(
          builder: (button) => IconButton(
            key: const ValueKey('event-share'),
            tooltip: tr(context, 'events.share'),
            onPressed: () => _share(button, shared),
            icon: const AppIcon(LucideIcons.share2),
          ),
        ),
      ],
    );
  }

  Widget _response(Json event, String status, IconData icon, String label) {
    final sovo = context.sovo;
    final selected = event['myRsvp'] == status;
    return Semantics(
      selected: selected,
      child: OutlinedButton.icon(
        key: ValueKey('event-detail-$status'),
        style: _buttonStyle(
          background: selected ? sovo.primary : sovo.surface,
          foreground: selected ? Colors.white : sovo.text,
          line: selected ? sovo.primary : sovo.line,
        ),
        onPressed: () => _rsvp(event, status),
        icon: AppIcon(icon, size: SocoTokens.iconMd),
        label: Text(tr(context, label), textAlign: TextAlign.center),
      ),
    );
  }

  ButtonStyle _buttonStyle({
    required Color background,
    required Color foreground,
    required Color line,
  }) => OutlinedButton.styleFrom(
    backgroundColor: background,
    foregroundColor: foreground,
    side: BorderSide(color: line),
    minimumSize: const Size.fromHeight(SocoTokens.touch),
    padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space2),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
    ),
  );

  List<Widget> _chat(Json event, String Function(String, String) count) {
    final sovo = context.sovo;
    final message = _room?['lastMessage']?.toString() ?? '';
    final author = _room?['lastMessageSender']?.toString() ?? '';
    final authorId = _room?['lastMessageSenderId'];
    final sender = authorId != null && authorId == widget.api.user['id']
        ? tr(context, 'group.you')
        : author;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(child: SovoSectionTitle(tr(context, 'events.groupChat'))),
          Text(
            count('events.groupCount', 'groupMemberCount'),
            style: TextStyle(
              fontSize: SocoTokens.label,
              fontWeight: FontWeight.w600,
              color: sovo.accent,
            ),
          ),
        ],
      ),
      SovoCard(
        padding: const EdgeInsets.all(SocoTokens.space4),
        child: Column(
          children: [
            if (message.isNotEmpty && sender.isNotEmpty) ...[
              Row(
                children: [
                  UserAvatar(
                    name: author,
                    username: author,
                    size: 36,
                    showShadow: false,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '$sender: ${roomMessagePreview(context, message)}',
                      key: const ValueKey('event-last-message'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.body,
                        color: sovo.text,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              key: const ValueKey('event-open-chat'),
              style: _buttonStyle(
                background: sovo.primarySoft,
                foreground: sovo.accent,
                line: sovo.line,
              ),
              onPressed: _opening ? null : () => _openChat(event),
              icon: const AppIcon(
                LucideIcons.messageCircle,
                size: SocoTokens.iconMd,
              ),
              label: Text(tr(context, 'events.openChat')),
            ),
          ],
        ),
      ),
    ];
  }
}
