import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/safety_records.dart';
import 'travel_widgets.dart';
import '../../../core/theme/sovo_hues.dart';

/// Shows the alert that a friend sent, with the position when they shared it.
Future<void> showSafetyAlert(
  BuildContext context,
  Api api, {
  required Object alertId,
  required String name,
}) => _show(
  context,
  name,
  () => SafetyRecords(api).alert(alertId),
  (data) => tr(
    context,
    data['kind'] == 'help' ? 'safety.notiHelp' : 'safety.notiSafe',
  ),
  timeKey: 'createdAt',
);

/// Shows where a friend is while they share their position.
Future<void> showTrustedLocation(
  BuildContext context,
  Api api, {
  required Object ownerId,
  required String name,
}) => _show(
  context,
  name,
  () => SafetyRecords(api).locationOf(ownerId),
  (_) => tr(context, 'safety.share'),
  timeKey: 'updatedAt',
);

/// Shows a position that somebody sent in a conversation.
Future<void> showSharedPoint(
  BuildContext context, {
  required String name,
  required String label,
  required Future<Json> Function() load,
}) => _show(context, name, load, (_) => label, timeKey: 'updatedAt');

Future<void> _show(
  BuildContext context,
  String name,
  Future<Json> Function() load,
  String Function(Json data) label, {
  required String timeKey,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.sovo.surface,
  builder: (_) =>
      _LocationSheet(name: name, load: load, label: label, timeKey: timeKey),
);

class _LocationSheet extends StatefulWidget {
  const _LocationSheet({
    required this.name,
    required this.load,
    required this.label,
    required this.timeKey,
  });

  final String name, timeKey;
  final Future<Json> Function() load;
  final String Function(Json data) label;

  @override
  State<_LocationSheet> createState() => _LocationSheetState();
}

class _LocationSheetState extends State<_LocationSheet> {
  late Future<Json> _data = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: _data,
    builder: (context, snapshot) {
      final data = snapshot.data;
      final error = snapshot.error;
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox(
          height: 180,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (data == null) {
        final ended = error is ApiError && error.status == 404;
        return Padding(
          padding: const EdgeInsets.all(SocoTokens.space4),
          child: Row(
            children: [
              Expanded(
                child: TravelNotice(
                  ended
                      ? fill(tr(context, 'safety.notSharing'), {
                          'name': widget.name,
                        })
                      : tr(context, 'travelHub.planFailed'),
                  onRetry: ended
                      ? null
                      : () => setState(() => _data = widget.load()),
                ),
              ),
            ],
          ),
        );
      }
      final when = DateTime.tryParse('${data[widget.timeKey]}')?.toLocal();
      final point = switch (data['coordinates']) {
        {'latitude': num latitude, 'longitude': num longitude} => LatLng(
          latitude.toDouble(),
          longitude.toDouble(),
        ),
        _ => null,
      };
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space4,
          0,
          SocoTokens.space4,
          SocoTokens.space6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.name,
              style: TextStyle(
                fontSize: SocoTokens.subtitle,
                fontWeight: FontWeight.w700,
                color: context.sovo.text,
              ),
            ),
            Text(
              [
                widget.label(data),
                if (when != null)
                  '${MaterialLocalizations.of(context).formatShortMonthDay(when)}, ${TimeOfDay.fromDateTime(when).format(context)}',
              ].join(' · '),
              style: TextStyle(color: context.sovo.text2),
            ),
            const SizedBox(height: SocoTokens.space3),
            if (point == null)
              Text(
                tr(context, 'safety.noPlace'),
                style: TextStyle(color: context.sovo.text2),
              )
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                child: SizedBox(
                  height: 280,
                  child: FlutterMap(
                    options: MapOptions(initialCenter: point, initialZoom: 15),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'vn.soco.mobile',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: point,
                            child: const AppIcon(
                              LucideIcons.mapPin,
                              color: SovoTileColors.red,
                              size: 30,
                            ),
                          ),
                        ],
                      ),
                      const Align(
                        alignment: Alignment.bottomRight,
                        child: ColoredBox(
                          color: Colors.white,
                          child: Text(
                            '© OpenStreetMap contributors',
                            style: TextStyle(
                              color: SovoHues.black,
                              fontSize: SocoTokens.caption,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
