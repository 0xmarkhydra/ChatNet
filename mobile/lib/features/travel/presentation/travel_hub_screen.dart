import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../interpretation/interpretation.dart';
import '../../profile/profile.dart';
import 'travel_expenses_screen.dart';
import 'travel_itinerary_screen.dart';
import 'travel_safety_screen.dart';

/// TV-01 Sovo Travel Hub uniting itinerary, docs, journal, expenses,
/// utilities, safety, and passport around the user's own trip.
class TravelHubScreen extends StatefulWidget {
  const TravelHubScreen({super.key, required this.api});

  final Api api;

  @override
  State<TravelHubScreen> createState() => _TravelHubScreenState();
}

/// The trip to show: under way first (the one marked current wins), then the
/// nearest upcoming one. Finished trips stay in the full list.
Json? travelHubTrip(List<Json> trips, String today) {
  String day(Json trip, String key) => (trip[key] ?? '').toString();
  final open = trips.where((t) => day(t, 'endDate').compareTo(today) >= 0);
  final active =
      open.where((t) => day(t, 'startDate').compareTo(today) <= 0).toList()
        ..sort((a, b) {
          final current =
              (b['current'] == true ? 1 : 0) - (a['current'] == true ? 1 : 0);
          return current != 0
              ? current
              : day(b, 'startDate').compareTo(day(a, 'startDate'));
        });
  if (active.isNotEmpty) return active.first;
  final upcoming = open.toList()
    ..sort((a, b) => day(a, 'startDate').compareTo(day(b, 'startDate')));
  return upcoming.firstOrNull;
}

class _TravelHubScreenState extends State<TravelHubScreen> {
  late final TravelTrips _trips = TravelTrips(widget.api);
  Json? _trip;
  bool _busy = true, _failed = false;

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
      final rows = await _trips.trips();
      if (!mounted) return;
      final today = DateTime.now().toIso8601String().substring(0, 10);
      setState(() => _trip = travelHubTrip(rows, today));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPlan(int tab) async {
    if (_busy) return;
    final trip = _trip;
    if (trip == null) {
      if (_failed || await _trips.create(context)) await _load();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TravelItineraryScreen(api: widget.api, trip: trip, initialTab: tab),
      ),
    );
  }

  /// Costs belong to a trip, so create one first when there is none.
  Future<void> _openExpenses() async {
    if (_busy) return;
    final trip = _trip;
    if (trip == null) {
      if (_failed || await _trips.create(context)) await _load();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelExpensesScreen(api: widget.api, trip: trip),
      ),
    );
  }

  Future<void> _openAllTrips() async {
    await _trips.openAll(context);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final title = (trip?['title'] ?? '').toString();
    final destination = (trip?['destination'] ?? '').toString();
    final local = MaterialLocalizations.of(context);
    final dates = [
      for (final key in ['startDate', 'endDate'])
        if (DateTime.tryParse((trip?[key] ?? '').toString()) case final date?)
          local.formatShortMonthDay(date),
    ].join(' – ');
    final planHint = trip != null
        ? title
        : _busy
        ? tr(context, 'common.loading')
        : tr(
            context,
            _failed ? 'travelHub.loadFailed' : 'travelHub.noTripHint',
          );

    void push(Widget screen) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));

    Widget quickTile(
      IconData icon,
      String label,
      Color color,
      VoidCallback onTap,
    ) => Expanded(
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: SocoTokens.space2),
            child: Column(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                  ),
                  child: AppIcon(
                    icon,
                    color: Colors.white,
                    size: SocoTokens.iconLg,
                  ),
                ),
                const SizedBox(height: SocoTokens.space2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w600,
                    color: context.sovo.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      key: const ValueKey('travel-hub-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travelHub.title'),
        bodyHeight: 72,
        body: SkyHeadline(
          title: trip != null
              ? (destination.isEmpty ? title : destination)
              : _busy || _failed
              ? tr(context, 'profile.travelTrips')
              : tr(context, 'travelHub.noTrip'),
          caption: trip != null
              ? [
                  if (destination.isNotEmpty) title,
                  dates,
                ].where((part) => part.isNotEmpty).join(' · ')
              : planHint,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          SocoTokens.space2,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        children: [
          Row(
            children: [
              quickTile(
                LucideIcons.languages,
                tr(context, 'calls.ambientTab'),
                SovoTileColors.blue,
                () => push(
                  InterpretationScreen(
                    api: widget.api,
                    visible: true,
                    standalone: true,
                  ),
                ),
              ),
              quickTile(
                LucideIcons.calendarDays,
                tr(context, 'travelHub.itinerary'),
                SovoTileColors.violet,
                () => _openPlan(0),
              ),
              quickTile(
                LucideIcons.wallet,
                tr(context, 'travelHub.expenses'),
                SovoTileColors.teal,
                _openExpenses,
              ),
              quickTile(
                LucideIcons.shieldAlert,
                tr(context, 'travelHub.safety'),
                SovoTileColors.orange,
                () => push(TravelSafetyScreen(api: widget.api, trip: _trip)),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  key: const ValueKey('travel-hub-itinerary'),
                  icon: LucideIcons.route,
                  title: tr(context, 'travelHub.itinerary'),
                  subtitle: planHint,
                  onTap: () => _openPlan(0),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-docs'),
                  icon: LucideIcons.ticket,
                  color: SovoTileColors.violet,
                  title: tr(context, 'travelHub.docs'),
                  subtitle: planHint,
                  onTap: () => _openPlan(1),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-journal'),
                  icon: LucideIcons.bookOpen,
                  color: SovoTileColors.amber,
                  title: tr(context, 'travelHub.journal'),
                  subtitle: planHint,
                  onTap: () => _openPlan(2),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-trips'),
                  icon: LucideIcons.briefcase,
                  color: SovoTileColors.sky,
                  title: tr(context, 'profile.travelTrips'),
                  subtitle: tr(context, 'profile.travelViewAll'),
                  onTap: _openAllTrips,
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-expenses'),
                  icon: LucideIcons.wallet,
                  color: SovoTileColors.teal,
                  title: tr(context, 'travelHub.expenses'),
                  subtitle: planHint,
                  onTap: _openExpenses,
                ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  key: const ValueKey('travel-hub-utilities'),
                  icon: LucideIcons.calculator,
                  color: SovoTileColors.sky,
                  title: tr(context, 'travelHub.utilities'),
                  subtitle: tr(context, 'travelHub.converter'),
                  onTap: () => push(
                    TravelExpensesScreen(
                      api: widget.api,
                      trip: _trip,
                      initialUtilities: true,
                    ),
                  ),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-safety'),
                  icon: LucideIcons.shieldAlert,
                  color: SovoTileColors.red,
                  title: tr(context, 'travelHub.safety'),
                  subtitle: tr(context, 'safety.hubHint'),
                  onTap: () =>
                      push(TravelSafetyScreen(api: widget.api, trip: _trip)),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-passport'),
                  icon: LucideIcons.globe,
                  color: SovoTileColors.slate,
                  title: tr(context, 'profile.travelPassport'),
                  subtitle: tr(context, 'travel.overview'),
                  onTap: () {
                    final api = widget.api;
                    push(
                      TravelPassportSummaryScreen(
                        api: api,
                        travelHubBuilder: (_) => TravelHubScreen(api: api),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
