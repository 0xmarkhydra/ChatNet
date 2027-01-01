part of 'travel_passport_summary_screen.dart';

/// The current trip's stamps, from its planned stops. Shows nothing when the
/// stops cannot be loaded or none has a place yet.
class _TripStamps extends StatefulWidget {
  const _TripStamps({required this.api, required this.trip});

  final Api api;
  final Json trip;

  @override
  State<_TripStamps> createState() => _TripStampsState();
}

class _TripStampsState extends State<_TripStamps> {
  late final Future<List<Json>> _stages = _load();

  Future<List<Json>> _load() async {
    // The demo passport carries its stops inline.
    if (widget.api.isDemo) return objects(widget.trip['stages']);
    final id = widget.trip['id'];
    if (id is! String) return const [];
    final data = JourneyData(widget.api);
    await data.fetchStages(id);
    return data.stages;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Json>>(
    future: _stages,
    builder: (context, snapshot) {
      final stages = snapshot.data ?? const <Json>[];
      final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
      final stamps = passportStamps(stages, today);
      final next = nextPassportStamps(stages, today);
      if (stamps.isEmpty && next.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SocoTokens.space2),
        child: PassportStampBook(stamps: stamps, next: next, today: today),
      );
    },
  );
}

class TravelPassportCard extends StatefulWidget {
  const TravelPassportCard({
    super.key,
    required this.api,
    required this.onOpen,
    this.homeCity = '',
    this.counts,
  });
  final Api api;
  final VoidCallback onOpen;

  /// Start of the route on the card; the country when the user has no city.
  final String homeCity;

  /// Counts the caller already loads; null makes the card load its own.
  final AsyncValue<TravelCounts?>? counts;
  @override
  State<TravelPassportCard> createState() => _TravelPassportCardState();
}

class _TravelPassportCardState extends State<TravelPassportCard> {
  late final _counts = loadTravelPassport(widget.api);

  @override
  void initState() {
    super.initState();
    restorePassportTheme(widget.api);
  }

  static (String?, String) _routeCode(String place) {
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
    return (null, place);
  }

  @override
  Widget build(BuildContext context) => switch (widget.counts) {
    final counts? => _card(counts.value),
    null => FutureBuilder<TravelCounts?>(
      future: _counts,
      builder: (context, snapshot) => _card(snapshot.data),
    ),
  };

  Widget _card(TravelCounts? counts) {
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
                      SovoHues.nightPassport,
                      SovoHues.passportNavy,
                      SovoHues.passportPlum,
                    ],
                    stops: [0.0, 0.55, 1.0],
                  )
                : null,
            border: Border.all(
              color: asset == null
                  ? SovoHues.whiteA33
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
                              SovoHues.nightPassportA5A,
                              SovoHues.nightPassportAA8,
                              SovoHues.nightInkADB,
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
    TravelCounts? counts,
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
          'profile.passportProvinces',
          counts!.total == null
              ? '${counts.provinces}'
              : '${counts.provinces}/${counts.total}',
        ),
      if (counts?.countries != null)
        ('profile.passportCountries', '${counts!.countries}'),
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
                    color: SovoHues.skyGoldA2E,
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
                      Text(
                        tr(context, 'profile.passportBrand'),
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
                            ? '${tr(context, 'travel.vietnam')} · $year'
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
                  color: SovoHues.whiteA1A,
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
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: label == 'travel.badges'
                                    ? accent
                                    : SkyColors.ink,
                                fontSize: 16,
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
                  color: SovoHues.whiteA66,
                  fontSize: 9,
                  letterSpacing: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _place((String?, String) place, CrossAxisAlignment align) {
    final code = place.$1;
    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (code != null) ...[
          Text(
            code,
            maxLines: 1,
            style: const TextStyle(
              color: SkyColors.ink,
              fontSize: SocoTokens.page,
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
        ] else
          Text(
            place.$2,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: align == CrossAxisAlignment.end
                ? TextAlign.end
                : TextAlign.start,
            style: const TextStyle(
              color: SkyColors.ink,
              fontSize: SocoTokens.subtitle,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    );
  }
}
