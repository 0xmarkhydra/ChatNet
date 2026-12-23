import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../localization.dart';
import '../../travel/presentation/travel_hub_screen.dart';
import '../data/travel_passport_themes.dart';
import '../models/travel_badge_level.dart';
import 'screens/travel_badges_screen.dart';
import 'travel_badge_gallery.dart';
import 'widgets/profile_badge_row.dart';
import 'widgets/profile_trip_ticket.dart';
import 'widgets/travel_passport_theme_sheet.dart';

/// Owner-only, read-only summary styled after FigCraft DM-18c. This route
/// does not request location or change any passport visibility or trip data.
class TravelPassportSummaryScreen extends StatefulWidget {
  const TravelPassportSummaryScreen({super.key, required this.api});

  final Api api;

  @override
  State<TravelPassportSummaryScreen> createState() =>
      _TravelPassportSummaryScreenState();
}

class _TravelPassportSummaryScreenState
    extends State<TravelPassportSummaryScreen> {
  static const _badgeArt = <String, String>{
    'first_checkin': 'departure',
    'ten_provinces': 'vietnam',
    'all_vietnam': 'global',
    'three_countries': 'world',
    'five_shared_trips': 'departure',
    'east_asia': 'east',
    'ten_countries': 'world',
    'food': 'food',
    'global': 'global',
  };

  late Future<_TravelCounts?> _summary;
  bool _showBadges = false;

  @override
  void initState() {
    super.initState();
    _summary = _loadPassport(widget.api);
    restorePassportTheme(widget.api);
  }

  void _retry() {
    final pending = _loadPassport(widget.api);
    setState(() {
      _summary = pending;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      key: const ValueKey('travel-passport-summary'),
      backgroundColor: dark
          ? SocoDarkColors.canvas
          : theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          tr(context, 'profile.travelPassport'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            key: const ValueKey('passport-theme-open'),
            tooltip: 'Theme thẻ Passport',
            visualDensity: VisualDensity.compact,
            onPressed: () => showTravelPassportThemeSheet(context, widget.api),
            icon: AppIcon(
              LucideIcons.palette,
              size: 18,
              color: dark ? SocoDarkColors.accentText : colors.primary,
            ),
          ),
          if (MediaQuery.sizeOf(context).width >= 340 &&
              MediaQuery.textScalerOf(context).scale(14) < 19)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: dark
                        ? SocoDarkColors.surfaceSoft
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                    border: Border.all(
                      color: dark ? SocoDarkColors.line : colors.outlineVariant,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          LucideIcons.lock,
                          size: 12,
                          color: dark
                              ? SocoDarkColors.accentText
                              : colors.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          tr(context, 'feed.postCompose.private'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: dark
                                ? SocoDarkColors.accentText
                                : colors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Tooltip(
                message: tr(context, 'feed.postCompose.private'),
                child: AppIcon(
                  LucideIcons.lock,
                  size: 16,
                  color: dark ? SocoDarkColors.accentText : colors.primary,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<_TravelCounts?>(
          future: _summary,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final summary = snapshot.data;
            if (summary == null) {
              return LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tr(context, 'travel.summaryUnavailable'),
                              textAlign: TextAlign.center,
                            ),
                            if (snapshot.hasError) ...[
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: _retry,
                                child: Text(tr(context, 'common.retry')),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                _passportBookletHero(context, summary),
                if (summary.earned != null) ...[
                  const SizedBox(height: 14),
                  _underlineTabs(context, summary.badges!),
                ],
                const SizedBox(height: 14),
                if (_showBadges && summary.earned != null)
                  TravelBadgeGallery(
                    earned: summary.earned!,
                    levels: summary.levels,
                    preview:
                        widget.api.isDemo &&
                        widget.api.user['demoPassport'] != null,
                  )
                else ...[
                  if (summary.partial)
                    _statusBanner(
                      context,
                      LucideIcons.info,
                      tr(context, 'travel.summaryPartial'),
                    ),
                  if (!summary.hasGeography)
                    _statusBanner(
                      context,
                      LucideIcons.globe,
                      tr(context, 'travel.geographyUnavailable'),
                    ),
                  if (summary.current case final trip?) ...[
                    _currentTripCard(context, trip),
                    const SizedBox(height: 12),
                  ],
                  if (summary.trips != null || summary.badges != null) ...[
                    _statsCard(context, summary),
                    const SizedBox(height: 12),
                  ],
                  if (summary.earned != null && summary.earned!.isNotEmpty) ...[
                    _badgesPreviewCard(context, summary.earned!),
                    const SizedBox(height: 12),
                  ],
                  _travelHubEntryCard(context, summary.current),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppIcon(
                        LucideIcons.shieldCheck,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(context, 'travel.readOnly'),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _passportBookletHero(BuildContext context, _TravelCounts summary) {
    final displayName =
        widget.api.user['displayName']?.toString().trim().isNotEmpty == true
        ? widget.api.user['displayName'].toString().trim()
        : (widget.api.user['username']?.toString() ?? '');
    final username = widget.api.user['username']?.toString().trim() ?? '';
    final provincesText = summary.provinces == null
        ? null
        : (summary.total == null
              ? '${summary.provinces}'
              : '${summary.provinces} / ${summary.total}');
    final progress =
        summary.provinces != null && summary.total != null && summary.total! > 0
        ? (summary.provinces! / summary.total!).clamp(0.0, 1.0)
        : null;
    final pct = progress == null ? null : '${(progress * 100).round()}%';
    return ValueListenableBuilder<String>(
      valueListenable: passportThemeNotifier,
      builder: (context, themeId, _) {
        final theme = findTravelPassportTheme(themeId);
        final asset = theme.assetPath;
        return Container(
          decoration: BoxDecoration(
            gradient: asset == null
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF0B1224),
                      Color(0xFF162447),
                      Color(0xFF2E1E5C),
                    ],
                    stops: [0.0, 0.55, 1.0],
                  )
                : null,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: asset == null
                  ? Colors.white.withValues(alpha: 0.16)
                  : theme.accent.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (asset != null)
                Positioned.fill(
                  child: Image.asset(
                    asset,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Color(0xFF0B1224)),
                  ),
                ),
              if (asset != null)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0x660B1224),
                          const Color(0xB80B1224),
                          const Color(0xE0070B14),
                        ],
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIcon(
                          LucideIcons.globe,
                          size: 14,
                          color: asset == null ? Colors.white70 : theme.accent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            asset == null
                                ? 'SOVO DIGITAL PASSPORT'
                                : 'SOVO PASSPORT · ${theme.name.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                        if (username.isNotEmpty)
                          Flexible(
                            child: Text(
                              '@$username',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (summary.hasGeography) ...[
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final stack =
                              constraints.maxWidth < 260 ||
                              MediaQuery.textScalerOf(context).scale(14) >= 22;
                          final provinceTile = summary.provinces == null
                              ? null
                              : _heroMetricBox(
                                  valueKey: const ValueKey(
                                    'travel-summary-provinces',
                                  ),
                                  label: tr(context, 'travel.provinces'),
                                  value: provincesText!,
                                  trailing: pct,
                                  progress: progress,
                                );
                          final countryTile = summary.countries == null
                              ? null
                              : _heroMetricBox(
                                  valueKey: const ValueKey(
                                    'travel-summary-countries',
                                  ),
                                  label: tr(context, 'travel.countries'),
                                  value: '${summary.countries}',
                                );
                          final tiles = [?provinceTile, ?countryTile];
                          if (tiles.isEmpty) return const SizedBox.shrink();
                          if (stack || tiles.length == 1) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < tiles.length; i++) ...[
                                  if (i > 0) const SizedBox(height: 8),
                                  tiles[i],
                                ],
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: tiles[0]),
                              const SizedBox(width: 10),
                              Expanded(child: tiles[1]),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _heroMetricBox({
    required Key valueKey,
    required String label,
    required String value,
    String? trailing,
    double? progress,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.85),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                value,
                key: valueKey,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 6),
              Text(
                trailing,
                style: const TextStyle(
                  color: Color(0xFF7DD3FC),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
        if (progress != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.2),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFF38BDF8),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _underlineTabs(BuildContext context, int badgeCount) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: dark ? SocoDarkColors.line : colors.outlineVariant,
          ),
        ),
      ),
      child: Row(
        children: [
          for (final tab in [false, true])
            Expanded(
              child: InkWell(
                key: ValueKey(tab ? 'passport-badges' : 'passport-overview'),
                onTap: () => setState(() => _showBadges = tab),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: _showBadges == tab ? accent : Colors.transparent,
                        width: _showBadges == tab ? 2 : 0,
                      ),
                    ),
                  ),
                  child: Text(
                    tab
                        ? '${tr(context, 'travel.badges')} ($badgeCount)'
                        : tr(context, 'travel.overview'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: _showBadges == tab
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: _showBadges == tab
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _travelHubEntryCard(BuildContext context, Json? currentTrip) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final title = currentTrip?['title']?.toString().trim() ?? '';
    final destination = currentTrip?['destination']?.toString().trim() ?? '';
    return Material(
      color: dark ? SocoDarkColors.surface : colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: dark ? SocoDarkColors.line : colors.outlineVariant,
        ),
      ),
      child: ListTile(
        key: const ValueKey('passport-open-travel-hub'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: dark
                ? SocoDarkColors.accentSoft
                : colors.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: AppIcon(LucideIcons.compass, size: 20, color: accent),
          ),
        ),
        title: Text(
          tr(context, 'travelHub.title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: colors.onSurface,
          ),
        ),
        subtitle: Text(
          '${tr(context, 'travelHub.itinerary')} · ${tr(context, 'travelHub.expenses')} · ${tr(context, 'travelHub.safety')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
        trailing: AppIcon(
          LucideIcons.chevronRight,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TravelHubScreen(
              api: widget.api,
              tripTitle: title.isNotEmpty ? title : 'Tokyo — Kamakura 2026',
              destination: destination.isNotEmpty ? destination : 'Tokyo, JP',
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusBanner(BuildContext context, IconData icon, String message) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark ? SocoDarkColors.surfaceSoft : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        border: Border.all(
          color: dark ? SocoDarkColors.line : colors.outlineVariant,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(icon, size: 16, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _currentTripCard(BuildContext context, Json trip) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final title = trip['title']?.toString().trim() ?? '';
    final destination = trip['destination']?.toString().trim() ?? '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? SocoDarkColors.surface : colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark ? SocoDarkColors.line : colors.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: dark
                  ? SocoDarkColors.accentSoft
                  : colors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: AppIcon(
                LucideIcons.plane,
                size: 20,
                color: dark ? SocoDarkColors.accentText : colors.primary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color:
                        (dark ? SocoDarkColors.emeraldText : SocoTokens.emerald)
                            .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      tr(context, 'travel.current'),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: dark
                            ? SocoDarkColors.emeraldText
                            : SocoTokens.emerald,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  title.isNotEmpty ? title : destination,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                ),
                if (title.isNotEmpty && destination.isNotEmpty)
                  Text(
                    destination,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statsCard(BuildContext context, _TravelCounts summary) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final tileBg = dark ? SocoDarkColors.surfaceSoft : colors.surfaceContainer;
    Widget statTile({
      required Key valueKey,
      required IconData icon,
      required String label,
      required String value,
    }) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(
                icon,
                size: 16,
                color: dark ? SocoDarkColors.accentText : colors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  key: valueKey,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
    final tiles = [
      if (summary.trips case final count?)
        statTile(
          valueKey: const ValueKey('travel-summary-trips'),
          icon: LucideIcons.plane,
          label: tr(context, 'travel.sharedTrips'),
          value: '$count',
        ),
      if (summary.badges case final count?)
        statTile(
          valueKey: const ValueKey('travel-summary-badges'),
          icon: LucideIcons.award,
          label: tr(context, 'travel.badges'),
          value: '$count',
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? SocoDarkColors.surface : colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark ? SocoDarkColors.line : colors.outlineVariant,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack =
              constraints.maxWidth < 260 ||
              MediaQuery.textScalerOf(context).scale(14) >= 22;
          if (stack || tiles.length == 1) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  tiles[i],
                ],
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: tiles[0]),
              const SizedBox(width: 10),
              Expanded(child: tiles[1]),
            ],
          );
        },
      ),
    );
  }

  Widget _badgesPreviewCard(BuildContext context, Set<String> earned) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final items = earned.take(4).toList();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? SocoDarkColors.surface : colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark ? SocoDarkColors.line : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${tr(context, 'travel.badges')} (${earned.length})',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurfaceVariant,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('travel-summary-badges'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TravelBadgesScreen(api: widget.api),
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 36),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr(context, 'travel.badges'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    AppIcon(LucideIcons.chevronRight, size: 15, color: accent),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final id in items)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _showBadges = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          if (_badgeArt[id] != null)
                            Image.asset(
                              'assets/travel/${_badgeArt[id]}.png',
                              width: 52,
                              height: 52,
                              fit: BoxFit.contain,
                            )
                          else
                            CircleAvatar(
                              radius: 26,
                              backgroundColor: dark
                                  ? SocoDarkColors.accentSoft
                                  : colors.primary.withValues(alpha: 0.14),
                              child: AppIcon(
                                LucideIcons.award,
                                size: 24,
                                color: accent,
                              ),
                            ),
                          const SizedBox(height: 6),
                          Text(
                            tr(context, 'travel.$id'),
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TravelCounts {
  const _TravelCounts({
    required this.partial,
    required this.provinces,
    required this.total,
    required this.countries,
    required this.trips,
    required this.earned,
    required this.levels,
    required this.current,
  });

  factory _TravelCounts.fromResponse(Json response) {
    int? count(String field) {
      final value = response[field];
      return value is int && value >= 0 ? value : null;
    }

    final status = response['geographyStatus'];
    final showGeography = status == 'ready' || status == 'partial';
    final provinces = showGeography ? count('provincesVisited') : null;
    final total = count('provincesTotal');
    return _TravelCounts(
      partial: status == 'partial',
      provinces: provinces,
      total: provinces != null && total != null && total >= provinces
          ? total
          : null,
      countries: showGeography ? count('countriesCount') : null,
      trips: count('tripsCount'),
      earned: showGeography && response['badges'] is List
          ? (response['badges'] as List).whereType<String>().toSet()
          : null,
      levels: showGeography
          ? TravelBadgeLevel.parse(response['badgeLevels'])
          : const [],
      current: response['currentTrip'] is Json
          ? response['currentTrip'] as Json
          : null,
    );
  }

  final bool partial;
  final int? provinces;
  final int? total;
  final int? countries;
  final int? trips;
  final Set<String>? earned;
  final List<TravelBadgeLevel> levels;
  int? get badges => earned == null
      ? null
      : earned!.length + levels.where((badge) => badge.level > 0).length;
  final Json? current;

  bool get hasGeography => provinces != null || countries != null;
}

Future<_TravelCounts?> _loadPassport(Api api) async {
  final username = api.user['username']?.toString().trim() ?? '';
  if (username.isEmpty) return null;
  if (api.isDemo && api.user['demoPassport'] == null) return null;
  final result = api.isDemo
      ? object(api.user['demoPassport'])
      : object(
          await api.request(
            'GET',
            '/api/feed/travel/passports/${Uri.encodeComponent(username)}',
          ),
        );
  // Do not present a response for a different user as the owner's summary.
  if (result['isOwner'] != true) return null;
  return _TravelCounts.fromResponse(result);
}

class TravelPassportCard extends StatefulWidget {
  const TravelPassportCard({
    super.key,
    required this.api,
    required this.onOpen,
    this.homeCity = '',
    this.showDetails = false,
  });
  final Api api;
  final VoidCallback onOpen;

  /// Start of the route on the card; the country when the user has no city.
  final String homeCity;

  /// Adds the current trip and the earned badges below the card.
  final bool showDetails;
  @override
  State<TravelPassportCard> createState() => _TravelPassportCardState();
}

class _TravelPassportCardState extends State<TravelPassportCard> {
  late final _counts = _loadPassport(widget.api);

  @override
  void initState() {
    super.initState();
    restorePassportTheme(widget.api);
  }

  static (String, String) _routeCode(String place) {
    const codes = {
      'tokyo': 'NRT',
      'kamakura': 'NRT',
      'seoul': 'ICN',
      'bangkok': 'BKK',
      'đà nẵng': 'DAD',
      'da nang': 'DAD',
      'hà nội': 'HAN',
      'ha noi': 'HAN',
      'hanoi': 'HAN',
      'hồ chí minh': 'SGN',
      'ho chi minh': 'SGN',
      'sài gòn': 'SGN',
      'saigon': 'SGN',
    };
    final lower = place.toLowerCase();
    for (final entry in codes.entries) {
      if (lower.contains(entry.key)) return (entry.value, place);
    }
    final letters = place.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
    return (letters.length >= 3 ? letters.substring(0, 3) : 'TRV', place);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_TravelCounts?>(
    future: _counts,
    builder: (context, snapshot) {
      final counts = snapshot.data;
      final card = _card(counts);
      if (!widget.showDetails || counts == null) return card;
      final trip = counts.current;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card,
          if (trip != null) ...[
            const SizedBox(height: SocoTokens.space3),
            ProfileTripTicket(trip: trip, onTap: widget.onOpen),
          ],
          ProfileBadgeRow(
            codes: counts.earned ?? const {},
            onOpen: widget.onOpen,
          ),
        ],
      );
    },
  );

  Widget _card(_TravelCounts? counts) {
    final username = (widget.api.user['username']?.toString().trim() ?? 'user')
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '<');
    final year = DateTime.now().year;
    final mrz = 'P<VNM<<$username<<<SOVO<$year<<<<<';
    return ValueListenableBuilder<String>(
      valueListenable: passportThemeNotifier,
      builder: (context, themeId, _) {
        final passportTheme = findTravelPassportTheme(themeId);
        final asset = passportTheme.assetPath;
        final accent = asset == null ? SkyColors.gold : passportTheme.accent;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: asset == null
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF0A1128),
                      Color(0xFF141B4D),
                      Color(0xFF3A2380),
                    ],
                  )
                : null,
            border: Border.all(
              color: asset == null
                  ? const Color(0x33FFFFFF)
                  : accent.withValues(alpha: 0.45),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('profile-passport-open'),
              onTap: widget.onOpen,
              onLongPress: () =>
                  showTravelPassportThemeSheet(context, widget.api),
              child: Stack(
                children: [
                  if (asset != null)
                    Positioned.fill(
                      child: Image.asset(
                        asset,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const ColoredBox(color: Color(0xFF0B1224)),
                      ),
                    ),
                  if (asset != null)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              const Color(0x5A0B1224),
                              const Color(0xA80B1224),
                              const Color(0xDB070B14),
                            ],
                          ),
                        ),
                      ),
                    ),
                  _content(counts, accent, passportTheme, mrz, year),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _content(
    _TravelCounts? counts,
    Color accent,
    TravelPassportTheme theme,
    String mrz,
    int year,
  ) {
    final trip = counts?.current?['destination']?.toString().trim() ?? '';
    final city = widget.homeCity.trim();
    final items = <(String, String)>[
      if (counts?.provinces != null)
        (
          'travel.provinces',
          counts!.total == null
              ? '${counts.provinces}'
              : '${counts.provinces}/${counts.total}',
        ),
      if (counts?.countries != null)
        ('travel.countries', '${counts!.countries}'),
      if (counts?.badges != null)
        ('travel.badges', '${counts!.badges}')
      else if (counts?.trips != null)
        ('travel.tripsCount', '${counts!.trips}'),
    ];
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0x2EF5CF6B),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const AppIcon(
                    LucideIcons.compass,
                    color: SkyColors.gold,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SOVO PASSPORT',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: SkyColors.gold,
                          fontSize: SocoTokens.label,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                      Text(
                        theme.assetPath == null
                            ? 'VN EDITION · $year'
                            : '${theme.name.toUpperCase()} EDITION · $year',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SkyColors.inkSoft,
                          fontSize: SocoTokens.caption,
                          height: 1.25,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('profile-passport-theme-open'),
                  tooltip: tr(context, 'travel.passportTheme'),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                  ),
                  constraints: const BoxConstraints.tightFor(
                    width: SocoTokens.touch,
                    height: SocoTokens.touch,
                  ),
                  onPressed: () =>
                      showTravelPassportThemeSheet(context, widget.api),
                  icon: AppIcon(
                    LucideIcons.palette,
                    color: accent,
                    size: SocoTokens.iconSm,
                  ),
                ),
              ],
            ),
            if (trip.isNotEmpty) ...[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _place(
                        city.isEmpty
                            ? ('VN', tr(context, 'travel.vietnam'))
                            : _routeCode(city),
                        CrossAxisAlignment.start,
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: SizedBox(
                        height: 28,
                        child: CustomPaint(
                          painter: FlightPathPainter(
                            (size) => Path()
                              ..moveTo(0, size.height - 4)
                              ..quadraticBezierTo(
                                size.width / 2,
                                -size.height * .7,
                                size.width,
                                size.height - 4,
                              ),
                            color: accent,
                          ),
                          child: Align(
                            alignment: const Alignment(0, -.6),
                            child: AppIcon(
                              LucideIcons.plane,
                              size: SocoTokens.iconSm,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: _place(_routeCode(trip), CrossAxisAlignment.end),
                    ),
                  ],
                ),
              ),
            ],
            if (items.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0x1AFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    for (final (label, value) in items)
                      Expanded(
                        // The last label is the short one.
                        flex: label == 'travel.badges' ? 3 : 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              value,
                              maxLines: 1,
                              style: const TextStyle(
                                color: SkyColors.ink,
                                fontSize: 17,
                                height: 1.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              tr(context, label),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: SkyColors.inkSoft,
                                fontSize: SocoTokens.caption,
                                height: 1.25,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
            // Decorative machine-readable line, not information.
            ExcludeSemantics(
              child: Text(
                mrz,
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
                style: const TextStyle(
                  color: Color(0x66FFFFFF),
                  fontSize: 9,
                  letterSpacing: 1.3,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _place((String, String) place, CrossAxisAlignment align) => Column(
    crossAxisAlignment: align,
    children: [
      Text(
        place.$1,
        maxLines: 1,
        style: const TextStyle(
          color: SkyColors.ink,
          fontSize: 20,
          height: 1.1,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(
        place.$2,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: SkyColors.inkSoft,
          fontSize: SocoTokens.caption,
          height: 1.25,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );
}
