import 'localization.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'core/theme/soco_dark_theme.dart';
import 'nearby_places.dart';
import 'theme.dart';
import 'widgets.dart';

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
  bool get scanning =>
      mode == _NearbyMode.people ? scanningPeople : loadingPlaces;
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

  Future<({double latitude, double longitude})> _position() async {
    if (widget.api.isDemo) {
      return (latitude: 10.7769, longitude: 106.7009);
    }
    final gpsError = tr(context, 'explore.gps');
    final permissionError = tr(context, 'explore.permission');
    final invalidPosition = tr(context, 'explore.invalid');
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw ApiError(gpsError);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw ApiError(permissionError);
    }
    final value = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );
    if (!value.latitude.isFinite ||
        !value.longitude.isFinite ||
        value.latitude.abs() > 85.05112878 ||
        value.longitude.abs() > 180) {
      throw ApiError(invalidPosition);
    }
    return (latitude: value.latitude, longitude: value.longitude);
  }

  Future<void> _loadRelationships() async {
    final refresh = widget.refreshRelationships;
    if (refresh != null) return refresh();
    try {
      final responses = await Future.wait([
        widget.api.request('GET', '/api/friends'),
        widget.api.request('GET', '/api/friends/requests'),
      ]);
      if (!mounted) return;
      setState(() {
        friends = objects(responses[0]);
        friendRequests = objects(responses[1]);
      });
    } catch (_) {
      // Relationship data is supplemental to nearby discovery.
    }
  }

  String _relationship(Json person) {
    final shared = widget.relationshipOf;
    if (shared != null) return shared(person);
    final id = person['id'];
    if (friends.any((item) => item['id'] == id)) return 'accepted';
    for (final item in friendRequests) {
      if (item['id'] == id) {
        return item['direction'] == 'incoming' ? 'incoming' : 'outgoing';
      }
    }
    return 'none';
  }

  String _friendLabel(Json person) => switch (_relationship(person)) {
    'accepted' => tr(context, 'explore.chat'),
    'incoming' => tr(context, 'explore.friendAccept'),
    'outgoing' => tr(context, 'explore.friendCancel'),
    _ => tr(context, 'explore.friendInvite'),
  };

  Future<void> _scanPeople() async {
    if (scanningPeople) return;
    final revision = ++_peopleRevision;
    final radius = peopleRadius;
    setState(() {
      scanningPeople = true;
      error = '';
    });
    try {
      final position = await _position();
      if (!mounted || revision != _peopleRevision) return;
      final result = object(
        await widget.api.request('POST', '/api/users/nearby', {
          'latitude': position.latitude,
          'longitude': position.longitude,
          'radiusKm': radius,
        }),
      );
      if (!mounted || revision != _peopleRevision) return;
      final expires = DateTime.tryParse(result['expiresAt']?.toString() ?? '');
      nearbyLeaseTimer?.cancel();
      final now = DateTime.now();
      if (expires == null) {
        // The server may be sharing even without a usable deadline. Keep
        // revocation available but never retain undated nearby results.
        setState(() {
          active = true;
          people = [];
          error = tr(context, 'explore.expiryError');
        });
        widget.onPeopleScanned?.call(const []);
        return;
      }
      if (!expires.isAfter(now)) {
        _clearPeople();
        return;
      }
      nearbyLeaseTimer = Timer(expires.difference(now), _clearPeople);
      setState(() {
        people = objects(result['users']);
        scannedPeopleRadius = radius;
        active = true;
      });
      widget.onPeopleScanned?.call(List<Json>.of(people));
      await _loadRelationships();
    } on ApiError catch (cause) {
      if (mounted && revision == _peopleRevision) {
        setState(() {
          error = cause.status == 429
              ? tr(context, 'explore.wait')
              : cause.toString();
        });
      }
    } catch (cause) {
      if (mounted && revision == _peopleRevision) {
        setState(() => error = cause.toString());
      }
    } finally {
      if (mounted && revision == _peopleRevision) {
        setState(() => scanningPeople = false);
      }
    }
  }

  void _centerMap(LatLng position, {double zoom = 14}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || mode != _NearbyMode.places || !mapView) return;
      try {
        mapController.move(position, zoom);
      } catch (_) {
        // The map may have been disposed while switching tabs.
      }
    });
  }

  Future<void> _loadPlaces({bool locate = false}) async {
    final revision = ++_placesRevision;
    final radius = placeRadius;
    final requestedCategory = category;
    setState(() {
      loadingPlaces = true;
      error = '';
      places = [];
      selectedPlace = null;
    });
    try {
      if (locate || latitude == null || longitude == null) {
        final position = await _position();
        if (!mounted || revision != _placesRevision) return;
        latitude = position.latitude;
        longitude = position.longitude;
      }
      if (!mounted || revision != _placesRevision) return;
      setState(() => placesLocated = true);
      final result = widget.api.isDemo
          ? demoNearbyPlaces(latitude!, longitude!)
          : await loadNearbyPlaces(
              latitude: latitude!,
              longitude: longitude!,
              radiusKm: radius,
              category: requestedCategory,
            );
      if (!mounted || revision != _placesRevision) return;
      setState(() => places = result);
      _centerMap(LatLng(latitude!, longitude!));
    } catch (cause) {
      if (mounted && revision == _placesRevision) {
        setState(() => error = cause.toString());
      }
    } finally {
      if (mounted && revision == _placesRevision) {
        setState(() => loadingPlaces = false);
      }
    }
  }

  void _clearPeople() {
    nearbyLeaseTimer?.cancel();
    if (!mounted) return;
    setState(() {
      active = false;
      people = [];
    });
    widget.onPeopleScanned?.call(const []);
  }

  Future<void> _stop() async {
    if (scanningPeople) return;
    setState(() {
      scanningPeople = true;
      error = '';
    });
    try {
      await widget.api.request('DELETE', '/api/users/nearby');
      if (!mounted) return;
      ++_peopleRevision;
      _clearPeople();
      _show(tr(context, 'explore.stop'));
    } catch (_) {
      if (mounted) {
        setState(() {
          error = tr(context, 'explore.stopError');
        });
      }
    } finally {
      if (mounted) setState(() => scanningPeople = false);
    }
  }

  Future<void> _friend(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null || friendBusyId != null) return;
    final relationship = _relationship(person);
    setState(() => friendBusyId = id);
    try {
      if (relationship == 'accepted') {
        final room = object(
          await widget.api.request('POST', '/api/conversations/direct', {
            'username': person['username'],
          }),
        );
        if (!mounted) return;
        if (widget.onOpenConversation != null) {
          widget.onOpenConversation!(room);
        } else {
          _show(
            tr(
              context,
              'explore.opened',
            ).replaceAll('{user}', person['username'].toString()),
          );
        }
      } else {
        if (relationship == 'incoming') {
          await widget.api.request('POST', '/api/friends/$id/accept');
        } else if (relationship == 'outgoing') {
          await widget.api.request(
            'DELETE',
            '/api/friends/$id?direction=outgoing',
          );
        } else {
          await widget.api.request('POST', '/api/friends/$id');
        }
        await _loadRelationships();
        if (!mounted) return;
        widget.onRelationshipChanged?.call();
        _show(switch (relationship) {
          'incoming' => tr(context, 'explore.accept'),
          'outgoing' => tr(context, 'explore.cancel'),
          _ => tr(context, 'explore.sent'),
        });
      }
    } catch (_) {
      if (mounted) _show(tr(context, 'explore.friendActionFailed'));
    } finally {
      if (mounted) setState(() => friendBusyId = null);
    }
  }

  Future<void> _directions(Json place) async {
    final route =
        '${latitude ?? ''},${longitude ?? ''};'
        '${place['latitude']},${place['longitude']}';
    final uri = Uri.https('www.openstreetmap.org', '/directions', {
      'engine': 'fossgis_osrm_car',
      'route': route,
    });
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) _show(tr(context, 'explore.directionsError'));
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  List<Json> get _visiblePeople {
    final query = widget.query.trim().replaceFirst('@', '').toLowerCase();
    return people.where((person) {
      return query.isEmpty ||
          '${person['displayName']} ${person['username']}'
              .toLowerCase()
              .contains(query);
    }).toList()..sort(
      (left, right) => ((left['distanceKm'] as num?)?.toDouble() ?? 999)
          .compareTo((right['distanceKm'] as num?)?.toDouble() ?? 999),
    );
  }

  List<Json> get _visiblePlaces {
    final query = widget.query.trim().toLowerCase();
    return places.where((place) {
      final categoryMatch = category == 'all' || place['category'] == category;
      final textMatch =
          query.isEmpty ||
          '${place['name']} ${place['address']}'.toLowerCase().contains(query);
      final withinRadius =
          ((place['distanceKm'] as num?)?.toDouble() ?? 999) <= placeRadius;
      return categoryMatch && textMatch && withinRadius;
    }).toList();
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final headingColor = dark ? SocoDarkColors.ink : socoNavy;
    final mutedColor = dark ? SocoDarkColors.muted : socoMuted;
    final surfaceColor = dark ? SocoDarkColors.surface : Colors.white;
    final borderColor = dark ? SocoDarkColors.line : socoLine;
    final peopleMode = mode == _NearbyMode.people;
    final visiblePeople = _visiblePeople;
    final visiblePlaces = _visiblePlaces;
    return ColoredBox(
      color: dark ? SocoDarkColors.canvas : socoCanvas,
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
                              color: headingColor,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (peopleMode) ...[
                          Text(
                            tr(context, 'explore.visibility'),
                            style: TextStyle(fontSize: 12, color: mutedColor),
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
                            icon: Icons.people_outline_rounded,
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
                            icon: Icons.location_on_outlined,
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
                    Divider(height: 1, color: borderColor),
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
                            backgroundColor: surfaceColor,
                            foregroundColor: dark ? colors.onSurface : socoNavy,
                            side: BorderSide(color: borderColor),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          icon: scanning
                              ? _ProgressIcon(
                                  color: dark
                                      ? SocoDarkColors.accentText
                                      : socoBlue,
                                )
                              : const Icon(Icons.refresh_rounded, size: 21),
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
                          Icon(
                            Icons.shield_outlined,
                            color: dark
                                ? SocoDarkColors.muted
                                : const Color(0xFF748579),
                            size: 17,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tr(context, 'explore.privacy'),
                              style: TextStyle(
                                color: dark
                                    ? SocoDarkColors.muted
                                    : const Color(0xFF6C7E72),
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
                        color: headingColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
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

  Widget _people(List<Json> visible) {
    return Column(
      children: [
        if (scanningPeople && visible.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (!active && visible.isEmpty)
          EmptyState(
            icon: Icons.people_outline_rounded,
            title: tr(context, 'explore.findPeople'),
            description: tr(context, 'explore.visibleOnly'),
            action: FilledButton(
              onPressed: scanning ? null : _scanPeople,
              child: Text(
                scanning
                    ? tr(context, 'explore.searching')
                    : tr(context, 'explore.start'),
              ),
            ),
          )
        else if (visible.isEmpty)
          EmptyState(
            icon: Icons.people_outline_rounded,
            title: widget.query.trim().isEmpty
                ? tr(context, 'explore.noPeople')
                : tr(context, 'explore.noResult'),
            description: widget.query.trim().isEmpty
                ? tr(context, 'explore.radiusHint')
                : tr(context, 'explore.otherName'),
            action: FilledButton(
              onPressed: widget.query.trim().isEmpty
                  ? _scanPeople
                  : widget.onSearchScopeChanged,
              child: Text(
                widget.query.trim().isEmpty
                    ? tr(context, 'explore.again')
                    : tr(context, 'explore.clear'),
              ),
            ),
          )
        else ...[
          if (scannedPeopleRadius != peopleRadius)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr(
                  context,
                  'explore.radiusChanged',
                ).replaceAll('{km}', scannedPeopleRadius.toString()),
                style: const TextStyle(color: socoMuted, fontSize: 12),
              ),
            ),
          _resultPanel(
            children: [
              for (final person in visible)
                ListTile(
                  key: ValueKey('nearby-person-${person['id']}'),
                  leading: UserAvatar(
                    name:
                        person['displayName']?.toString() ??
                        person['username']?.toString() ??
                        '',
                    username: person['username']?.toString(),
                    online: person['online'] == true,
                    fetchProfileImage: !widget.api.isDemo,
                  ),
                  title: Text(
                    person['displayName']?.toString() ??
                        person['username']?.toString() ??
                        '',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '@${person['username']} · '
                    '${_distanceLabel(context, (person['distanceKm'] as num?)?.toDouble())}',
                  ),
                  trailing: TextButton(
                    key: ValueKey('nearby-friend-action-${person['id']}'),
                    onPressed: friendBusyId != null
                        ? null
                        : () => _friend(person),
                    child: friendBusyId == person['id']
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_friendLabel(person)),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _places(List<Json> visible) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in nearbyCategories.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    label: Text(entry.value),
                    selected: category == entry.key,
                    onSelected: scanning
                        ? null
                        : (_) {
                            setState(() => category = entry.key);
                            if (placesLocated) _loadPlaces();
                          },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (!placesLocated && !scanning)
          EmptyState(
            icon: Icons.map_outlined,
            title: tr(context, 'explore.findPlaces'),
            description: tr(context, 'explore.allow'),
            action: FilledButton.icon(
              onPressed: () => _loadPlaces(locate: true),
              icon: const Icon(Icons.my_location_rounded),
              label: Text(tr(context, 'explore.current')),
            ),
          )
        else if (placesLocated && latitude != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  scanning
                      ? tr(context, 'explore.updating')
                      : tr(
                          context,
                          'explore.placeCount',
                        ).replaceAll('{n}', visible.length.toString()),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.list_rounded),
                    tooltip: tr(context, 'explore.list'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.map_outlined),
                    tooltip: tr(context, 'explore.map'),
                  ),
                ],
                selected: {mapView},
                showSelectedIcon: false,
                onSelectionChanged: (value) {
                  setState(() => mapView = value.first);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (mapView) ...[
            SizedBox(
              height: 300,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: FlutterMap(
                  mapController: mapController,
                  options: MapOptions(
                    initialCenter: LatLng(latitude!, longitude!),
                    initialZoom: 14,
                    minZoom: 3,
                    maxZoom: 19,
                    backgroundColor: const Color(0xFFE8EFF4),
                  ),
                  children: [
                    if (widget.api.isDemo)
                      const Positioned.fill(
                        child: CustomPaint(painter: _StreetMapPainter()),
                      )
                    else
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'vn.soco.mobile',
                      ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: LatLng(latitude!, longitude!),
                          width: 34,
                          height: 34,
                          child: const _CurrentLocationMarker(),
                        ),
                        for (var index = 0; index < visible.length; index++)
                          Marker(
                            point: LatLng(
                              (visible[index]['latitude'] as num).toDouble(),
                              (visible[index]['longitude'] as num).toDouble(),
                            ),
                            width: 42,
                            height: 42,
                            child: _PlaceMarker(
                              key: ValueKey(
                                'nearby-map-marker-${visible[index]['id']}',
                              ),
                              index: index + 1,
                              selected:
                                  selectedPlace ==
                                  visible[index]['id']?.toString(),
                              onTap: () {
                                setState(
                                  () => selectedPlace = visible[index]['id']
                                      ?.toString(),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Material(
                          color: Colors.white,
                          elevation: 2,
                          borderRadius: BorderRadius.circular(11),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: const ValueKey('nearby-map-my-location'),
                                tooltip: tr(context, 'explore.home'),
                                onPressed: () =>
                                    _centerMap(LatLng(latitude!, longitude!)),
                                icon: const Icon(Icons.my_location_rounded),
                              ),
                              IconButton(
                                key: const ValueKey('nearby-map-zoom-in'),
                                tooltip: tr(context, 'explore.zoomIn'),
                                onPressed: () => _centerMap(
                                  mapController.camera.center,
                                  zoom: (mapController.camera.zoom + 1)
                                      .clamp(3, 19)
                                      .toDouble(),
                                ),
                                icon: const Icon(Icons.add_rounded),
                              ),
                              IconButton(
                                key: const ValueKey('nearby-map-zoom-out'),
                                tooltip: tr(context, 'explore.zoomOut'),
                                onPressed: () => _centerMap(
                                  mapController.camera.center,
                                  zoom: (mapController.camera.zoom - 1)
                                      .clamp(3, 19)
                                      .toDouble(),
                                ),
                                icon: const Icon(Icons.remove_rounded),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Align(
                      alignment: Alignment.bottomRight,
                      child: ColoredBox(
                        color: Colors.white70,
                        child: Padding(
                          padding: EdgeInsets.all(3),
                          child: Text(
                            '© OpenStreetMap',
                            style: TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (!scanning && error.isEmpty && visible.isEmpty)
            EmptyState(
              icon: Icons.search_off_rounded,
              title: tr(context, 'explore.noPlaces'),
              description: tr(context, 'explore.adjust'),
            )
          else
            _resultPanel(
              children: [
                for (var index = 0; index < visible.length; index++)
                  ListTile(
                    key: ValueKey('nearby-place-${visible[index]['id']}'),
                    selected: visible[index]['id']?.toString() == selectedPlace,
                    onTap: () {
                      final place = visible[index];
                      setState(() {
                        selectedPlace = place['id']?.toString();
                        mapView = true;
                      });
                      _centerMap(
                        LatLng(
                          (place['latitude'] as num).toDouble(),
                          (place['longitude'] as num).toDouble(),
                        ),
                        zoom: 16,
                      );
                    },
                    leading: CircleAvatar(
                      backgroundColor: socoSoftBlue,
                      foregroundColor: socoBlue,
                      child: Text('${index + 1}'),
                    ),
                    title: Text(
                      visible[index]['name']?.toString() ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${nearbyCategories[visible[index]['category']] ?? visible[index]['kind']}'
                      ' · ${_distanceLabel(context, (visible[index]['distanceKm'] as num?)?.toDouble())}'
                      '${_placeDetails(visible[index])}',
                      maxLines: 3,
                    ),
                    trailing: IconButton(
                      tooltip: tr(context, 'explore.route'),
                      onPressed: () => _directions(visible[index]),
                      icon: const Icon(Icons.navigation_outlined),
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _resultPanel({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: socoLine),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(children: children),
      ),
    );
  }

  Widget _error() {
    if (error.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: Color(0xFFBE123C)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              error,
              style: const TextStyle(color: Color(0xFFBE123C)),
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = dark ? SocoDarkColors.accentText : socoBlue;
    final inactiveColor = dark ? SocoDarkColors.muted : const Color(0xFF7D8BA4);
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
            Icon(icon, size: 19, color: selected ? activeColor : inactiveColor),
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const ValueKey('nearby-radius'),
      width: 84,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: dark ? SocoDarkColors.surface : Colors.white,
        border: Border.all(color: dark ? SocoDarkColors.line : socoLine),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<double>(
          value: value,
          isExpanded: true,
          dropdownColor: dark ? SocoDarkColors.surfaceSoft : Colors.white,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 19,
            color: dark ? SocoDarkColors.muted : const Color(0xFF37517D),
          ),
          style: TextStyle(
            color: dark ? SocoDarkColors.ink : const Color(0xFF37517D),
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
        color: socoBlue.withValues(alpha: .2),
        shape: BoxShape.circle,
      ),
      child: const Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: socoBlue,
            shape: BoxShape.circle,
            border: Border.fromBorderSide(
              BorderSide(color: Colors.white, width: 3),
            ),
          ),
          child: SizedBox.square(dimension: 18),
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
          color: selected ? socoOrange : socoBlue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)],
        ),
        child: Center(
          child: Text(
            '$index',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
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
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} km';
}

String _placeDetails(Json place) {
  final details = [
    place['address']?.toString(),
    place['openingHours']?.toString(),
  ].where((item) => item != null && item.isNotEmpty);
  return details.isEmpty ? '' : '\n${details.join(' · ')}';
}
