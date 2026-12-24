import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import 'journey_data.dart';
import 'passport_stamps.dart';
import 'travel_badge_gallery.dart';

/// Owner-only, read-only summary. This route does not request location or
/// change any passport visibility or trip data.
class TravelPassportSummaryScreen extends StatefulWidget {
  const TravelPassportSummaryScreen({super.key, required this.api});

  final Api api;

  @override
  State<TravelPassportSummaryScreen> createState() =>
      _TravelPassportSummaryScreenState();
}

class _TravelPassportSummaryScreenState
    extends State<TravelPassportSummaryScreen> {
  late Future<_TravelCounts?> _summary;
  bool _showBadges = false;

  @override
  void initState() {
    super.initState();
    _summary = _loadPassport(widget.api);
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
    return Scaffold(
      key: const ValueKey('travel-passport-summary'),
      appBar: AppBar(title: Text(tr(context, 'profile.travelPassport'))),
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
              padding: const EdgeInsets.all(16),
              children: [
                if (summary.earned != null) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tab in [false, true])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              key: ValueKey(
                                tab ? 'passport-badges' : 'passport-overview',
                              ),
                              label: Text(
                                tr(
                                  context,
                                  tab ? 'travel.badges' : 'travel.overview',
                                ),
                              ),
                              selected: _showBadges == tab,
                              showCheckmark: false,
                              onSelected: (_) =>
                                  setState(() => _showBadges = tab),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_showBadges && summary.earned != null)
                  TravelBadgeGallery(
                    earned: summary.earned!,
                    preview:
                        widget.api.isDemo &&
                        widget.api.user['demoPassport'] != null,
                  )
                else ...[
                  if (summary.current case final trip?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: _TripStamps(api: widget.api, trip: trip),
                    ),
                  if (summary.partial)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(tr(context, 'travel.summaryPartial')),
                    ),
                  if (!summary.hasGeography)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(tr(context, 'travel.geographyUnavailable')),
                    ),
                  if (summary.provinces case final count?)
                    _metric(
                      context,
                      'provinces',
                      tr(context, 'travel.provinces'),
                      summary.total == null
                          ? '$count'
                          : '$count / ${summary.total}',
                    ),
                  if (summary.countries case final count?)
                    _metric(
                      context,
                      'countries',
                      tr(context, 'travel.countries'),
                      '$count',
                    ),
                  if (summary.trips case final count?)
                    _metric(
                      context,
                      'trips',
                      tr(context, 'travel.sharedTrips'),
                      '$count',
                    ),
                  if (summary.badges case final badges?)
                    _metric(
                      context,
                      'badges',
                      tr(context, 'travel.badges'),
                      '$badges',
                    ),
                  if (summary.current case final trip?)
                    Card(
                      child: ListTile(
                        leading: const AppIcon(LucideIcons.plane),
                        title: Text(tr(context, 'travel.current')),
                        subtitle: Text(
                          [
                            trip['title'],
                            trip['destination'],
                          ].whereType<String>().join(' · '),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    tr(context, 'travel.readOnly'),
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _metric(BuildContext context, String key, String title, String value) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surface,
      child: ListTile(
        title: Text(title),
        subtitle: Text(
          value,
          key: ValueKey('travel-summary-$key'),
          style: theme.textTheme.titleLarge,
        ),
      ),
    );
  }
}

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
      return PassportStampBook(stamps: stamps, next: next, today: today);
    },
  );
}

class _TravelCounts {
  const _TravelCounts({
    required this.partial,
    required this.provinces,
    required this.total,
    required this.countries,
    required this.trips,
    required this.earned,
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
  int? get badges => earned?.length;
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
  Widget build(BuildContext context) => InkWell(
    key: const ValueKey('profile-passport-open'),
    onTap: widget.onOpen,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              const AppIcon(LucideIcons.globe, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(context, 'travel.passportTitle'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const AppIcon(LucideIcons.chevronRight, color: Colors.white),
            ],
          ),
          FutureBuilder<_TravelCounts?>(
            future: _counts,
            builder: (context, snapshot) {
              final counts = snapshot.data;
              if (counts == null) return const SizedBox.shrink();
              final items = [
                if (counts.provinces != null)
                  (
                    'travel.provinces',
                    counts.total == null
                        ? '${counts.provinces}'
                        : '${counts.provinces} / ${counts.total}',
                  ),
                if (counts.countries != null)
                  ('travel.countries', '${counts.countries}'),
                if (counts.badges != null)
                  ('travel.badges', '${counts.badges}')
                else if (counts.trips != null)
                  ('travel.tripsCount', '${counts.trips}'),
              ];
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in items)
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(2, 10, 2, 0),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              item.$2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              tr(context, item.$1),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
