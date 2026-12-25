part of '../../../../discover_screen.dart';

/// People and place results.
extension _DiscoverResults on _DiscoverScreenState {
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
            icon: LucideIcons.users,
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
            icon: LucideIcons.users,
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
                style: TextStyle(color: context.sovo.text2, fontSize: 13),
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
              for (final id in nearbyCategories.keys)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    label: Text(tr(context, 'nearby.cat.$id')),
                    selected: category == id,
                    onSelected: scanning
                        ? null
                        : (_) {
                            _rebuild(() => category = id);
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
            icon: LucideIcons.map,
            title: tr(context, 'explore.findPlaces'),
            description: tr(context, 'explore.allow'),
            action: FilledButton.icon(
              onPressed: () => _loadPlaces(locate: true),
              icon: const AppIcon(LucideIcons.locateFixed),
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
                    icon: AppIcon(LucideIcons.list),
                    tooltip: tr(context, 'explore.list'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: AppIcon(LucideIcons.map),
                    tooltip: tr(context, 'explore.map'),
                  ),
                ],
                selected: {mapView},
                showSelectedIcon: false,
                onSelectionChanged: (value) {
                  _rebuild(() => mapView = value.first);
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
                                _rebuild(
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
                          color: context.sovo.surface,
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
                                icon: const AppIcon(LucideIcons.locateFixed),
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
                                icon: const AppIcon(LucideIcons.plus),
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
                                icon: const AppIcon(LucideIcons.minus),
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
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF0F172A),
                            ),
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
              icon: LucideIcons.searchX,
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
                      _rebuild(() {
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
                      backgroundColor: context.sovo.primarySoft,
                      foregroundColor: context.sovo.accent,
                      child: Text('${index + 1}'),
                    ),
                    title: Text(
                      visible[index]['name']?.toString() ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${nearbyCategories.containsKey(visible[index]['category']) ? tr(context, 'nearby.cat.${visible[index]['category']}') : visible[index]['kind']}'
                      ' · ${_distanceLabel(context, (visible[index]['distanceKm'] as num?)?.toDouble())}'
                      '${_placeDetails(visible[index])}',
                      maxLines: 3,
                    ),
                    trailing: IconButton(
                      tooltip: tr(context, 'explore.route'),
                      onPressed: () => _directions(visible[index]),
                      icon: const AppIcon(LucideIcons.navigation),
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
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.sovo.surface,
        border: Border.all(color: context.sovo.line),
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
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
          AppIcon(
            LucideIcons.circleAlert,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}
