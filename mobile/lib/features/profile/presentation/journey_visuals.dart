import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../public_post_location.dart';
import 'journey_data.dart';

class JourneyHero extends StatelessWidget {
  const JourneyHero({
    super.key,
    required this.groups,
    required this.stats,
    required this.go,
    this.onCheckIn,
  });
  final Map<String, List<Json>> groups;
  final List<(String, String, int)> stats;
  final ValueChanged<int> go;
  final VoidCallback? onCheckIn;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pins = groups.values
        .expand((posts) => posts)
        .map((p) => parseMapCheckIn(namedPostCheckIn(p)))
        .whereType<MapCheckIn>()
        .toList();
    final names = groups.keys.toList();
    String t(String key) => tr(context, 'profile.travel$key');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 260,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  itemCount: names.isEmpty ? 1 : names.length,
                  itemBuilder: (context, i) {
                    final posts = names.isEmpty ? <Json>[] : groups[names[i]]!;
                    final urls = memories(
                      posts,
                      [],
                    ).where((m) => m['kind'] == 'image');
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [colors.primary, colors.tertiary],
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const Center(
                            child: AppIcon(
                              LucideIcons.mountainSnow,
                              size: 96,
                              color: Colors.white24,
                            ),
                          ),
                          if (urls.isNotEmpty) _photo(urls.first['url']),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black45,
                                  Colors.transparent,
                                  Colors.black87,
                                ],
                              ),
                            ),
                          ),
                          PositionedDirectional(
                            start: 16,
                            end: 16,
                            bottom: 18,
                            child: InkWell(
                              onTap: posts.isEmpty ? onCheckIn : () => go(1),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    posts.isEmpty ? t('First') : names[i],
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (posts.isNotEmpty)
                                    Text(
                                      "${t('CheckIn')} · ${posts.length}",
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  if (names.length > 1)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: LinearProgressIndicator(
                                        value: (i + 1) / names.length,
                                        color: Colors.white,
                                        backgroundColor: Colors.white38,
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
                ),
                PositionedDirectional(
                  top: 10,
                  start: 14,
                  end: 12,
                  child: Row(
                    children: [
                      const AppIcon(LucideIcons.compass, color: Colors.white),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          t('Footprints'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.black38,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => JourneyMap(pins),
                          ),
                        ),
                        icon: const AppIcon(LucideIcons.map, size: 16),
                        label: Text(t('Map')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, c) => Wrap(
              children: [
                for (final stat in stats)
                  SizedBox(
                    width: c.maxWidth / (c.maxWidth >= 550 ? 4 : 2),
                    child: InkWell(
                      onTap: () => go(stat.$3),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stat.$2,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              t(stat.$1),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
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
      ),
    );
  }
}

class JourneyMap extends StatelessWidget {
  const JourneyMap(this.pins, {super.key, this.embedded = false});
  final List<MapCheckIn> pins;
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    final points = pins.map((p) => LatLng(p.latitude, p.longitude)).toList();
    final map = FlutterMap(
      options: MapOptions(
        initialCenter: points.isEmpty ? const LatLng(16, 107) : points.first,
        initialZoom: points.isEmpty ? 5 : 11,
        initialCameraFit: points.toSet().length > 1
            ? CameraFit.coordinates(
                coordinates: points,
                padding: const EdgeInsets.all(44),
                maxZoom: 14,
              )
            : null,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'vn.soco.mobile',
        ),
        MarkerLayer(
          markers: [
            for (int i = 0; i < points.length; i++)
              Marker(
                point: points[i],
                width: 48,
                height: 48,
                child: Tooltip(
                  triggerMode: TooltipTriggerMode.tap,
                  message: pins[i].name,
                  child: AppIcon(
                    LucideIcons.mapPin,
                    size: 32,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
        if (points.isEmpty)
          Align(
            alignment: Alignment.topCenter,
            child: Chip(label: Text(tr(context, 'profile.travelEmpty'))),
          ),
        Align(
          alignment: Alignment.bottomRight,
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.surface,
            ),
            onPressed: () =>
                launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
            child: const Text('© OpenStreetMap contributors'),
          ),
        ),
      ],
    );
    if (embedded) return map;
    return Scaffold(
      appBar: SkyAppBar(
        scene: SkyScene.profile,
        title: tr(context, 'profile.travelMap'),
      ),
      body: SafeArea(child: map),
    );
  }
}

Widget _photo(String url, {bool full = false}) => Image.network(
  url,
  fit: full ? BoxFit.contain : BoxFit.cover,
  cacheWidth: full ? null : 900,
  errorBuilder: (_, _, _) => const Center(child: AppIcon(LucideIcons.imageOff)),
);

class JourneyGallery extends StatelessWidget {
  const JourneyGallery({super.key, required this.media, this.onOpen});
  final List<Json> media;
  final ValueChanged<int>? onOpen;
  @override
  Widget build(BuildContext context) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisSpacing: 5,
      crossAxisSpacing: 5,
    ),
    itemCount: media.length,
    itemBuilder: (context, i) {
      final m = media[i];
      final video = m['kind'] == 'video';
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: InkWell(
            onTap: () {
              if (video) {
                if (m['postId'] != null && onOpen != null) {
                  onOpen!(m['postId']);
                  return;
                }
                final uri = Uri.tryParse(m['url']);
                if (uri != null && uri.scheme == 'https') launchUrl(uri);
                return;
              }
              showDialog<void>(
                context: context,
                builder: (ctx) => Dialog.fullscreen(
                  child: Scaffold(
                    appBar: SkyAppBar(
                      scene: SkyScene.profile,
                      title: m['place']?.toString() ?? '',
                      actions: [
                        if (m['postId'] != null && onOpen != null)
                          IconButton(
                            tooltip: tr(ctx, 'profile.travelOpenPost'),
                            onPressed: () {
                              Navigator.pop(ctx);
                              onOpen!(m['postId']);
                            },
                            icon: const AppIcon(LucideIcons.arrowUpRight),
                          ),
                      ],
                    ),
                    body: Center(
                      child: InteractiveViewer(
                        child: _photo(m['url'], full: true),
                      ),
                    ),
                  ),
                ),
              );
            },
            child: Semantics(
              label: m['place'],
              child: video
                  ? const Center(child: AppIcon(LucideIcons.play))
                  : _photo(m['url']),
            ),
          ),
        ),
      );
    },
  );
}

class JourneyMemoryRail extends StatelessWidget {
  const JourneyMemoryRail({
    super.key,
    required this.albums,
    required this.onAlbum,
  });

  final List<JourneyAlbum> albums;
  final ValueChanged<JourneyAlbum> onAlbum;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dates = MaterialLocalizations.of(context);
    final captionHeight = MediaQuery.textScalerOf(context).scale(38) + 22;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth * .42)
            .clamp(104.0, 240.0)
            .toDouble();
        final photoHeight = width * .72;
        return SizedBox(
          height: photoHeight + captionHeight,
          child: ListView.separated(
            key: const PageStorageKey('journey-recent-albums'),
            scrollDirection: Axis.horizontal,
            itemCount: albums.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final album = albums[i];
              final place = album.place.isEmpty
                  ? tr(context, 'profile.travelMemories')
                  : album.place;
              final date = album.date;
              return SizedBox(
                width: width,
                child: Material(
                  color: theme.colorScheme.surface,
                  child: InkWell(
                    key: ValueKey(album.key),
                    onTap: () => onAlbum(album),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: photoHeight,
                          child: JourneyAlbumCover(album),
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            10,
                            8,
                            10,
                            4,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                place,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0,
                                  height: 1.35,
                                ),
                              ),
                              if (date != null)
                                Text(
                                  dates.formatShortDate(date.toLocal()),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: 0,
                                    height: 1.35,
                                    color: theme.brightness == Brightness.light
                                        ? const Color(0xff526582)
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

void openJourneyAlbum(
  BuildContext context,
  JourneyAlbum album,
  ValueChanged<int>? onOpenPost,
) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: SkyAppBar(
          scene: SkyScene.profile,
          title: album.place.isEmpty
              ? tr(context, 'profile.travelMemories')
              : album.place,
          actions: [
            if (album.media.first['postId'] case final int postId)
              if (onOpenPost != null)
                IconButton(
                  tooltip: tr(context, 'profile.travelOpenPost'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onOpenPost(postId);
                  },
                  icon: const AppIcon(LucideIcons.arrowUpRight),
                ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(8),
          children: [JourneyGallery(media: album.media, onOpen: onOpenPost)],
        ),
      ),
    ),
  );
}

class JourneyAlbumCover extends StatelessWidget {
  const JourneyAlbumCover(this.album, {super.key});

  final JourneyAlbum album;

  @override
  Widget build(BuildContext context) {
    final cover = album.cover;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: cover['kind'] == 'video'
          ? const Center(child: AppIcon(LucideIcons.play))
          : _photo(cover['url'] as String),
    );
  }
}
