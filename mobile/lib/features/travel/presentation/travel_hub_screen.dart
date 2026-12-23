import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../interpretation/presentation/interpretation_screen.dart';
import '../../profile/presentation/travel_passport_summary_screen.dart';
import 'travel_expenses_screen.dart';
import 'travel_itinerary_screen.dart';
import 'travel_safety_screen.dart';

/// TV-01 Sovo Travel Hub uniting itinerary, offline docs, journal,
/// multi-currency expenses, utilities, safety packs, and passport.
class TravelHubScreen extends StatefulWidget {
  const TravelHubScreen({
    super.key,
    required this.api,
    this.tripTitle = 'Tokyo — Kamakura 2026',
    this.destination = 'Tokyo, JP',
  });

  final Api api;
  final String tripTitle;
  final String destination;

  @override
  State<TravelHubScreen> createState() => _TravelHubScreenState();
}

class _TravelHubScreenState extends State<TravelHubScreen> {
  @override
  Widget build(BuildContext context) {
    final tokyoNow = DateTime.now().toUtc().add(const Duration(hours: 9));
    final clock =
        '${tokyoNow.hour.toString().padLeft(2, '0')}:${tokyoNow.minute.toString().padLeft(2, '0')}';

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
        bodyHeight: 104,
        body: SkyHeadline(
          title: widget.destination,
          caption: '$clock (UTC+9) · ${widget.tripTitle}',
          pills: const [
            (LucideIcons.banknote, '1 JPY ≈ 168đ'),
            (LucideIcons.languages, 'JA ↔ VI'),
            (LucideIcons.siren, 'SOS 110'),
          ],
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
                () => push(TravelItineraryScreen(tripTitle: widget.tripTitle)),
              ),
              quickTile(
                LucideIcons.wallet,
                tr(context, 'travelHub.expenses'),
                SovoTileColors.teal,
                () => push(const TravelExpensesScreen()),
              ),
              quickTile(
                LucideIcons.shieldAlert,
                tr(context, 'travelHub.safety'),
                SovoTileColors.orange,
                () => push(const TravelSafetyScreen()),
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
                  subtitle: widget.tripTitle,
                  onTap: () =>
                      push(TravelItineraryScreen(tripTitle: widget.tripTitle)),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-docs'),
                  icon: LucideIcons.ticket,
                  color: SovoTileColors.violet,
                  title: tr(context, 'travelHub.docs'),
                  subtitle: 'JL070 · Hotel · JR Pass',
                  onTap: () => push(
                    TravelItineraryScreen(
                      tripTitle: widget.tripTitle,
                      initialTab: 1,
                    ),
                  ),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-journal'),
                  icon: LucideIcons.bookOpen,
                  color: SovoTileColors.amber,
                  title: tr(context, 'travelHub.journal'),
                  subtitle: widget.destination,
                  onTap: () => push(
                    TravelItineraryScreen(
                      tripTitle: widget.tripTitle,
                      initialTab: 2,
                    ),
                  ),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-expenses'),
                  icon: LucideIcons.wallet,
                  color: SovoTileColors.teal,
                  title: tr(context, 'travelHub.expenses'),
                  subtitle: 'JPY · USD · KRW · VND',
                  onTap: () => push(const TravelExpensesScreen()),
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
                  onTap: () =>
                      push(const TravelExpensesScreen(initialUtilities: true)),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-safety'),
                  icon: LucideIcons.shieldAlert,
                  color: SovoTileColors.red,
                  title: tr(context, 'travelHub.safety'),
                  subtitle: tr(context, 'travelHub.offlinePacks'),
                  onTap: () => push(const TravelSafetyScreen()),
                ),
                SovoRow(
                  key: const ValueKey('travel-hub-passport'),
                  icon: LucideIcons.globe,
                  color: SovoTileColors.slate,
                  title: tr(context, 'profile.travelPassport'),
                  subtitle: tr(context, 'travel.overview'),
                  onTap: () =>
                      push(TravelPassportSummaryScreen(api: widget.api)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
