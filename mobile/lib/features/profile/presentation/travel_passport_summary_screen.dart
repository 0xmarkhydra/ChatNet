import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import 'screens/travel_badges_screen.dart';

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

  @override
  void initState() {
    super.initState();
    _summary = _load();
  }

  Future<_TravelCounts?> _load() async {
    final username = widget.api.user['username']?.toString().trim() ?? '';
    if (widget.api.isDemo || username.isEmpty) return null;
    final result = object(
      await widget.api.request(
        'GET',
        '/api/feed/travel/passports/${Uri.encodeComponent(username)}',
      ),
    );
    // Do not present a response for a different user as the owner's summary.
    if (result['isOwner'] != true) return null;
    return _TravelCounts.fromResponse(result);
  }

  void _retry() {
    final pending = _load();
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
                Card(
                  color: theme.colorScheme.surface,
                  child: ListTile(
                    key: const ValueKey('travel-summary-badges'),
                    minTileHeight: 52,
                    title: Text(tr(context, 'travel.badges.title')),
                    subtitle: Text(tr(context, 'travel.badges.open')),
                    trailing: const AppIcon(LucideIcons.chevronRight),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => TravelBadgesScreen(api: widget.api),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(context, 'travel.readOnly'),
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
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

class _TravelCounts {
  const _TravelCounts({
    required this.partial,
    required this.provinces,
    required this.total,
    required this.countries,
    required this.trips,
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
    );
  }

  final bool partial;
  final int? provinces;
  final int? total;
  final int? countries;
  final int? trips;

  bool get hasGeography => provinces != null || countries != null;
}
