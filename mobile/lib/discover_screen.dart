import 'localization.dart';
import 'core/utils/locale_number.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/app_icon.dart';
import 'nearby_places.dart';
import 'theme.dart';
import 'widgets.dart';

part 'features/discover/presentation/discover_screen/discover_screen_data.dart';
part 'features/discover/presentation/discover_screen/discover_screen_results.dart';

enum _NearbyMode { people, places }

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    required this.api,
    required this.query,
    this.onOpenConversation,
    this.onPeopleScanned,
    this.scanRequest = 0,
    this.onRelationshipChanged,
    this.relationshipOf,
    this.refreshRelationships,
    this.onSearchScopeChanged,
  });

  final Api api;
  final String query;
  final ValueChanged<Json>? onOpenConversation;
  final ValueChanged<List<Json>>? onPeopleScanned;
  final int scanRequest;
  final VoidCallback? onRelationshipChanged;
  final String Function(Json)? relationshipOf;
  final Future<void> Function()? refreshRelationships;
  final VoidCallback? onSearchScopeChanged;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  final mapController = MapController();
  List<Json> people = [];
  List<Json> places = [];
  List<Json> friends = [];
  List<Json> friendRequests = [];
  int? friendBusyId;
  double scannedPeopleRadius = 5;
  Timer? nearbyLeaseTimer;
  int _peopleRevision = 0;
  int _placesRevision = 0;
  _NearbyMode mode = _NearbyMode.people;
  bool mapView = true;
  bool placesLocated = false;
  bool scanningPeople = false;
  bool loadingPlaces = false;

  bool active = false;
  double peopleRadius = 5;
  double placeRadius = 1;
  String category = 'all';
  String? selectedPlace;
  double? latitude;
  double? longitude;
  String error = '';

  @override
  void didUpdateWidget(covariant DiscoverScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scanRequest != oldWidget.scanRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || scanningPeople) return;
        setState(() {
          mode = _NearbyMode.people;
        });
        _scanPeople();
      });
    }
  }

  @override
  void dispose() {
    nearbyLeaseTimer?.cancel();
    ++_peopleRevision;
    ++_placesRevision;
    mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final peopleMode = mode == _NearbyMode.people;
    final visiblePeople = _visiblePeople;
    final visiblePlaces = _visiblePlaces;
    return ColoredBox(
      color: sovo.bg,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 30),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(context, 'explore.near'),
                            style: TextStyle(
                              color: sovo.text,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (peopleMode) ...[
                          Text(
                            tr(context, 'explore.visibility'),
                            style: TextStyle(fontSize: 12, color: sovo.text2),
                          ),
                          Switch(
                            key: const ValueKey('nearby-visibility-switch'),
                            value: active,
                            onChanged: scanning
                                ? null
                                : (value) => value ? _scanPeople() : _stop(),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _ModeButton(
                            selected: peopleMode,
                            icon: LucideIcons.users,
                            label: tr(context, 'explore.nearPeople'),
                            onTap: () {
                              if (mode == _NearbyMode.people) return;
                              widget.onSearchScopeChanged?.call();
                              setState(() {
                                mode = _NearbyMode.people;
                                error = '';
                              });
                            },
                          ),
                          const SizedBox(width: 18),
                          _ModeButton(
                            selected: !peopleMode,
                            icon: LucideIcons.mapPin,
                            label: tr(context, 'explore.places'),
                            onTap: () {
                              if (mode == _NearbyMode.places) return;
                              widget.onSearchScopeChanged?.call();
                              setState(() {
                                mode = _NearbyMode.places;
                                error = '';
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: sovo.line),
                    const SizedBox(height: 15),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 520;
                        final radius = _RadiusDropdown(
                          value: peopleMode ? peopleRadius : placeRadius,
                          values: peopleMode
                              ? const [1, 5, 10, 25, 50]
                              : const [.5, 1, 3, 5],
                          onChanged: scanning
                              ? null
                              : (value) {
                                  setState(() {
                                    if (peopleMode) {
                                      peopleRadius = value;
                                    } else {
                                      placeRadius = value;
                                    }
                                  });
                                  if (!peopleMode && placesLocated) {
                                    _loadPlaces();
                                  }
                                },
                        );
                        final refresh = IconButton(
                          tooltip: tr(context, 'explore.again'),
                          onPressed: scanning
                              ? null
                              : () => peopleMode
                                    ? _scanPeople()
                                    : _loadPlaces(
                                        locate:
                                            latitude == null ||
                                            longitude == null,
                                      ),
                          style: IconButton.styleFrom(
                            backgroundColor: sovo.surface,
                            foregroundColor: sovo.text,
                            side: BorderSide(color: sovo.line),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          icon: scanning
                              ? _ProgressIcon(color: context.sovo.accent)
                              : const AppIcon(LucideIcons.refreshCw, size: 21),
                        );
                        return Row(
                          children: [
                            const Spacer(),
                            radius,
                            const SizedBox(width: 6),
                            SizedBox(width: compact ? 44 : 48, child: refresh),
                          ],
                        );
                      },
                    ),
                    if (peopleMode) ...[
                      const SizedBox(height: 15),
                      Row(
                        children: [
                          AppIcon(
                            LucideIcons.shieldCheck,
                            color: context.sovo.text2,
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(context, 'explore.privacy'),
                              style: TextStyle(
                                color: context.sovo.text2,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    _error(),
                    const SizedBox(height: 19),
                    Text(
                      scanning
                          ? tr(context, 'explore.updating')
                          : peopleMode
                          ? tr(
                              context,
                              'explore.personCount',
                            ).replaceAll('{n}', visiblePeople.length.toString())
                          : tr(context, 'explore.placeCount').replaceAll(
                              '{n}',
                              visiblePlaces.length.toString(),
                            ),
                      style: TextStyle(
                        color: sovo.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (peopleMode)
                      _people(visiblePeople)
                    else
                      _places(visiblePlaces),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = context.sovo.accent;
    final inactiveColor = context.sovo.text2;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? activeColor : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          children: [
            AppIcon(
              icon,
              size: 19,
              color: selected ? activeColor : inactiveColor,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: selected ? activeColor : inactiveColor,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadiusDropdown extends StatelessWidget {
  const _RadiusDropdown({
    required this.value,
    required this.values,
    required this.onChanged,
  });

  final double value;
  final List<num> values;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('nearby-radius'),
      width: 84,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        border: Border.all(color: context.sovo.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<double>(
          value: value,
          isExpanded: true,
          dropdownColor: context.sovo.surface,
          icon: AppIcon(
            LucideIcons.chevronDown,
            size: 19,
            color: context.sovo.text2,
          ),
          style: TextStyle(
            color: context.sovo.text,
            fontFamily: 'Be Vietnam Pro',
            fontSize: 14,
          ),
          items: [
            for (final item in values)
              DropdownMenuItem(
                value: item.toDouble(),
                child: Text(item < 1 ? '500 m' : '${item.toInt()} km'),
              ),
          ],
          onChanged: onChanged == null
              ? null
              : (next) {
                  if (next != null) onChanged!(next);
                },
        ),
      ),
    );
  }
}

class _ProgressIcon extends StatelessWidget {
  const _ProgressIcon({this.color = Colors.white});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(color: color, strokeWidth: 2),
    );
  }
}

class _CurrentLocationMarker extends StatelessWidget {
  const _CurrentLocationMarker();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.sovo.primary.withValues(alpha: .2),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.sovo.primary,
            shape: BoxShape.circle,
            border: const Border.fromBorderSide(
              BorderSide(color: Colors.white, width: 3),
            ),
          ),
          child: const SizedBox.square(dimension: 18),
        ),
      ),
    );
  }
}

class _PlaceMarker extends StatelessWidget {
  const _PlaceMarker({
    super.key,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? context.sovo.warning : context.sovo.primary,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
        ),
        child: Center(
          child: Text(
            '$index',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _StreetMapPainter extends CustomPainter {
  const _StreetMapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(const Color(0xFFE9EFF3), BlendMode.src);
    final block = Paint()..color = const Color(0xFFDCE7DE);
    final water = Paint()..color = const Color(0xFFCBE8F3);
    canvas.drawRect(
      Rect.fromLTWH(size.width * .68, 0, size.width * .32, size.height),
      water,
    );
    for (var row = 0; row < 5; row++) {
      for (var column = 0; column < 5; column++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              column * size.width / 5 + 8,
              row * size.height / 5 + 8,
              size.width / 5 - 17,
              size.height / 5 - 17,
            ),
            const Radius.circular(7),
          ),
          block,
        );
      }
    }
    final road = Paint()
      ..color = Colors.white
      ..strokeWidth = 8
      ..style = PaintingStyle.stroke;
    for (var index = -1; index < 7; index++) {
      canvas.drawLine(
        Offset(index * 74.0, 0),
        Offset(index * 74.0 + 120, size.height),
        road,
      );
      canvas.drawLine(
        Offset(0, index * 62.0),
        Offset(size.width, index * 62.0 + 90),
        road,
      );
    }
    final artery = Paint()
      ..color = const Color(0xFFF9D99A)
      ..strokeWidth = 12
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(0, size.height * .78),
      Offset(size.width, size.height * .31),
      artery,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

String _distanceLabel(BuildContext context, double? value) {
  if (value == null || !value.isFinite) return tr(context, 'explore.unknown');
  if (value < 1) return '${(value * 1000).round()} m';
  return '${localeDecimal(context, value, digits: value < 10 ? 1 : 0)} km';
}

String _placeDetails(Json place) {
  final details = [
    place['address']?.toString(),
    place['openingHours']?.toString(),
  ].where((item) => item != null && item.isNotEmpty);
  return details.isEmpty ? '' : '\n${details.join(' · ')}';
}
