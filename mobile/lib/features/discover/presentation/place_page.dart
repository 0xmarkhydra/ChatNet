import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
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

  Widget _saveButton(Json p) => IconButton(
    tooltip: tr(
      context,
      p['saved'] == true ? 'discover.unsavePlace' : 'discover.savePlace',
    ),
    onPressed: saving ? null : () => _save(p),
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
        Wrap(
          spacing: 8,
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
            SizedBox(
              height: 280,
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
                        style: TextStyle(color: Colors.black, fontSize: 11),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (final p in visible)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const AppIcon(LucideIcons.mapPin),
              title: Text(p['name'].toString()),
              subtitle: Text(
                [
                  p['kind'] == 'province'
                      ? tr(context, 'discover.province')
                      : p['province'].toString(),
                  if (position != null)
                    distances[p]! < 100
                        ? '< 100 m'
                        : '${(distances[p]! / 1000).toStringAsFixed(1)} km',
                ].join(' · '),
              ),
              trailing: widget.picker ? null : _saveButton(p),
              onTap: () => _open(p),
            ),
        ],
        Text(tr(context, 'discover.placeCredits')),
      ],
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
    final place = [
      ...items,
      ...all,
    ].where((p) => p['id'] == selected).firstOrNull;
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
        ListTile(
          title: Text(
            place['name'].toString(),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          subtitle: Text(
            place['kind'] == 'province'
                ? tr(context, 'discover.province')
                : place['province'].toString(),
          ),
          trailing: _saveButton(place),
        ),
        if (related.isNotEmpty) ...[
          Text(tr(context, 'discover.relatedPlaces')),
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
        Text(tr(context, 'discover.placeCredits')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: selected == null || widget.initialId != null,
    onPopInvokedWithResult: (popped, result) {
      if (!popped && mounted) setState(() => selected = null);
    },
    child: Scaffold(
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'discover.places'),
      ),
      body: SafeArea(child: selected == null ? _list() : _detail()),
    ),
  );
}
