import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../core/utils/locale_number.dart';
import 'place_posts.dart';

Future<Json?> pickPlace(BuildContext context, Api api) =>
    Navigator.of(context).push<Json>(
      MaterialPageRoute(builder: (_) => PlacePage(api: api, picker: true)),
    );

Future<void> openPlaces(
  BuildContext context,
  Api api,
  ValueChanged<int>? onOpenPost, [
  String? id,
]) async {
  final post = await Navigator.of(context).push<int>(
    MaterialPageRoute(
      builder: (_) => PlacePage(api: api, initialId: id),
    ),
  );
  if (post != null && context.mounted) onOpenPost?.call(post);
}

class PostPlaceLink extends StatelessWidget {
  const PostPlaceLink({
    super.key,
    required this.api,
    required this.post,
    required this.onOpenPost,
  });
  final Api api;
  final Json post;
  final ValueChanged<int> onOpenPost;
  @override
  Widget build(BuildContext context) {
    final place = post['place'];
    if (place is! Map ||
        place['id'] is! String ||
        post['visibility'] != 'public' ||
        post['communityId'] != null) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        icon: const AppIcon(LucideIcons.mapPin, size: 16),
        label: Text(place['name'].toString()),
        onPressed: () =>
            openPlaces(context, api, onOpenPost, place['id'] as String),
      ),
    );
  }
}

class PlacePage extends StatefulWidget {
  const PlacePage({
    super.key,
    required this.api,
    this.initialId,
    this.picker = false,
  });
  final Api api;
  final String? initialId;
  final bool picker;
  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage> {
  List<Json> all = [], items = [];
  late String? selected = widget.initialId;
  String province = '', query = '';
  bool map = false,
      saved = false,
      loading = true,
      failed = false,
      saving = false,
      denied = false,
      locating = false;
  int radius = 25, revision = 0;
  Timer? timer;
  LatLng? position;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    timer?.cancel();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++revision;
    final api = widget.api;
    final account = api.user['id'];
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final term = Uri.encodeQueryComponent(query);
      final data = <String, Json>{};
      for (var offset = 0; ; offset += 80) {
        if (offset > 8000) throw StateError('Place paging limit');
        final next = offset == 0 ? '' : '&offset=$offset';
        final page = objects(
          await api.request('GET', '/api/feed/places?limit=80&q=$term$next'),
        );
        if (!mounted || generation != revision || api.user['id'] != account) {
          return;
        }
        final size = data.length;
        for (final p in page) {
          data[p['id'] as String] = p;
        }
        if (page.length < 80 || size == data.length) break;
      }
      setState(() {
        items = data.values.toList();
        if (query.isEmpty) all = items;
      });
    } catch (_) {
      if (mounted && generation == revision) setState(() => failed = true);
    } finally {
      if (mounted && generation == revision) setState(() => loading = false);
    }
  }

  void _search(String value) {
    query = value.trim();
    timer?.cancel();
    revision++;
    setState(() => loading = true);
    timer = Timer(const Duration(milliseconds: 280), _load);
  }

  Future<void> _save(Json p) async {
    if (saving || loading) return;
    final on = p['saved'] != true;
    final account = widget.api.user['id'];
    setState(() => saving = true);
    try {
      await widget.api.request(
        on ? 'PUT' : 'DELETE',
        '/api/feed/places/${Uri.encodeComponent(p['id'] as String)}/save',
      );
      if (!mounted || widget.api.user['id'] != account) return;
      setState(() {
        for (final item in [...all, ...items]) {
          if (item['id'] == p['id']) item['saved'] = on;
        }
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'discover.placeFailure'))),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _near() async {
    if (position != null) {
      setState(() => position = null);
      return;
    }
    setState(() => locating = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        throw StateError('denied');
      }
      final point = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (mounted) {
        setState(() {
          position = LatLng(point.latitude, point.longitude);
          denied = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => denied = true);
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  LatLng _point(Json p) => LatLng(
    (p['latitude'] as num).toDouble(),
    (p['longitude'] as num).toDouble(),
  );
  void _open(Json p) {
    if (widget.picker) {
      Navigator.of(context).pop({'id': p['id'], 'name': p['name']});
      return;
    }
    setState(() => selected = p['id'] as String);
  }

  Widget _saveButton(Json p, {bool onScene = false}) => IconButton(
    tooltip: tr(
      context,
      p['saved'] == true ? 'discover.unsavePlace' : 'discover.savePlace',
    ),
    onPressed: saving ? null : () => _save(p),
    style: onScene
        ? null
        : IconButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: context.sovo.accent,
          ),
    icon: AppIcon(
      p['saved'] == true ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
    ),
  );

  Widget _list() {
    final distances = <Json, double>{
      if (position != null)
        for (final p in items) p: const Distance()(position!, _point(p)),
    };
    final visible = items
        .where(
          (p) =>
              (!saved || p['saved'] == true) &&
              (province.isEmpty || p['provinceCode'] == province) &&
              (position == null || distances[p]! <= radius * 1000),
        )
        .toList();
    if (position != null) {
      visible.sort((a, b) => distances[a]!.compareTo(distances[b]!));
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          enabled: all.isNotEmpty || !loading,
          maxLength: 100,
          onChanged: _search,
          controller: searchController,
          decoration: InputDecoration(
            hintText: tr(context, 'discover.placeQuery'),
            counterText: '',
            prefixIcon: const AppIcon(LucideIcons.search),
          ),
        ),
        DropdownButton<String>(
          isExpanded: true,
          value: province,
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(tr(context, 'discover.allRegions')),
            ),
            for (final p in all.where((p) => p['kind'] == 'province'))
              DropdownMenuItem(
                value: p['provinceCode'] as String,
                child: Text(p['name'].toString()),
              ),
          ],
          onChanged: (value) => setState(() => province = value ?? ''),
        ),
        const SizedBox(height: SocoTokens.space2),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: Text(tr(context, 'discover.savedPlaces')),
              selected: saved,
              onSelected: (v) => setState(() => saved = v),
            ),
            FilterChip(
              label: Text(tr(context, 'discover.nearPlaces')),
              selected: position != null,
              onSelected: locating ? null : (_) => _near(),
            ),
            FilterChip(
              label: Text(tr(context, 'discover.map')),
              selected: map,
              onSelected: (v) => setState(() => map = v),
            ),
            if (position != null)
              DropdownButton<int>(
                value: radius,
                items: [
                  for (final n in [5, 10, 25, 50, 100])
                    DropdownMenuItem(value: n, child: Text('$n km')),
                ],
                onChanged: (n) => setState(() => radius = n ?? 25),
              ),
          ],
        ),
        if (denied) Text(tr(context, 'discover.geoOff')),
        if (position != null) Text(tr(context, 'discover.placeDistance')),
        if (loading)
          const LinearProgressIndicator()
        else if (failed)
          TextButton(onPressed: _load, child: Text(tr(context, 'ui.retry')))
        else if (visible.isEmpty)
          Text(tr(context, 'discover.placeEmpty'))
        else ...[
          if (map)
            Container(
              height: 280,
              margin: const EdgeInsets.only(top: SocoTokens.space3),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              ),
              child: FlutterMap(
                key: ValueKey(visible.map((p) => p['id']).join(',')),
                options: MapOptions(
                  initialCameraFit: CameraFit.coordinates(
                    coordinates: visible.map(_point).toList(),
                    padding: const EdgeInsets.all(36),
                    maxZoom: 14,
                  ),
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'vn.soco.mobile',
                  ),
                  MarkerLayer(
                    markers: [
                      for (final p in visible)
                        Marker(
                          point: _point(p),
                          width: 44,
                          height: 44,
                          child: IconButton(
                            tooltip: p['name'].toString(),
                            icon: const AppIcon(LucideIcons.mapPin),
                            onPressed: () => _open(p),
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
                        style: TextStyle(color: Colors.black, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: Column(
              children: [
                for (final p in visible)
                  SovoRow(
                    icon: p['kind'] == 'province'
                        ? LucideIcons.map
                        : LucideIcons.mapPin,
                    color: p['kind'] == 'province'
                        ? SovoTileColors.violet
                        : SovoTileColors.blue,
                    title: p['name'].toString(),
                    subtitle: [
                      p['kind'] == 'province'
                          ? tr(context, 'discover.province')
                          : p['province'].toString(),
                      if (position != null)
                        distances[p]! < 100
                            ? '< 100 m'
                            : '${localeDecimal(context, distances[p]! / 1000)} km',
                    ].join(' · '),
                    trailing: widget.picker ? null : _saveButton(p),
                    onTap: () => _open(p),
                  ),
              ],
            ),
          ),
        ],
        _credits(),
      ],
    );
  }

  Widget _credits() => Padding(
    padding: const EdgeInsets.symmetric(vertical: SocoTokens.space3),
    child: Text(
      tr(context, 'discover.placeCredits'),
      style: TextStyle(fontSize: SocoTokens.caption, color: context.sovo.text2),
    ),
  );

  Json? get _place =>
      [...items, ...all].where((p) => p['id'] == selected).firstOrNull;

  Future<void> _directions(Json place) async {
    final point = _point(place);
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '${point.latitude},${point.longitude}',
    });
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      /* Reported below. */
    }
    if (opened || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'explore.directionsError'))),
    );
  }

  final searchController = TextEditingController();
  Widget _detail() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (failed) {
      return Center(
        child: TextButton(
          onPressed: _load,
          child: Text(tr(context, 'ui.retry')),
        ),
      );
    }
    final place = _place;
    if (place == null) {
      return Center(child: Text(tr(context, 'discover.placeEmpty')));
    }
    final related = all.where(
      (p) => p['id'] != selected && p['provinceCode'] == place['provinceCode'],
    );
    return ListView(
      key: ValueKey(selected),
      padding: const EdgeInsets.all(16),
      children: [
        if (place['latitude'] is num && place['longitude'] is num)
          FilledButton.icon(
            key: const ValueKey('place-directions'),
            onPressed: () => _directions(place),
            icon: const AppIcon(LucideIcons.navigation, size: 18),
            label: Text(tr(context, 'explore.route')),
          ),
        if (related.isNotEmpty) ...[
          SovoSectionTitle(tr(context, 'discover.relatedPlaces')),
          Wrap(
            spacing: 6,
            children: [
              for (final p in related)
                ActionChip(
                  label: Text(p['name'].toString()),
                  onPressed: () => _open(p),
                ),
            ],
          ),
        ],
        PlacePosts(api: widget.api, id: selected!),
        _credits(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final place = selected == null ? null : _place;
    return PopScope(
      canPop: selected == null || widget.initialId != null,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && mounted) setState(() => selected = null);
      },
      child: Scaffold(
        appBar: SkyAppBar(
          scene: SkyScene.explore,
          title: tr(context, 'discover.places'),
          actions: [if (place != null) _saveButton(place, onScene: true)],
          bodyHeight: place == null ? 0 : 84,
          body: place == null
              ? null
              : SkyHeadline(
                  title: place['name'].toString(),
                  caption: place['kind'] == 'province'
                      ? tr(context, 'discover.province')
                      : place['province'].toString(),
                ),
        ),
        body: SafeArea(
          top: false,
          child: selected == null ? _list() : _detail(),
        ),
      ),
    );
  }
}
