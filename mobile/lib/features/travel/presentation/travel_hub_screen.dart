import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_dark_theme.dart';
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
  bool _travelMode = true;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final tokyoNow = DateTime.now().toUtc().add(const Duration(hours: 9));
    final clock =
        '${tokyoNow.hour.toString().padLeft(2, '0')}:${tokyoNow.minute.toString().padLeft(2, '0')}';

    void push(Widget screen) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));

    Widget quickTile({
      required IconData icon,
      required String label,
      required Color color,
      required VoidCallback onTap,
    }) => Expanded(
      child: Material(
        color: dark ? SocoDarkColors.surface : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          side: BorderSide(
            color: dark ? SocoDarkColors.line : colors.outlineVariant,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: SocoTokens.space3,
              horizontal: SocoTokens.space1,
            ),
            child: Column(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: dark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  ),
                  child: Center(child: AppIcon(icon, color: color, size: 19)),
                ),
                const SizedBox(height: SocoTokens.space2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Widget moduleRow({
      required Key key,
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: SocoTokens.space2),
      child: Material(
        color: dark ? SocoDarkColors.surface : colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          side: BorderSide(
            color: dark ? SocoDarkColors.line : colors.outlineVariant,
          ),
        ),
        child: ListTile(
          key: key,
          onTap: onTap,
          leading: Container(
            width: SocoTokens.controlMd,
            height: SocoTokens.controlMd,
            decoration: BoxDecoration(
              color: color.withValues(alpha: dark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
            ),
            child: Center(child: AppIcon(icon, color: color, size: 20)),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: colors.onSurfaceVariant,
            ),
          ),
          trailing: AppIcon(
            LucideIcons.chevronRight,
            color: colors.onSurfaceVariant,
            size: 18,
          ),
        ),
      ),
    );

    return Scaffold(
      key: const ValueKey('travel-hub-screen'),
      backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
      appBar: AppBar(
        backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          tr(context, 'travelHub.title'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: SocoTokens.space3),
            child: ActionChip(
              avatar: AppIcon(
                LucideIcons.plane,
                size: 14,
                color: _travelMode
                    ? (dark ? SocoDarkColors.emeraldText : SocoTokens.emerald)
                    : colors.onSurfaceVariant,
              ),
              label: Text(
                _travelMode ? 'ON' : 'OFF',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: () => setState(() => _travelMode = !_travelMode),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          Container(
            padding: const EdgeInsets.all(SocoTokens.space4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0F172A),
                  Color(0xFF1D4ED8),
                  Color(0xFF6D28D9),
                ],
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.destination,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: SocoTokens.display,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: SocoTokens.space1),
                Text(
                  '$clock (UTC+9) · ${widget.tripTitle}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: SocoTokens.label,
                  ),
                ),
                const SizedBox(height: SocoTokens.space3),
                Wrap(
                  spacing: SocoTokens.space2,
                  runSpacing: SocoTokens.space2,
                  children: [
                    _pill('1 JPY ≈ 168đ'),
                    _pill('JA ↔ VI'),
                    _pill('SOS: 110'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Row(
            children: [
              quickTile(
                icon: LucideIcons.languages,
                label: tr(context, 'calls.ambientTab'),
                color: accent,
                onTap: () =>
                    push(InterpretationScreen(api: widget.api, visible: true)),
              ),
              const SizedBox(width: SocoTokens.space2),
              quickTile(
                icon: LucideIcons.calendarDays,
                label: tr(context, 'travelHub.itinerary'),
                color: dark ? SocoDarkColors.violet : const Color(0xFF7C3AED),
                onTap: () =>
                    push(TravelItineraryScreen(tripTitle: widget.tripTitle)),
              ),
              const SizedBox(width: SocoTokens.space2),
              quickTile(
                icon: LucideIcons.wallet,
                label: tr(context, 'travelHub.expenses'),
                color: dark ? SocoDarkColors.emeraldText : SocoTokens.emerald,
                onTap: () => push(const TravelExpensesScreen()),
              ),
              const SizedBox(width: SocoTokens.space2),
              quickTile(
                icon: LucideIcons.siren,
                label: tr(context, 'travelHub.safety'),
                color: dark ? SocoDarkColors.reactionLike : SocoTokens.danger,
                onTap: () => push(const TravelSafetyScreen()),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space4),
          moduleRow(
            key: const ValueKey('travel-hub-itinerary'),
            icon: LucideIcons.calendarDays,
            color: accent,
            title: tr(context, 'travelHub.itinerary'),
            subtitle: widget.tripTitle,
            onTap: () =>
                push(TravelItineraryScreen(tripTitle: widget.tripTitle)),
          ),
          moduleRow(
            key: const ValueKey('travel-hub-docs'),
            icon: LucideIcons.ticket,
            color: dark ? SocoDarkColors.violet : const Color(0xFF7C3AED),
            title: tr(context, 'travelHub.docs'),
            subtitle: 'JL070 · Hotel · JR Pass',
            onTap: () => push(
              TravelItineraryScreen(tripTitle: widget.tripTitle, initialTab: 1),
            ),
          ),
          moduleRow(
            key: const ValueKey('travel-hub-journal'),
            icon: LucideIcons.bookOpen,
            color: dark ? SocoDarkColors.orangeText : const Color(0xFFD97706),
            title: tr(context, 'travelHub.journal'),
            subtitle: widget.destination,
            onTap: () => push(
              TravelItineraryScreen(tripTitle: widget.tripTitle, initialTab: 2),
            ),
          ),
          moduleRow(
            key: const ValueKey('travel-hub-expenses'),
            icon: LucideIcons.wallet,
            color: dark ? SocoDarkColors.emeraldText : SocoTokens.emerald,
            title: tr(context, 'travelHub.expenses'),
            subtitle: 'JPY · USD · KRW · VND',
            onTap: () => push(const TravelExpensesScreen()),
          ),
          moduleRow(
            key: const ValueKey('travel-hub-utilities'),
            icon: LucideIcons.calculator,
            color: accent,
            title: tr(context, 'travelHub.utilities'),
            subtitle: tr(context, 'travelHub.converter'),
            onTap: () =>
                push(const TravelExpensesScreen(initialUtilities: true)),
          ),
          moduleRow(
            key: const ValueKey('travel-hub-safety'),
            icon: LucideIcons.shieldAlert,
            color: dark ? SocoDarkColors.reactionLike : SocoTokens.danger,
            title: tr(context, 'travelHub.safety'),
            subtitle: tr(context, 'travelHub.offlinePacks'),
            onTap: () => push(const TravelSafetyScreen()),
          ),
          moduleRow(
            key: const ValueKey('travel-hub-passport'),
            icon: LucideIcons.globe,
            color: accent,
            title: tr(context, 'profile.travelPassport'),
            subtitle: tr(context, 'travel.overview'),
            onTap: () => push(TravelPassportSummaryScreen(api: widget.api)),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space3,
        vertical: SocoTokens.space1,
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: SocoTokens.caption,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
