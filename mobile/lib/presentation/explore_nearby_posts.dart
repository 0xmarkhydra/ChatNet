import '../core/utils/post_extras.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../api.dart';
import '../widgets.dart';
import '../media_viewer.dart';
import '../theme.dart';

/// PWA ExplorePosts equivalent. Location is requested only by the search button,
/// never publishes the user's location to the nearby-people endpoint.
class ExploreNearbyPosts extends StatefulWidget {
  const ExploreNearbyPosts({
    super.key,
    required this.api,
    required this.preview,
    required this.onViewAll,
    this.onOpenPost,
    this.query = '',
  });
  final Api api;
  final bool preview;
  final String query;
  final VoidCallback onViewAll;
  final ValueChanged<int>? onOpenPost;

  @override
  State<ExploreNearbyPosts> createState() => _ExploreNearbyPostsState();
}

class _ExploreNearbyPostsState extends State<ExploreNearbyPosts> {
  int radius = 5, revision = 0;
  double? latitude, longitude;
  bool locating = false, loading = false, failedAppend = false;
  String error = '';
  List<Json> posts = [];
  Json? cursor;

  @override
  void dispose() {
    revision++;
    super.dispose();
  }

  Future<void> _locate() async {
    if (locating) return;
    final attempt = ++revision;
    setState(() {
      locating = true;
      loading = false;
      error = '';
      latitude = null;
      longitude = null;
      posts = [];
      cursor = null;
    });
    try {
      double lat, lon;
      if (widget.api.isDemo) {
        lat = 10.7769;
        lon = 106.7009;
      } else {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw const ApiError('Dịch vụ vị trí đang tắt.');
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          throw const ApiError('Cần quyền vị trí để tìm bài viết gần bạn.');
        }
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
        lat = position.latitude;
        lon = position.longitude;
      }
      if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
        throw const ApiError('Tọa độ không hợp lệ.');
      }
      if (!mounted || attempt != revision) return;
      setState(() {
        latitude = lat;
        longitude = lon;
        locating = false;
      });
      await _load();
    } catch (cause) {
      if (mounted && attempt == revision) {
        setState(() {
          locating = false;
          error = cause.toString();
        });
      }
    }
  }

  Future<void> _load({bool append = false}) async {
    if (latitude == null || longitude == null || (append && cursor == null)) {
      return;
    }
    final attempt = ++revision;
    final selectedRadius = radius;
    final next = append ? cursor : null;
    setState(() {
      loading = true;
      error = '';
      failedAppend = append;
      if (!append) {
        posts = [];
        cursor = null;
      }
    });
    try {
      final result = object(
        await widget.api.request('POST', '/api/posts/nearby', {
          'latitude': latitude,
          'longitude': longitude,
          'radiusKm': selectedRadius,
          'limit': 15,
          'cursor': ?next,
        }),
      );
      if (!mounted || attempt != revision) return;
      bool validDistance(Object? d) =>
          d is int && d >= 0 && d <= selectedRadius * 1000;
      final rawCursor = result['nextCursor'];
      if (result['posts'] is! List ||
          (rawCursor != null &&
              (rawCursor is! Map ||
                  rawCursor['id'] is! int ||
                  (rawCursor['id'] as int) < 1 ||
                  !validDistance(rawCursor['distanceMeters'])))) {
        throw const FormatException('Dữ liệu bài viết gần đây không hợp lệ.');
      }
      final seen = posts.map((p) => p['id']).toSet();
      final valid = objects(result['posts'])
          .where(
            (p) =>
                p['id'] is int &&
                (p['id'] as int) > 0 &&
                p['visibility'] == 'public' &&
                p['author'] is String &&
                p['content'] is String &&
                validDistance(p['distanceMeters']) &&
                seen.add(p['id']),
          )
          .toList();
      setState(() {
        posts = [...posts, ...valid];
        cursor = rawCursor == null ? null : object(rawCursor);
      });
    } catch (_) {
      if (mounted && attempt == revision) {
        setState(() => error = 'Không tải được bài viết công khai.');
      }
    } finally {
      if (mounted && attempt == revision) setState(() => loading = false);
    }
  }

  List<Json> get visiblePosts => posts
      .where(
        (post) =>
            "${post['content'] ?? ''} ${post['author'] ?? ''} ${post['authorDisplayName'] ?? ''}"
                .toLowerCase()
                .contains(widget.query.trim().toLowerCase()),
      )
      .toList();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.location_on_outlined, color: socoBlue),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bài viết quanh bạn',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Bài viết công khai gần nhất',
                          style: TextStyle(color: socoMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (widget.preview && latitude != null)
                    TextButton(
                      onPressed: widget.onViewAll,
                      child: const Text('Xem tất cả'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<int>(
                    key: const ValueKey('explore-post-radius'),
                    value: radius,
                    items: [
                      for (final km in [1, 5, 10, 25, 50])
                        DropdownMenuItem(value: km, child: Text('$km km')),
                    ],
                    onChanged: locating
                        ? null
                        : (value) {
                            if (value == null || value == radius) return;
                            setState(() => radius = value);
                            if (latitude != null) _load();
                          },
                  ),
                  FilledButton.icon(
                    key: const ValueKey('explore-locate-posts'),
                    onPressed: locating ? null : _locate,
                    icon: const Icon(Icons.my_location_rounded, size: 17),
                    label: Text(
                      latitude == null
                          ? 'Tìm bài viết gần bạn'
                          : 'Cập nhật vị trí',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Chỉ tìm bài viết công khai. Vị trí của bạn dùng để tìm kiếm, không đăng lên hồ sơ.',
                style: TextStyle(fontSize: 12, color: socoMuted),
              ),
            ],
          ),
        ),
      ),
      if (locating || loading)
        const Center(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          ),
        ),
      if (error.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Text(error),
                TextButton(
                  onPressed: () => latitude == null
                      ? _locate()
                      : _load(append: failedAppend),
                  child: const Text('Thử lại'),
                ),
              ],
            ),
          ),
        ),
      if (!locating && !loading && error.isEmpty && visiblePosts.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              latitude == null
                  ? 'Chọn bán kính và dùng vị trí để khám phá bài viết công khai quanh bạn.'
                  : 'Không có bài viết công khai trong bán kính $radius km.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      for (final post in (widget.preview ? visiblePosts.take(3) : visiblePosts))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(
                      name:
                          post['authorDisplayName']?.toString() ??
                          post['author'].toString(),
                      username: post['author'].toString(),
                      size: 40,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            post['authorDisplayName']?.toString() ??
                                post['author'].toString(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const Text(
                            'Công khai',
                            style: TextStyle(fontSize: 11, color: socoMuted),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: Text(
                        (post['distanceMeters'] as int) < 100
                            ? 'Dưới 100 m'
                            : '${((post['distanceMeters'] as int) / 1000).toStringAsFixed(1)} km',
                        textAlign: TextAlign.end,
                        style: const TextStyle(color: socoBlue),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  postPreviewText(post['content']),
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
                for (final media in objects(post['attachments']).take(3))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 360),
                        child: AttachmentView(attachment: media),
                      ),
                    ),
                  ),
                const Divider(),
                TextButton.icon(
                  key: ValueKey('explore-open-post-${post['id']}'),
                  onPressed: widget.onOpenPost == null
                      ? null
                      : () => widget.onOpenPost!(post['id'] as int),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Xem bài viết'),
                ),
              ],
            ),
          ),
        ),
      if (!widget.preview && cursor != null && !loading && error.isEmpty)
        OutlinedButton(
          onPressed: () => _load(append: true),
          child: const Text('Tải thêm bài viết'),
        ),
    ],
  );
}
