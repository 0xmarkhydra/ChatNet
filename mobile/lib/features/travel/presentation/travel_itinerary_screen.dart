import 'package:flutter/material.dart';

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
      backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
      appBar: AppBar(
        backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.tripTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      floatingActionButton: _tab == 1
          ? null
          : FloatingActionButton.extended(
              onPressed: _tab == 0 ? _addStop : _addJournal,
              icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconSm),
              label: Text(
                tr(
                  context,
                  _tab == 0 ? 'travelHub.addStop' : 'travelHub.addJournal',
                ),
              ),
            ),
      body: Column(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: dark ? SocoDarkColors.line : colors.outlineVariant,
                ),
              ),
            ),
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    child: InkWell(
                      key: ValueKey('travel-plan-tab-$i'),
                      onTap: () => setState(() => _tab = i),
                      child: Container(
                        height: SocoTokens.touch,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _tab == i ? accent : Colors.transparent,
                              width: _tab == i ? 2 : 0,
                            ),
                          ),
                        ),
                        child: Text(
                          tabs[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: SocoTokens.body,
                            fontWeight: _tab == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _tab == i
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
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
        for (final stop in dayStops)
          Container(
            margin: const EdgeInsets.only(bottom: SocoTokens.space2),
            padding: const EdgeInsets.all(SocoTokens.space3),
            decoration: BoxDecoration(
              color: dark ? SocoDarkColors.surface : colors.surface,
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              border: Border.all(
                color: stop.done
                    ? accent.withValues(alpha: 0.45)
                    : (dark ? SocoDarkColors.line : colors.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    stop.time,
                    style: TextStyle(
                      fontSize: SocoTokens.label,
                      fontWeight: FontWeight.w800,
                      color: stop.done ? accent : colors.onSurface,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stop.title,
                        style: TextStyle(
                          fontSize: SocoTokens.body,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                          decoration: stop.done
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (stop.note.isNotEmpty)
                        Text(
                          stop.note,
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'travelHub.toggleDone'),
                  onPressed: () => setState(() => stop.done = !stop.done),
                  icon: AppIcon(
                    stop.done ? LucideIcons.circleCheck : LucideIcons.circle,
                    color: stop.done
                        ? (dark
                              ? SocoDarkColors.emeraldText
                              : SocoTokens.emerald)
                        : colors.onSurfaceVariant,
                    size: SocoTokens.iconMd,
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
      for (final doc in _docs)
        Container(
          margin: const EdgeInsets.only(bottom: SocoTokens.space2),
          padding: const EdgeInsets.all(SocoTokens.space3),
          decoration: BoxDecoration(
            color: dark ? SocoDarkColors.surface : colors.surface,
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            border: Border.all(
              color: dark ? SocoDarkColors.line : colors.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: SocoTokens.touch,
                height: SocoTokens.touch,
                decoration: BoxDecoration(
                  color: dark
                      ? SocoDarkColors.accentSoft
                      : colors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                ),
                child: Center(
                  child: AppIcon(doc.icon, color: accent, size: 20),
                ),
              ),
              const SizedBox(width: SocoTokens.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      doc.meta,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: dark
                      ? SocoDarkColors.surfaceSoft
                      : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SocoTokens.space2,
                    vertical: SocoTokens.space1,
                  ),
                  child: Text(
                    doc.code,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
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
        Container(
          margin: const EdgeInsets.only(bottom: SocoTokens.space3),
          padding: const EdgeInsets.all(SocoTokens.space4),
          decoration: BoxDecoration(
            color: dark ? SocoDarkColors.surface : colors.surface,
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            border: Border.all(
              color: dark ? SocoDarkColors.line : colors.outlineVariant,
            ),
          ),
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
