import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// TV-05 Itinerary, TV-06 Offline Documents & TV-07 Journey Journal.
class TravelItineraryScreen extends StatefulWidget {
  const TravelItineraryScreen({
    super.key,
    required this.tripTitle,
    this.initialTab = 0,
  });

  final String tripTitle;
  final int initialTab;

  @override
  State<TravelItineraryScreen> createState() => _TravelItineraryScreenState();
}

class _StopItem {
  _StopItem({
    required this.time,
    required this.title,
    required this.note,
    required this.day,
    this.done = false,
  });
  final String time;
  final String title;
  final String note;
  final int day;
  bool done;
}

class _DocItem {
  const _DocItem({
    required this.title,
    required this.meta,
    required this.code,
    required this.icon,
  });
  final String title;
  final String meta;
  final String code;
  final IconData icon;
}

class _JournalItem {
  const _JournalItem({
    required this.time,
    required this.place,
    required this.note,
  });
  final String time;
  final String place;
  final String note;
}

class _TravelItineraryScreenState extends State<TravelItineraryScreen> {
  late int _tab = widget.initialTab.clamp(0, 2);
  int _selectedDay = 3;

  final List<_StopItem> _stops = [
    _StopItem(
      day: 1,
      time: '14:00',
      title: 'Haneda → Shibuya',
      note: 'Narita / Haneda Express · 45m',
      done: true,
    ),
    _StopItem(
      day: 2,
      time: '10:00',
      title: 'Meiji Jingu & Harajuku',
      note: 'Morning walk & coffee',
      done: true,
    ),
    _StopItem(
      day: 3,
      time: '07:45',
      title: 'Shibuya Station → Kamakura',
      note: 'JR Shonan-Shinjuku · 56m · 950 JPY',
      done: true,
    ),
    _StopItem(
      day: 3,
      time: '09:30',
      title: 'Kotoku-in Great Buddha',
      note: 'Ticket 300 JPY · 15°C sunny',
      done: true,
    ),
    _StopItem(
      day: 3,
      time: '12:15',
      title: 'Lunch · Shirasu-don',
      note: 'Komachi-dori seaside',
    ),
    _StopItem(
      day: 3,
      time: '14:30',
      title: 'Enoden Line & Enoshima',
      note: 'Slam Dunk crossing & sunset',
    ),
    _StopItem(
      day: 4,
      time: '18:30',
      title: 'Shibuya Sky Observation Deck',
      note: 'Reserved slot · #SS-204',
    ),
  ];

  final List<_DocItem> _docs = [
    const _DocItem(
      title: 'Flight JL070 (SGN → HND)',
      meta: 'Terminal 3 · Seat 21A',
      code: 'JL-7084A',
      icon: LucideIcons.plane,
    ),
    const _DocItem(
      title: 'Shibuya Stream Excel Hotel',
      meta: 'Check-in 15:00 · 4 nights',
      code: 'BK-9921',
      icon: LucideIcons.bedDouble,
    ),
    const _DocItem(
      title: 'JR East Pass (5 Days)',
      meta: 'Active · QR cached locally',
      code: 'JR-55102',
      icon: LucideIcons.trainFront,
    ),
    const _DocItem(
      title: 'Travel Insurance',
      meta: 'Policy PDF saved on device',
      code: 'INS-4429',
      icon: LucideIcons.shieldCheck,
    ),
  ];

  final List<_JournalItem> _journal = [
    const _JournalItem(
      time: 'Day 2 · 17:40',
      place: 'Shibuya Crossing',
      note:
          'First winter evening in Tokyo. Clear sky and warm ramen right after.',
    ),
    const _JournalItem(
      time: 'Day 3 · 09:50',
      place: 'Kamakura',
      note: 'Quiet morning breeze near Kotoku-in before the crowd arrived.',
    ),
  ];

  Future<void> _addStop() async {
    final created = await showDialog<_StopItem>(
      context: context,
      builder: (_) => _AddStopDialog(day: _selectedDay),
    );
    if (created != null && mounted) {
      setState(() => _stops.add(created));
    }
  }

  Future<void> _addJournal() async {
    final entry = await showDialog<_JournalItem>(
      context: context,
      builder: (_) =>
          _AddJournalDialog(day: _selectedDay, fallbackPlace: widget.tripTitle),
    );
    if (entry != null && mounted) {
      setState(() => _journal.insert(0, entry));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final tabs = [
      tr(context, 'travelHub.itinerary'),
      tr(context, 'travelHub.docs'),
      tr(context, 'travelHub.journal'),
    ];
    return Scaffold(
      key: const ValueKey('travel-itinerary-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(scene: SkyScene.explore, title: widget.tripTitle),
      bottomNavigationBar: _tab == 1
          ? null
          : SovoBottomBar(
              child: FilledButton.icon(
                onPressed: _tab == 0 ? _addStop : _addJournal,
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
          Expanded(
            child: switch (_tab) {
              0 => _buildItinerary(dark, colors, accent),
              1 => _buildDocs(dark, colors, accent),
              _ => _buildJournal(dark, colors, accent),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildItinerary(bool dark, ColorScheme colors, Color accent) {
    final dayStops = _stops.where((s) => s.day == _selectedDay).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        SocoTokens.space4,
        SocoTokens.space3,
        SocoTokens.space4,
        96,
      ),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final day in [1, 2, 3, 4])
                Padding(
                  padding: const EdgeInsets.only(right: SocoTokens.space2),
                  child: ChoiceChip(
                    label: Text('${tr(context, 'travelHub.day')} $day'),
                    selected: _selectedDay == day,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _selectedDay = day),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        if (dayStops.isNotEmpty)
          SovoCard(
            child: Column(
              children: [
                for (final stop in dayStops)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: SocoTokens.space3,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46,
                          child: Text(
                            stop.time,
                            style: TextStyle(
                              fontSize: SocoTokens.label,
                              fontWeight: FontWeight.w600,
                              color: stop.done ? accent : context.sovo.text2,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SovoRow(
                            icon: LucideIcons.mapPin,
                            color: stop.done
                                ? SovoTileColors.teal
                                : SovoTileColors.sky,
                            title: stop.title,
                            subtitle: stop.note,
                            trailing: IconButton(
                              tooltip: tr(context, 'travelHub.toggleDone'),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                              ),
                              onPressed: () =>
                                  setState(() => stop.done = !stop.done),
                              icon: AppIcon(
                                stop.done
                                    ? LucideIcons.circleCheck
                                    : LucideIcons.circle,
                                color: stop.done
                                    ? (dark
                                          ? SocoDarkColors.emeraldText
                                          : SocoTokens.emerald)
                                    : context.sovo.text3,
                                size: SocoTokens.iconMd,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (dayStops.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: SocoTokens.space6),
            child: Text(
              tr(context, 'travelHub.emptyDay'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _buildDocs(bool dark, ColorScheme colors, Color accent) => ListView(
    padding: const EdgeInsets.all(SocoTokens.space4),
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: SocoTokens.space3),
        child: Text(
          tr(context, 'travelHub.localNote'),
          style: TextStyle(
            fontSize: SocoTokens.caption,
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
      SovoCard(
        child: Column(
          children: [
            for (final (index, doc) in _docs.indexed)
              SovoRow(
                icon: doc.icon,
                color: const [
                  SovoTileColors.blue,
                  SovoTileColors.violet,
                  SovoTileColors.teal,
                  SovoTileColors.slate,
                ][index % 4],
                title: doc.title,
                subtitle: doc.meta,
                value: doc.code,
              ),
          ],
        ),
      ),
    ],
  );

  Widget _buildJournal(bool dark, ColorScheme colors, Color accent) => ListView(
    padding: const EdgeInsets.fromLTRB(
      SocoTokens.space4,
      SocoTokens.space4,
      SocoTokens.space4,
      96,
    ),
    children: [
      for (final entry in _journal)
        Padding(
          padding: const EdgeInsets.only(bottom: SocoTokens.space3),
          child: SovoCard(
            padding: const EdgeInsets.all(SocoTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIcon(LucideIcons.mapPin, size: 14, color: accent),
                    const SizedBox(width: SocoTokens.space1),
                    Expanded(
                      child: Text(
                        entry.place,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      entry.time,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SocoTokens.space2),
                Text(
                  entry.note,
                  style: TextStyle(
                    fontSize: SocoTokens.body,
                    height: 1.4,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

class _AddStopDialog extends StatefulWidget {
  const _AddStopDialog({required this.day});
  final int day;

  @override
  State<_AddStopDialog> createState() => _AddStopDialogState();
}

class _AddStopDialogState extends State<_AddStopDialog> {
  final _timeCtrl = TextEditingController(text: '16:00');
  final _titleCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _timeCtrl.dispose();
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'travelHub.addStop')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _timeCtrl,
          decoration: InputDecoration(labelText: tr(context, 'travelHub.time')),
        ),
        const SizedBox(height: SocoTokens.space2),
        TextField(
          controller: _titleCtrl,
          decoration: InputDecoration(
            labelText: tr(context, 'travelHub.stopTitle'),
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        TextField(
          controller: _noteCtrl,
          decoration: InputDecoration(labelText: tr(context, 'travelHub.note')),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () {
          final title = _titleCtrl.text.trim();
          if (title.isEmpty) return;
          Navigator.pop(
            context,
            _StopItem(
              day: widget.day,
              time: _timeCtrl.text.trim().isEmpty
                  ? '16:00'
                  : _timeCtrl.text.trim(),
              title: title,
              note: _noteCtrl.text.trim(),
            ),
          );
        },
        child: Text(tr(context, 'common.save')),
      ),
    ],
  );
}

class _AddJournalDialog extends StatefulWidget {
  const _AddJournalDialog({required this.day, required this.fallbackPlace});
  final int day;
  final String fallbackPlace;

  @override
  State<_AddJournalDialog> createState() => _AddJournalDialogState();
}

class _AddJournalDialogState extends State<_AddJournalDialog> {
  final _placeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _placeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'travelHub.addJournal')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _placeCtrl,
          decoration: InputDecoration(
            labelText: tr(context, 'travelHub.place'),
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        TextField(
          controller: _noteCtrl,
          maxLines: 3,
          decoration: InputDecoration(labelText: tr(context, 'travelHub.note')),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () {
          final place = _placeCtrl.text.trim();
          final note = _noteCtrl.text.trim();
          if (place.isEmpty && note.isEmpty) return;
          final now = TimeOfDay.now();
          Navigator.pop(
            context,
            _JournalItem(
              time:
                  'Day ${widget.day} · ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
              place: place.isEmpty ? widget.fallbackPlace : place,
              note: note,
            ),
          );
        },
        child: Text(tr(context, 'common.save')),
      ),
    ],
  );
}
