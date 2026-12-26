import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../profile/profile.dart';
import 'trip_documents_panel.dart';

/// TV-05 Itinerary, TV-06 Documents & TV-07 Journey Journal of one trip.
class TravelItineraryScreen extends StatefulWidget {
  const TravelItineraryScreen({
    super.key,
    required this.api,
    required this.trip,
    this.initialTab = 0,
  });

  final Api api;
  final Json trip;
  final int initialTab;

  @override
  State<TravelItineraryScreen> createState() => _TravelItineraryScreenState();
}

/// A stage has no time or title field. A note such as "09:30 Museum" plus
/// further lines supplies them, and a linked place supplies the title.
({String time, String title, String detail}) travelStopText(Json stage) {
  final note = (stage['note'] ?? '').toString().trim();
  final match = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)(?=\s|$)').firstMatch(note);
  final time = match == null
      ? ''
      : '${match.group(1)!.padLeft(2, '0')}:${match.group(2)}';
  final text = note.substring(match?.end ?? 0).trim();
  final place = (stage['placeName'] ?? '').toString().trim();
  if (place.isNotEmpty) return (time: time, title: place, detail: text);
  final [title, ...rest] = text.split('\n');
  return (time: time, title: title.trim(), detail: rest.join('\n').trim());
}

class _TravelItineraryScreenState extends State<TravelItineraryScreen> {
  late final TravelTrips _trips = TravelTrips(widget.api);
  late int _tab = widget.initialTab.clamp(0, 2);
  late String _day = _days.contains(_today) ? _today : _days.firstOrNull ?? '';
  final _today = DateTime.now().toIso8601String().substring(0, 10);
  List<Json> _stages = [], _notes = [];
  bool _busy = true, _failed = false;

  /// Trip days, plus days that still hold stops after the dates changed.
  List<String> get _days {
    final start = DateTime.tryParse('${widget.trip['startDate']}T00:00Z');
    final end = DateTime.tryParse('${widget.trip['endDate']}T00:00Z');
    return {
      if (start != null && end != null)
        for (var i = 0; i <= end.difference(start).inDays && i < 366; i++)
          DateTime.utc(
            start.year,
            start.month,
            start.day + i,
          ).toIso8601String().substring(0, 10),
      for (final stage in _stages) '${stage['day']}',
    }.toList()..sort();
  }

  List<Json> get _dayStages {
    final rows = _stages.where((s) => s['day'] == _day).toList();
    // Stops without a time go last.
    String order(Json s) {
      final time = travelStopText(s).time;
      return '${time.isEmpty ? '99' : time} ${s['id']}';
    }

    return rows..sort((a, b) => order(a).compareTo(order(b)));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final [stages, notes] = await Future.wait([
        _trips.stages(widget.trip),
        _trips.notes(),
      ]);
      if (!mounted) return;
      setState(() {
        _stages = stages;
        final days = _days;
        if (!days.contains(_day)) _day = days.firstOrNull ?? '';
        // The journal belongs to the user, so keep the days of this trip.
        _notes = notes.where((n) => days.contains(n['day'])).toList()
          ..sort((a, b) => '${b['day']}'.compareTo('${a['day']}'));
      });
    } catch (_) {
      // Rows from an earlier load stay visible under the notice.
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editStage([Json? stage]) async {
    final reload = await _trips.editStage(
      context,
      widget.trip,
      stage ?? {'day': _day},
    );
    if (reload && mounted) await _load();
  }

  Future<void> _editNote([Json? note]) async {
    final day = _days.contains(_today) ? _today : _day;
    final reload = await _trips.editNote(
      context,
      widget.trip,
      note ?? {'day': day},
    );
    if (reload && mounted) await _load();
  }

  Future<void> _deleteStage(Json stage) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'profile.travelStopDelete')),
        content: Text(travelStopText(stage).title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr(context, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr(context, 'profile.travelStopDelete')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await _trips.deleteStage(widget.trip, stage);
      if (mounted) await _load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'profile.tripWriteFailed'))),
      );
    }
  }

  String _shortDay(String day) {
    final date = DateTime.tryParse(day);
    return date == null
        ? ''
        : MaterialLocalizations.of(context).formatShortMonthDay(date);
  }

  String _dayLabel(String day) => tr(
    context,
    'profile.travelDayN',
  ).replaceAll('{n}', '${_days.indexOf(day) + 1}');

  @override
  Widget build(BuildContext context) {
    final tabs = [
      tr(context, 'travelHub.itinerary'),
      tr(context, 'travelHub.docs'),
      tr(context, 'travelHub.journal'),
    ];
    return Scaffold(
      key: const ValueKey('travel-itinerary-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: '${widget.trip['title'] ?? ''}',
      ),
      bottomNavigationBar: _tab == 1
          ? null
          : SovoBottomBar(
              child: FilledButton.icon(
                key: const ValueKey('travel-plan-add'),
                onPressed: _tab == 0 ? _editStage : _editNote,
                icon: AppIcon(
                  _tab == 0 ? LucideIcons.plus : LucideIcons.pencil,
                  size: SocoTokens.iconSm,
                ),
                label: Text(
                  tr(
                    context,
                    _tab == 0 ? 'travelHub.addStop' : 'travelHub.addJournal',
                  ),
                ),
              ),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
            child: SovoSegmented(
              items: tabs.asMap(),
              value: _tab,
              onChanged: (i) => setState(() => _tab = i),
              itemKey: (i) => ValueKey('travel-plan-tab-$i'),
            ),
          ),
          if (_busy && _tab != 1) const LinearProgressIndicator(),
          Expanded(
            child: _tab == 1
                ? TripDocumentsPanel(api: widget.api, trip: widget.trip)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      children: [
                        if (_failed) ...[
                          _message('travelHub.planFailed'),
                          Center(
                            child: TextButton(
                              onPressed: _load,
                              child: Text(tr(context, 'common.retry')),
                            ),
                          ),
                        ],
                        ...(_tab == 0 ? _itinerary() : _journal()),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _message(String key) => Padding(
    padding: const EdgeInsets.all(SocoTokens.space4),
    child: Text(
      tr(context, key),
      textAlign: TextAlign.center,
      style: TextStyle(color: context.sovo.text2),
    ),
  );

  List<Widget> _itinerary() {
    final stages = _dayStages;
    final timed = stages.any((s) => travelStopText(s).time.isNotEmpty);
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final day in _days)
              Padding(
                padding: const EdgeInsets.only(right: SocoTokens.space2),
                child: ChoiceChip(
                  key: ValueKey('travel-day-$day'),
                  label: Text(_dayLabel(day)),
                  selected: _day == day,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _day = day),
                ),
              ),
          ],
        ),
      ),
      if (_day.isNotEmpty)
        SovoSectionTitle(
          [
            _shortDay(_day),
            if (stages.isNotEmpty)
              tr(
                context,
                'travelHub.stopCount',
              ).replaceAll('{n}', '${stages.length}'),
          ].join(' · '),
        ),
      if (stages.isNotEmpty)
        SovoCard(
          child: Column(
            children: [for (final stage in stages) _stageRow(stage, timed)],
          ),
        )
      else if (!_busy && !_failed)
        _message('travelHub.emptyDay'),
    ];
  }

  Widget _stageRow(Json stage, bool timed) {
    final stop = travelStopText(stage);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: SocoTokens.space3),
      child: Row(
        children: [
          if (timed)
            SizedBox(
              width:
                  46 *
                  MediaQuery.textScalerOf(context).scale(SocoTokens.label) /
                  SocoTokens.label,
              child: Text(
                stop.time,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                  color: context.sovo.text2,
                ),
              ),
            ),
          Expanded(
            child: SovoRow(
              key: ValueKey('travel-stop-${stage['id']}'),
              icon: LucideIcons.mapPin,
              color: SovoTileColors.sky,
              title: stop.title.isEmpty
                  ? tr(context, 'profile.travelStop')
                  : stop.title,
              subtitle: stop.detail,
              onTap: () => _editStage(stage),
              trailing: IconButton(
                tooltip: tr(context, 'profile.travelStopDelete'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                ),
                onPressed: () => _deleteStage(stage),
                icon: AppIcon(
                  LucideIcons.trash2,
                  color: context.sovo.text3,
                  size: SocoTokens.iconMd,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _journal() => [
    if (_notes.isEmpty && !_busy && !_failed)
      _message('travelHub.emptyJournal'),
    for (final note in _notes)
      Padding(
        padding: const EdgeInsets.only(bottom: SocoTokens.space3),
        child: SovoCard(
          child: InkWell(
            key: ValueKey('travel-note-${note['id']}'),
            onTap: () => _editNote(note),
            child: Padding(
              padding: const EdgeInsets.all(SocoTokens.space4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${_dayLabel('${note['day']}')} · ${_shortDay('${note['day']}')}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.sovo.text,
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  Text(
                    '${note['note'] ?? ''}',
                    style: TextStyle(
                      fontSize: SocoTokens.body,
                      height: 1.4,
                      color: context.sovo.text2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
  ];
}
