import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../../profile/profile.dart';

Future<T?> _sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.sovo.surface,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        child: child,
      ),
    );

/// Asks how long to share the position. Pops with the minutes; 0 sends the
/// current position once.
Future<int?> pickLocationShare(BuildContext context) => _sheet<int>(
  context,
  Builder(
    builder: (sheet) => Column(
      key: const ValueKey('location-share-sheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SovoSectionTitle(tr(sheet, 'chatx.sendLocation')),
        SovoCard(
          child: Column(
            children: [
              for (final (minutes, key) in const [
                (0, 'chatx.currentLocation'),
                (15, 'chatx.live15'),
                (60, 'chatx.live60'),
                (480, 'chatx.live480'),
              ])
                SovoRow(
                  key: ValueKey('location-share-$minutes'),
                  icon: minutes == 0
                      ? LucideIcons.mapPin
                      : LucideIcons.navigation,
                  color: minutes == 0
                      ? SovoTileColors.blue
                      : SovoTileColors.red,
                  title: tr(sheet, key),
                  onTap: () => Navigator.pop(sheet, minutes),
                ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        Text(
          tr(sheet, 'chatx.liveHint'),
          style: TextStyle(
            fontSize: SocoTokens.caption,
            color: sheet.sovo.text2,
          ),
        ),
      ],
    ),
  ),
);

/// Pops with one of the user's own trips.
Future<Json?> pickTrip(BuildContext context, Api api) =>
    _sheet<Json>(context, _TripList(api: api));

class _TripList extends StatefulWidget {
  const _TripList({required this.api});

  final Api api;

  @override
  State<_TripList> createState() => _TripListState();
}

class _TripListState extends State<_TripList> {
  late Future<List<Json>> trips = TravelTrips(widget.api).trips();

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('trip-picker-sheet'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SovoSectionTitle(tr(context, 'chatx.sendTrip')),
      FutureBuilder<List<Json>>(
        future: trips,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final rows = snapshot.data ?? const <Json>[];
          if (snapshot.hasError || rows.isEmpty) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    context,
                    snapshot.hasError
                        ? 'groupAdmin.loadFailed'
                        : 'chatx.noTrips',
                  ),
                  style: TextStyle(color: context.sovo.text2),
                ),
                if (snapshot.hasError)
                  TextButton(
                    onPressed: () =>
                        setState(() => trips = TravelTrips(widget.api).trips()),
                    child: Text(tr(context, 'groupAdmin.retry')),
                  ),
              ],
            );
          }
          return SovoCard(
            child: Column(
              children: [
                for (final trip in rows)
                  SovoRow(
                    key: ValueKey('trip-pick-${trip['id']}'),
                    icon: LucideIcons.map,
                    color: SovoTileColors.teal,
                    title: '${trip['title'] ?? ''}',
                    subtitle: '${trip['destination'] ?? ''}',
                    onTap: () => Navigator.pop(context, trip),
                  ),
              ],
            ),
          );
        },
      ),
    ],
  );
}
