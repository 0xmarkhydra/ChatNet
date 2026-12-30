import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/my_travel_repository.dart';
import '../data/travel_passport_themes.dart';
import '../models/passport_book.dart';
import '../models/travel_counts.dart';
import 'screens/travel_badges_screen.dart';
import 'screens/travel_passport_book_screen.dart';
import 'journey_data.dart';
import 'passport_stamps.dart';
import 'travel_badge_gallery.dart';
import 'widgets/travel_passport_theme_sheet.dart';
import '../../../core/theme/sovo_hues.dart';
part 'travel_passport_card.dart';

/// Owner-only, read-only summary styled after FigCraft DM-18c. This route
/// does not request location or change any passport visibility or trip data.
class TravelPassportSummaryScreen extends StatefulWidget {
  const TravelPassportSummaryScreen({
    super.key,
    required this.api,
    required this.travelHubBuilder,
  });

  final Api api;
  final WidgetBuilder travelHubBuilder;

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

  late Future<TravelCounts?> _summary;
  bool _showBadges = false;

  @override
  void initState() {
    super.initState();
    _summary = loadTravelPassport(widget.api);
    restorePassportTheme(widget.api);
  }

  void _retry() {
    final pending = loadTravelPassport(widget.api);
    setState(() {
      _summary = pending;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<TravelCounts?>(
    future: _summary,
    builder: (context, snapshot) {
      final ready = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      // Short, narrow or large-text screens scroll the passport with the page.
      final size = MediaQuery.sizeOf(context);
      final onScene =
          ready != null &&
          size.height >= 600 &&
          size.width >= 360 &&
          MediaQuery.textScalerOf(context).scale(14) < 20;
      return Scaffold(
        key: const ValueKey('travel-passport-summary'),
        backgroundColor: context.sovo.bg,
        appBar: SkyAppBar(
          scene: SkyScene.feed,
          title: tr(context, 'profile.travelPassport'),
          subtitle: tr(context, 'feed.postCompose.private'),
          actions: [
            IconButton(
              key: const ValueKey('passport-theme-open'),
              tooltip: tr(context, 'travel.passportTheme'),
              onPressed: () =>
                  showTravelPassportThemeSheet(context, widget.api),
              icon: const AppIcon(LucideIcons.palette),
            ),
          ],
          bodyHeight: !onScene ? 0 : (ready.hasGeography ? 186 : 92),
          body: onScene
              ? SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: _heroLink(context, ready),
                )
              : null,
        ),
        body: SafeArea(
          top: false,
          child: _body(context, snapshot, showHero: !onScene),
        ),
      );
    },
  );

  Widget _body(
    BuildContext context,
    AsyncSnapshot<TravelCounts?> snapshot, {
    required bool showHero,
  }) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    final summary = snapshot.data;
    if (summary == null) {
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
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
        if (showHero) _heroLink(context, summary),
        if (summary.earned != null) ...[
          if (showHero) const SizedBox(height: 14),
          _tabs(context, summary.badges!),
        ],
        const SizedBox(height: 14),
        if (_showBadges && summary.earned != null)
          TravelBadgeGallery(
            earned: summary.earned!,
            levels: summary.levels,
            preview:
                widget.api.isDemo && widget.api.user['demoPassport'] != null,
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
          if (summary.total case final total? when total > 0) ...[
            _progressCard(context, summary.provinces!, total),
            const SizedBox(height: 12),
          ],
          if (summary.current case final trip?) ...[
            _currentTripCard(context, trip),
            const SizedBox(height: 12),
            _TripStamps(api: widget.api, trip: trip),
          ],
          if (summary.trips != null || summary.badges != null) ...[
            _statsCard(context, summary),
            const SizedBox(height: 12),
          ],
          _bookEntryCard(context, summary.book),
          const SizedBox(height: 12),
          if (summary.earned != null && summary.earned!.isNotEmpty) ...[
            _badgesPreviewCard(context, summary.earned!),
            const SizedBox(height: 12),
          ],
          _travelHubEntryCard(context),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon(
                LucideIcons.shieldCheck,
                size: 16,
                color: context.sovo.text2,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(context, 'travel.readOnly'),
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    color: context.sovo.text2,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _passportBookletHero(BuildContext context, TravelCounts summary) {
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
                      SovoHues.nightPassport,
                      SovoHues.passportNavy,
                      SovoHues.passportPlum,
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
                        const ColoredBox(color: SovoHues.nightPassport),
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
                          SovoHues.nightPassportA66,
                          SovoHues.nightPassportAB8,
                          SovoHues.nightInkAE0,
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
                                ? tr(context, 'profile.passportBrand')
                                : 'SOVO PASSPORT · ${theme.name.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: SovoHues.white.withValues(alpha: 0.9),
                              fontSize: SocoTokens.caption,
                              fontWeight: FontWeight.w700,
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
                                color: SovoHues.white.withValues(alpha: 0.85),
                                fontSize: SocoTokens.caption,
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (summary.hasGeography) ...[
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final stack =
                              constraints.maxWidth < 220 ||
                              MediaQuery.textScalerOf(context).scale(14) >= 22;
                          final provinceTile = summary.provinces == null
                              ? null
                              : _heroMetricBox(
                                  valueKey: const ValueKey(
                                    'travel-summary-provinces',
                                  ),
                                  label: tr(context, 'travel.provinces'),
                                  value: provincesText!,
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
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: SovoHues.white.withValues(alpha: 0.14),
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
            color: SovoHues.white.withValues(alpha: 0.85),
            fontSize: SocoTokens.caption,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          key: valueKey,
          style: const TextStyle(
            color: SkyColors.ink,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  Widget _progressCard(BuildContext context, int visited, int total) {
    final left = total - visited;
    return SovoCard(
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(context, 'travel.provinceProgress')
                      .replaceAll('{count}', '$visited')
                      .replaceAll('{total}', '$total'),
                  style: TextStyle(
                    fontSize: SocoTokens.subtitle,
                    fontWeight: FontWeight.w700,
                    color: context.sovo.text,
                  ),
                ),
              ),
              Text(
                '${(visited / total * 100).round()}%',
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w700,
                  color: context.sovo.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space2),
          LinearProgressIndicator(
            value: visited / total,
            minHeight: 6,
            borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
            backgroundColor: context.sovo.primarySoft,
            color: context.sovo.primary,
          ),
          const SizedBox(height: SocoTokens.space2),
          Text(
            left == 0
                ? tr(context, 'travel.provinceDone')
                : tr(
                    context,
                    'travel.provinceLeft',
                  ).replaceAll('{count}', '$left'),
            style: TextStyle(
              fontSize: SocoTokens.label,
              color: context.sovo.text2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabs(BuildContext context, int badgeCount) => Wrap(
    spacing: SocoTokens.space2,
    children: [
      for (final tab in [false, true])
        ChoiceChip(
          key: ValueKey(tab ? 'passport-badges' : 'passport-overview'),
          label: Text(
            tab
                ? '${tr(context, 'travel.badges')} $badgeCount'
                : tr(context, 'travel.overview'),
          ),
          selected: _showBadges == tab,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onSelected: (_) => setState(() => _showBadges = tab),
        ),
    ],
  );

  void _openBook(PassportBook book) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TravelPassportBookScreen(
        api: widget.api,
        book: book,
        travelHubBuilder: widget.travelHubBuilder,
      ),
    ),
  );

  Widget _heroLink(BuildContext context, TravelCounts summary) =>
      GestureDetector(
        onTap: () => _openBook(summary.book),
        child: _passportBookletHero(context, summary),
      );

  Widget _bookEntryCard(BuildContext context, PassportBook book) => SovoCard(
    child: SovoRow(
      key: const ValueKey('passport-open-book'),
      icon: LucideIcons.bookOpen,
      color: SovoTileColors.violet,
      title: tr(context, 'travel.passportOpen'),
      subtitle: tr(context, 'travel.passportBookHint'),
      onTap: () => _openBook(book),
    ),
  );

  Widget _travelHubEntryCard(BuildContext context) {
    return SovoCard(
      child: SovoRow(
        key: const ValueKey('passport-open-travel-hub'),
        icon: LucideIcons.compass,
        color: SovoTileColors.violet,
        title: tr(context, 'travelHub.title'),
        subtitle:
            '${tr(context, 'travelHub.itinerary')} · ${tr(context, 'travelHub.expenses')} · ${tr(context, 'travelHub.safety')}',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: widget.travelHubBuilder,
          ),
        ),
      ),
    );
  }

  Widget _statusBanner(BuildContext context, IconData icon, String message) =>
      Padding(
        padding: const EdgeInsets.only(bottom: SocoTokens.space3),
        child: SovoCard(
          padding: const EdgeInsets.all(SocoTokens.space4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon(
                    icon,
                    size: SocoTokens.iconSm,
                    color: context.sovo.text2,
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        color: context.sovo.text2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SocoTokens.space2),
              FilledButton.tonal(
                onPressed: _retry,
                child: Text(tr(context, 'common.retry')),
              ),
            ],
          ),
        ),
      );

  Widget _currentTripCard(BuildContext context, Json trip) {
    final title = trip['title']?.toString().trim() ?? '';
    final destination = trip['destination']?.toString().trim() ?? '';
    return SovoCard(
      child: SovoRow(
        icon: LucideIcons.plane,
        color: SovoTileColors.teal,
        title: title.isNotEmpty ? title : destination,
        subtitle: [
          tr(context, 'travel.current'),
          if (title.isNotEmpty && destination.isNotEmpty) destination,
        ].join(' · '),
      ),
    );
  }

  Widget _statsCard(BuildContext context, TravelCounts summary) {
    final sovo = context.sovo;
    final tileBg = sovo.surface2;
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
              AppIcon(icon, size: 16, color: sovo.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value,
                  key: valueKey,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: sovo.text,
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
            style: TextStyle(fontSize: SocoTokens.caption, color: sovo.text2),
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
    return SovoCard(
      padding: const EdgeInsets.all(14),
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
    final sovo = context.sovo;
    final accent = sovo.accent;
    final items = earned.take(4).toList();
    return SovoCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${tr(context, 'travel.badges')} (${earned.length})',
                  style: TextStyle(
                    fontSize: SocoTokens.label,
                    fontWeight: FontWeight.w700,
                    color: sovo.text2,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey('travel-summary-badges-open'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TravelBadgesScreen(api: widget.api),
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, SocoTokens.touch),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr(context, 'travel.badges'),
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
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
                              backgroundColor: sovo.primarySoft,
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
                              fontSize: SocoTokens.caption,
                              fontWeight: FontWeight.w600,
                              color: sovo.text,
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
