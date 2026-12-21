import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'api.dart';
import 'core/widgets/app_icon.dart';
import 'localization.dart';
import 'theme.dart';
import 'widgets.dart';

/// 04b Bản đồ Sovo (Quanh đây). Illustrative pins belong to demo only;
/// a live session has a base map but no nearby results feed here.
class SocoMapView extends StatefulWidget {
  const SocoMapView({
    super.key,
    required this.api,
    required this.onBack,
    required this.onOpenList,
    this.onChat,
  });

  final Api api;
  final VoidCallback onBack;
  final VoidCallback onOpenList;
  final VoidCallback? onChat;

  @override
  State<SocoMapView> createState() => _SocoMapViewState();
}

class _Pin {
  const _Pin(this.name, this.label, this.dx, this.dy, this.kind);

  /// Sample pins sit on a grid around the user: dx/dy are screen fractions
  /// converted to a small latitude/longitude offset.
  LatLng at(LatLng centre) => LatLng(
    centre.latitude + (.5 - dy) * .012,
    centre.longitude + (dx - .5) * .009,
  );

  final String name;
  final String label;
  final double dx;
  final double dy;
  final String kind; // friend | trade
}

const _pins = [
  _Pin('Maya', 'Maya · 350m', .2, .3, 'friend'),
  _Pin('Alex Trần', 'Alex · 600m', .62, .43, 'friend'),
  _Pin('Minh Anh', 'Minh Anh', .86, .27, 'friend'),
  _Pin('MacBook', '18,5tr', .14, .6, 'trade'),
  _Pin('Cà phê', '2,45tr', .62, .72, 'trade'),
  _Pin('Planner', '480k', .82, .6, 'trade'),
];

class _SocoMapViewState extends State<SocoMapView> {
  static const _fallback = LatLng(10.7769, 106.7009);
  final _map = MapController();
  LatLng centre = _fallback;
  bool _hasDevicePosition = false;
  bool _locationUnavailable = false;
  int _locationRevision = 0;
  double zoom = 15;

  double _px(double metres) =>
      metres /
      (156543.03392 *
          math.cos(centre.latitude * math.pi / 180) /
          math.pow(2, zoom));
  String filter = 'all';
  _Pin selected = _pins[1];

  @override
  void initState() {
    super.initState();
    _locate(move: false);
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _locate({bool move = true}) async {
    final revision = ++_locationRevision;
    if (widget.api.isDemo) {
      if (move) _map.move(_fallback, 15);
      return;
    }

    LatLng? next;
    var mayKeepPrevious = false;
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.denied &&
          permission != LocationPermission.deniedForever) {
        mayKeepPrevious =
            permission == LocationPermission.always ||
            permission == LocationPermission.whileInUse;
        final value = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            timeLimit: Duration(seconds: 10),
          ),
        );
        if (value.latitude.isFinite && value.longitude.isFinite) {
          next = LatLng(value.latitude, value.longitude);
        }
      }
    } catch (_) {
      // A failed refresh should not jump the map to an unrelated place.
    }
    if (!mounted || revision != _locationRevision) return;
    final position = next;
    setState(() {
      _locationUnavailable = position == null;
      if (position != null) {
        centre = position;
        _hasDevicePosition = true;
      } else if (!mayKeepPrevious) {
        centre = _fallback;
        _hasDevicePosition = false;
      }
    });
    if (move && position != null) _map.move(position, 15);
  }

  /// OSM tiles pulled toward the ChatNet palette: softer, cooler, lighter.
  static const _tint = ColorFilter.matrix(<double>[
    .78,
    .16,
    .06,
    0,
    6,
    .12,
    .80,
    .08,
    0,
    8,
    .10,
    .16,
    .80,
    0,
    18,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  Widget build(BuildContext context) {
    final demo = widget.api.isDemo;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final panel = dark ? colors.surface : Colors.white;
    final line = dark ? colors.outlineVariant : socoLine;
    final ink = dark ? colors.onSurface : socoText;
    final muted = dark ? colors.onSurfaceVariant : socoMuted;
    final accent = dark ? colors.secondary : socoBlue;
    final selectedChipColor = dark ? colors.primary : socoText;
    final visible = (demo ? _pins : const <_Pin>[])
        .where(
          (p) =>
              filter == 'all' ||
              (filter == 'friends' && p.kind == 'friend') ||
              (filter == 'trade' && p.kind == 'trade'),
        )
        .toList();
    return Stack(
      children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: centre,
              initialZoom: 15,
              onPositionChanged: (camera, _) {
                if ((camera.zoom - zoom).abs() > .01) {
                  setState(() => zoom = camera.zoom);
                }
              },
              minZoom: 11,
              maxZoom: 19,
              backgroundColor: const Color(0xFFEAF0F8),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'vn.soco.mobile',
                tileBuilder: (context, tile, _) =>
                    ColorFiltered(colorFilter: _tint, child: tile),
              ),
              MarkerLayer(
                markers: [
                  if (demo)
                    for (final metres in const [1200.0, 600.0])
                      Marker(
                        point: centre,
                        width: _px(metres) * 2,
                        height: _px(metres) * 2,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: socoBlue.withValues(
                                alpha: metres > 1000 ? .06 : .08,
                              ),
                              border: Border.all(
                                color: socoBlue.withValues(alpha: .25),
                              ),
                            ),
                          ),
                        ),
                      ),
                  for (final p in visible)
                    Marker(
                      point: p.at(centre),
                      width: 110,
                      height: 96,
                      child: GestureDetector(
                        key: ValueKey('map-pin-${p.name}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          setState(() => selected = p);
                          _map.move(p.at(centre), _map.camera.zoom);
                        },
                        child: Center(
                          child: _PinView(pin: p, active: p == selected),
                        ),
                      ),
                    ),
                  if (demo || _hasDevicePosition)
                    Marker(
                      point: centre,
                      width: 24,
                      height: 24,
                      child: Container(
                        key: const ValueKey('map-own-position'),
                        decoration: BoxDecoration(
                          color: socoBlue,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Color(0x552563EB), blurRadius: 8),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.only(left: 6, bottom: 4),
                  child: Text(
                    '© OpenStreetMap',
                    style: TextStyle(fontSize: 9, color: Color(0xFF64748B)),
                  ),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    _RoundButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Quay lại',
                      onTap: widget.onBack,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: panel,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: line),
                        ),
                        child: Row(
                          children: [
                            AppIcon(
                              Icons.place_outlined,
                              size: 16,
                              color: accent,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                tr(context, 'map.surfaceTitle'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (demo) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: panel,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: line),
                        ),
                        child: Text(
                          tr(context, 'map.illustration'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (demo)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      for (final f in [
                        ('all', 'Tất cả', Icons.explore_outlined),
                        (
                          'friends',
                          'Kết bạn (${_pins.where((p) => p.kind == 'friend').length})',
                          Icons.person_add_alt_1_outlined,
                        ),
                        (
                          'trade',
                          'Mua bán (${_pins.where((p) => p.kind == 'trade').length})',
                          Icons.storefront_outlined,
                        ),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: ValueKey('map-filter-${f.$1}'),
                            avatar: AppIcon(
                              f.$3,
                              size: 16,
                              color: filter == f.$1 ? Colors.white : accent,
                            ),
                            label: Text(f.$2),
                            selected: filter == f.$1,
                            showCheckmark: false,
                            selectedColor: selectedChipColor,
                            backgroundColor: panel,
                            shape: StadiumBorder(side: BorderSide(color: line)),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: filter == f.$1 ? Colors.white : ink,
                            ),
                            onSelected: (_) => setState(() => filter = f.$1),
                          ),
                        ),
                    ],
                  ),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _RoundButton(
                        key: const ValueKey('map-locate'),
                        icon: Icons.my_location_rounded,
                        tooltip: 'Vị trí của tôi',
                        onTap: _locate,
                      ),
                      const SizedBox(height: 8),
                      _RoundButton(
                        key: const ValueKey('map-open-list'),
                        icon: Icons.tune_rounded,
                        tooltip: 'Danh sách & bộ lọc',
                        onTap: widget.onOpenList,
                      ),
                    ],
                  ),
                ),
              ),
              if (demo)
                _bottomCard()
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  child: Material(
                    color: panel,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_locationUnavailable)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  tr(
                                    context,
                                    _hasDevicePosition
                                        ? 'map.locationLastKnown'
                                        : 'map.locationUnavailable',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: muted),
                                ),
                              ),
                            ),
                          Text(
                            tr(context, 'map.noNearbyData'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: ink),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bottomCard() {
    final trade = selected.kind == 'trade';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F0F172A),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD5DDF0),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              UserAvatar(
                name: selected.name,
                size: 48,
                fetchProfileImage: false,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            selected.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: socoText,
                            ),
                          ),
                        ),
                        if (!trade) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            size: 15,
                            color: socoBlue,
                          ),
                        ],
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF1FF),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            selected.label.contains('·')
                                ? selected.label.split('· ').last
                                : selected.label,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: socoBlue,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trade
                          ? 'Sản phẩm gần bạn'
                          : 'Đang bật chia sẻ vị trí · 6 bạn chung',
                      style: const TextStyle(color: socoMuted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('map-chat'),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: const StadiumBorder(),
                    side: const BorderSide(color: Color(0xFFD5DDF0)),
                  ),
                  onPressed:
                      widget.onChat ??
                      () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Nhắn làm quen qua bản đồ sắp có.'),
                        ),
                      ),
                  label: const Text('Nhắn làm quen'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('map-friend'),
                  icon: Icon(
                    trade
                        ? Icons.shopping_bag_outlined
                        : Icons.person_add_alt_1_rounded,
                    size: 17,
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Tính năng kết bạn qua bản đồ sắp có.'),
                    ),
                  ),
                  label: Text(trade ? 'Xem sản phẩm' : 'Kết bạn ngay'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: dark ? scheme.surface : Colors.white,
        side: BorderSide(color: dark ? scheme.outlineVariant : socoLine),
        minimumSize: const Size.square(40),
      ),
      icon: AppIcon(icon, color: dark ? scheme.onSurface : socoText, size: 20),
    );
  }
}

class _PinView extends StatelessWidget {
  const _PinView({required this.pin, required this.active});

  final _Pin pin;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final trade = pin.kind == 'trade';
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: trade ? Colors.white : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? socoBlue : socoLine),
      ),
      child: Text(
        pin.label,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: socoText,
        ),
      ),
    );
    if (trade) {
      return Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 9, 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: active ? socoBlue : socoLine, width: 1.5),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1A0F172A),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: pin.name == 'Planner'
                    ? const Color(0xFF7C3AED)
                    : pin.name == 'MacBook'
                    ? socoBlue
                    : const Color(0xFFF59E0B),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.shopping_bag_outlined,
                size: 13,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                pin.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: socoText,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final size = active ? 52.0 : 44.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFF2563EB), Color(0xFFD946EF), Color(0xFFF59E0B)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x290F172A),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
            child: ClipOval(
              child: UserAvatar(
                name: pin.name,
                size: size - 9,
                fetchProfileImage: false,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        pill,
      ],
    );
  }
}
