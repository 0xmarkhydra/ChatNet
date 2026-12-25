import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../../travel/travel.dart';
import '../../data/chat_records.dart';
import '../../data/live_location_sender.dart';
import 'contact_card.dart';

/// A contact card, trip card or position in a conversation. The message only
/// has a kind; the content is read separately because access can end.
class StructuredMessageCard extends StatefulWidget {
  const StructuredMessageCard({
    super.key,
    required this.api,
    required this.message,
    this.isFriend,
    this.onOpenProfile,
  });

  final Api api;
  final Json message;
  final bool Function(String username)? isFriend;
  final void Function(String username, String name)? onOpenProfile;

  @override
  State<StructuredMessageCard> createState() => _StructuredMessageCardState();
}

class _StructuredMessageCardState extends State<StructuredMessageCard> {
  late final records = ChatRecords(widget.api);
  Json? data;
  bool failed = false, busy = false;

  Object? get _kind => widget.message['kind'];
  bool get _mine => widget.message['senderId'] == widget.api.user['id'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(StructuredMessageCard old) {
    super.didUpdateWidget(old);
    if (old.message['id'] != widget.message['id']) {
      data = null;
      _load();
    }
  }

  Future<void> _load() async {
    final id = widget.message['id'];
    if (failed) setState(() => failed = false);
    try {
      final next = await records.card(widget.message);
      if (mounted && id == widget.message['id']) setState(() => data = next);
    } on ApiError catch (error) {
      if (!mounted || id != widget.message['id']) return;
      setState(() {
        if (error.status == 404) {
          data = const {'available': false};
        } else {
          failed = true;
        }
      });
    } catch (_) {
      if (mounted && id == widget.message['id']) setState(() => failed = true);
    }
  }

  Future<void> _stop() async {
    final id = (widget.message['id'] as num).toInt();
    setState(() => busy = true);
    LiveLocationSender.stop(widget.api, id);
    try {
      await records.stopLocation(id);
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'chatx.stopFailed'))),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _day(Object? value) {
    final date = DateTime.tryParse('${value ?? ''}');
    return date == null
        ? ''
        : MaterialLocalizations.of(context).formatShortMonthDay(date);
  }

  Widget _box({
    required IconData icon,
    required Color color,
    required String title,
    String subtitle = '',
    List<Widget> actions = const [],
  }) => SizedBox(
    width: 260,
    child: SovoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SovoRow(icon: icon, color: color, title: title, subtitle: subtitle),
          ...actions,
        ],
      ),
    ),
  );

  Widget _contact(Json card) {
    final username = '${card['username'] ?? ''}';
    return ContactCard(
      api: widget.api,
      username: username,
      friend: widget.isFriend?.call(username) ?? false,
      onOpen: widget.onOpenProfile == null
          ? null
          : (name) => widget.onOpenProfile!(username, name),
    );
  }

  Widget _trip(Json card) {
    final stages = objects(card['stages']);
    final own = card['ownerId'] == widget.api.user['id'];
    final dates = [
      _day(card['startDate']),
      _day(card['endDate']),
    ].where((day) => day.isNotEmpty).join(' – ');
    return _box(
      icon: LucideIcons.map,
      color: SovoTileColors.teal,
      title: '${card['title'] ?? ''}',
      subtitle: [
        '${card['destination'] ?? ''}',
        dates,
      ].where((part) => part.isNotEmpty).join(' · '),
      actions: [
        if (own || (card['canViewItinerary'] == true && stages.isNotEmpty))
          TextButton(
            key: ValueKey('trip-card-open-${widget.message['id']}'),
            onPressed: () => own
                ? Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => TravelItineraryScreen(
                        api: widget.api,
                        trip: {...card, 'id': card['tripId']},
                      ),
                    ),
                  )
                : _showStages('${card['title'] ?? ''}', stages),
            child: Text(tr(context, 'chatx.viewPlan')),
          ),
      ],
    );
  }

  Future<void> _showStages(String title, List<Json> stages) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: context.sovo.surface,
        builder: (sheet) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            SocoTokens.space4,
            0,
            SocoTokens.space4,
            SocoTokens.space6,
          ),
          children: [
            SovoSectionTitle(title),
            for (final stage in stages)
              SovoRow(
                icon: stage['done'] == true
                    ? LucideIcons.circleCheck
                    : LucideIcons.mapPin,
                title: '${stage['name'] ?? ''}'.trim().isEmpty
                    ? tr(sheet, 'chatx.unnamedStop')
                    : '${stage['name']}',
                subtitle: [
                  _day(stage['day']),
                  '${stage['startsAt'] ?? ''}',
                ].where((part) => part.isNotEmpty).join(' · '),
              ),
          ],
        ),
      );

  Widget _location(Json card) {
    final live = _kind == 'live_location';
    final expires = DateTime.tryParse('${card['expiresAt']}')?.toLocal();
    final active =
        live &&
        card['active'] == true &&
        (expires == null || DateTime.now().isBefore(expires));
    final label = tr(
      context,
      live ? 'chatx.liveLocation' : 'chatx.currentLocation',
    );
    return _box(
      icon: live ? LucideIcons.navigation : LucideIcons.mapPin,
      color: live ? SovoTileColors.red : SovoTileColors.blue,
      title: label,
      subtitle: !live
          ? ''
          : !active
          ? tr(context, 'chatx.liveEnded')
          : expires == null
          ? ''
          : tr(context, 'chatx.liveUntil').replaceAll(
              '{time}',
              TimeOfDay.fromDateTime(expires).format(context),
            ),
      actions: [
        if (card['coordinates'] != null && (!live || active))
          TextButton(
            key: ValueKey('location-open-${widget.message['id']}'),
            onPressed: () => showSharedPoint(
              context,
              name: '${widget.message['senderDisplayName'] ?? ''}'.isEmpty
                  ? label
                  : '${widget.message['senderDisplayName']}',
              label: label,
              load: () => records.card(widget.message),
            ),
            child: Text(tr(context, 'chatx.viewMap')),
          ),
        if (active && _mine)
          TextButton(
            key: ValueKey('location-stop-${widget.message['id']}'),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: busy ? null : _stop,
            child: Text(tr(context, 'chatx.stopSharing')),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = data;
    if (failed) {
      return _box(
        icon: LucideIcons.cloudOff,
        color: SovoTileColors.slate,
        title: tr(context, 'groupAdmin.loadFailed'),
        actions: [
          TextButton(
            onPressed: _load,
            child: Text(tr(context, 'groupAdmin.retry')),
          ),
        ],
      );
    }
    if (card == null) {
      return const SizedBox(
        width: 260,
        height: 72,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (card['available'] == false) {
      return _box(
        icon: LucideIcons.eyeOff,
        color: SovoTileColors.slate,
        title: tr(context, 'chatx.cardGone'),
      );
    }
    return switch (_kind) {
      'contact_card' => _contact(card),
      'trip_card' => _trip(card),
      _ => _location(card),
    };
  }
}
