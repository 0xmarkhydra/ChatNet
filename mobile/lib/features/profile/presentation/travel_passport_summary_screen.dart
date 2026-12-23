import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../travel/presentation/travel_hub_screen.dart';
import '../data/travel_passport_themes.dart';
import '../models/travel_badge_level.dart';
import 'screens/travel_badges_screen.dart';
import 'travel_badge_gallery.dart';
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
  });
  final Api api;
  final VoidCallback onOpen;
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

  static (String, String) _routeCode(Json? currentTrip) {
    final dest = currentTrip?['destination']?.toString().trim() ?? '';
    final lower = dest.toLowerCase();
    if (lower.contains('tokyo') || lower.contains('kamakura')) {
      return ('NRT', dest.isEmpty ? 'Tokyo, JP' : dest);
    }
    if (lower.contains('seoul')) {
      return ('ICN', dest);
    }
    if (lower.contains('bangkok')) {
      return ('BKK', dest);
    }
    if (lower.contains('đà nẵng') || lower.contains('da nang')) {
      return ('DAD', dest);
    }
    if (lower.contains('hà nội') || lower.contains('ha noi')) {
      return ('HAN', dest);
    }
    if (dest.isNotEmpty) {
      final letters = dest.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
      return (letters.length >= 3 ? letters.substring(0, 3) : 'TRV', dest);
    }
    return ('VN', 'Khám phá');
  }

  @override
  Widget build(BuildContext context) {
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
        final accent = asset == null
            ? const Color(0xFF7DD3FC)
            : passportTheme.accent;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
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
            border: Border.all(
              color: asset == null
                  ? const Color(0x4793C5FD)
                  : accent.withValues(alpha: 0.45),
              width: 1.2,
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
                  if (asset == null) ...[
                    Positioned(
                      right: -60,
                      top: -72,
                      child: IgnorePointer(
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0x2438BDF8),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: -46,
                      bottom: -58,
                      child: IgnorePointer(
                        child: Container(
                          width: 140,
                          height: 140,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0x26A78BFA),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: -30,
                      top: -36,
                      child: IgnorePointer(
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: -5,
                      top: -11,
                      child: IgnorePointer(
                        child: Container(
                          width: 130,
                          height: 130,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.05),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  FutureBuilder<_TravelCounts?>(
                    future: _counts,
                    builder: (context, snapshot) {
                      final counts = snapshot.data;
                      final dest = _routeCode(counts?.current);
                      final hasCurrentTrip = counts?.current != null;
                      final progress =
                          counts?.provinces != null &&
                              counts?.total != null &&
                              counts!.total! > 0
                          ? (counts.provinces! / counts.total!).clamp(0.0, 1.0)
                          : null;
                      final pct = progress == null
                          ? null
                          : '${(progress * 100).round()}%';
                      final items = counts == null
                          ? const <(String, String, bool)>[]
                          : <(String, String, bool)>[
                              if (counts.provinces != null)
                                (
                                  'travel.provinces',
                                  counts.total == null
                                      ? '${counts.provinces}'
                                      : '${counts.provinces}/${counts.total}',
                                  true,
                                ),
                              if (counts.countries != null)
                                (
                                  'travel.countries',
                                  '${counts.countries}',
                                  false,
                                ),
                              if (counts.badges != null)
                                ('travel.badges', '${counts.badges}', false)
                              else if (counts.trips != null)
                                ('travel.tripsCount', '${counts.trips}', false),
                            ];
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 15, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: const Color(0x22FBBF24),
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: const Color(0x66FBBF24),
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: const AppIcon(
                                    LucideIcons.sparkles,
                                    color: Color(0xFFFCD34D),
                                    size: 14,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'SOVO PASSPORT',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Color(0xFFFDE68A),
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                      Text(
                                        asset == null
                                            ? 'VN EDITION · $year'
                                            : '${passportTheme.name.toUpperCase()} EDITION · $year',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFCBD5E1),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Tooltip(
                                  message: 'Theme thẻ Passport',
                                  child: GestureDetector(
                                    key: const ValueKey(
                                      'profile-passport-theme-open',
                                    ),
                                    onTap: () => showTravelPassportThemeSheet(
                                      context,
                                      widget.api,
                                    ),
                                    child: Container(
                                      width: 28,
                                      height: 28,
                                      margin: const EdgeInsets.only(right: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.12,
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.18,
                                          ),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: AppIcon(
                                        LucideIcons.palette,
                                        color: accent,
                                        size: 13.5,
                                      ),
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.1),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.16,
                                      ),
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: const AppIcon(
                                    LucideIcons.arrowRight,
                                    color: Color(0xFFF8FAFC),
                                    size: 14,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'SGN',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        height: 1.1,
                                      ),
                                    ),
                                    Text(
                                      'Ho Chi Minh',
                                      style: TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          height: 10,
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              CustomPaint(
                                                size: const Size(
                                                  double.infinity,
                                                  1,
                                                ),
                                                painter: _DashedRoutePainter(),
                                              ),
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: BoxDecoration(
                                                  color: accent,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          hasCurrentTrip
                                              ? 'Đang ở đây'
                                              : tr(context, 'travel.overview'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: accent,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      dest.$1,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        height: 1.1,
                                      ),
                                    ),
                                    Text(
                                      dest.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (items.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xA60F172A),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: IntrinsicHeight(
                                  child: Row(
                                    children: [
                                      for (
                                        var i = 0;
                                        i < items.length;
                                        i++
                                      ) ...[
                                        if (i > 0)
                                          Container(
                                            width: 1,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 2,
                                            ),
                                            color: Colors.white.withValues(
                                              alpha: 0.12,
                                            ),
                                          ),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.baseline,
                                                textBaseline:
                                                    TextBaseline.alphabetic,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      items[i].$2,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color:
                                                            i ==
                                                                items.length - 1
                                                            ? const Color(
                                                                0xFFFDE68A,
                                                              )
                                                            : Colors.white,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 16,
                                                      ),
                                                    ),
                                                  ),
                                                  if (items[i].$3 &&
                                                      pct != null) ...[
                                                    const SizedBox(width: 5),
                                                    Text(
                                                      pct,
                                                      style: TextStyle(
                                                        color: accent,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      tr(context, items[i].$1),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Color(
                                                          0xFFCBD5E1,
                                                        ),
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                  if (items[i].$3 &&
                                                      progress != null) ...[
                                                    const SizedBox(width: 6),
                                                    Expanded(
                                                      child: ClipRRect(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              2,
                                                            ),
                                                        child: LinearProgressIndicator(
                                                          value: progress,
                                                          minHeight: 3,
                                                          backgroundColor:
                                                              Colors.white
                                                                  .withValues(
                                                                    alpha: 0.14,
                                                                  ),
                                                          valueColor:
                                                              AlwaysStoppedAnimation<
                                                                Color
                                                              >(accent),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 7),
                            Text(
                              mrz,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.3),
                                fontSize: 8.5,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 1.3,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DashedRoutePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x807DD3FC)
      ..strokeWidth = 1.2;
    const dash = 4.0;
    const gap = 4.0;
    var x = 0.0;
    final y = size.height / 2;
    while (x < size.width) {
      final end = (x + dash).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
