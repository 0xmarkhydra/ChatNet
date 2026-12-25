part of '../../../../discover_screen.dart';

/// Location, scanning and nearby results.
extension _DiscoverData on _DiscoverScreenState {
  bool get scanning =>
      mode == _NearbyMode.people ? scanningPeople : loadingPlaces;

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
      _rebuild(() {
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
    _rebuild(() {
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
        _rebuild(() {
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
      _rebuild(() {
        people = objects(result['users']);
        scannedPeopleRadius = radius;
        active = true;
      });
      widget.onPeopleScanned?.call(List<Json>.of(people));
      await _loadRelationships();
    } on ApiError catch (cause) {
      if (mounted && revision == _peopleRevision) {
        _rebuild(() {
          error = cause.status == 429
              ? tr(context, 'explore.wait')
              : cause.toString();
        });
      }
    } catch (cause) {
      if (mounted && revision == _peopleRevision) {
        _rebuild(() => error = cause.toString());
      }
    } finally {
      if (mounted && revision == _peopleRevision) {
        _rebuild(() => scanningPeople = false);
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
    _rebuild(() {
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
      _rebuild(() => placesLocated = true);
      final result = widget.api.isDemo
          ? demoNearbyPlaces(latitude!, longitude!)
          : await loadNearbyPlaces(
              latitude: latitude!,
              longitude: longitude!,
              radiusKm: radius,
              category: requestedCategory,
            );
      if (!mounted || revision != _placesRevision) return;
      _rebuild(() => places = result);
      _centerMap(LatLng(latitude!, longitude!));
    } catch (cause) {
      if (mounted && revision == _placesRevision) {
        _rebuild(() => error = cause.toString());
      }
    } finally {
      if (mounted && revision == _placesRevision) {
        _rebuild(() => loadingPlaces = false);
      }
    }
  }

  void _clearPeople() {
    nearbyLeaseTimer?.cancel();
    if (!mounted) return;
    _rebuild(() {
      active = false;
      people = [];
    });
    widget.onPeopleScanned?.call(const []);
  }

  Future<void> _stop() async {
    if (scanningPeople) return;
    _rebuild(() {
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
        _rebuild(() {
          error = tr(context, 'explore.stopError');
        });
      }
    } finally {
      if (mounted) _rebuild(() => scanningPeople = false);
    }
  }

  Future<void> _friend(Json person) async {
    final id = (person['id'] as num?)?.toInt();
    if (id == null || friendBusyId != null) return;
    final relationship = _relationship(person);
    _rebuild(() => friendBusyId = id);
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
      if (mounted) _rebuild(() => friendBusyId = null);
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
}
