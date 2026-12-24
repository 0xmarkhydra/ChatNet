import 'dart:async';

import 'package:flutter/material.dart';
import '../../../../api.dart';
import '../../../../theme.dart';
import '../../../../localization.dart';
import '../../../../media_viewer.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import 'feed_attachment_image.dart';
import 'feed_video_preview.dart';
import 'feed_video_engagement_bar.dart';

class FeedPostMedia extends StatefulWidget {
  const FeedPostMedia({
    super.key,
    required this.items,
    this.post,
    this.onAction,
    this.onLike,
  });

  final List<Json> items;
  final Json? post;
  final Future<void> Function(String)? onAction;
  final Future<void> Function()? onLike;

  @override
  State<FeedPostMedia> createState() => _FeedPostMediaState();
}

class _FeedPostMediaState extends State<FeedPostMedia> {
  late List<Json> _items;
  late Widget _media;
  ValueNotifier<Json>? _viewerPost;
  bool _opening = false;

  static Object? _identity(Json item) {
    final ref = item['storageRef'];
    return ref is String && ref.isNotEmpty ? ref : item['url'];
  }

  static bool _sameMedia(List<Json> a, List<Json> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (_identity(a[i]) != _identity(b[i]) ||
          (a[i]['kind'] == 'video' && a[i]['url'] != b[i]['url']) ||
          a[i]['kind'] != b[i]['kind']) {
        return false;
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _items = widget.items.map((item) => {...item}).toList();
    _media = _buildMedia();
  }

  @override
  void didUpdateWidget(covariant FeedPostMedia oldWidget) {
    super.didUpdateWidget(oldWidget);
    final viewer = _viewerPost;
    final post = widget.post;
    if (viewer != null && post != null && post['id'] == viewer.value['id']) {
      scheduleMicrotask(() {
        if (mounted && identical(_viewerPost, viewer)) viewer.value = {...post};
      });
    }
    if (!_sameMedia(_items, widget.items)) {
      _items = widget.items.map((item) => {...item}).toList();
      _media = _buildMedia();
    }
  }

  Future<void> _open(BuildContext context, int index) async {
    if (_opening || index >= widget.items.length) return;
    final items = widget.items;
    final item = items[index];
    if (item['kind'] != 'image') {
      _opening = true;
      final post = widget.post;
      final viewer = post == null ? null : ValueNotifier<Json>({...post});
      _viewerPost = viewer;
      try {
        await openAttachment(
          context,
          item['kind'] == 'video'
              ? {
                  ...item,
                  'url': feedAttachmentImageUrl(item['url']?.toString() ?? ''),
                }
              : item,
          buildActions: viewer == null || widget.onAction == null
              ? null
              : (close) => ValueListenableBuilder<Json>(
                  valueListenable: viewer,
                  builder: (context, current, _) => FeedVideoEngagementBar(
                    post: current,
                    onLike: !mounted || widget.onLike == null
                        ? null
                        : () {
                            if (mounted &&
                                widget.post?['id'] == current['id']) {
                              final like = widget.onLike;
                              if (like != null) unawaited(like());
                            }
                          },
                    onAction: close,
                  ),
                ),
          onAction: (action) async {
            if (mounted && widget.post?['id'] == post?['id']) {
              await widget.onAction?.call(action);
            }
          },
        );
      } finally {
        _viewerPost = null;
        _opening = false;
        viewer?.dispose();
      }
      return;
    }
    final images = <Json>[];
    final heroTags = <Object>[];
    for (final (i, entry) in items.indexed) {
      if (entry['kind'] != 'image') continue;
      images.add(entry);
      heroTags.add(_heroTag(i));
    }
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SocoTokens.motionNormal;
    // A page route (not a dialog) so the tapped image flies into the viewer
    // and back; still transparent and on the root navigator, as before.
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: duration,
        reverseTransitionDuration: duration,
        pageBuilder: (_, _, _) => FeedImageViewer(
          images: images,
          initialIndex: images.indexOf(item),
          heroTags: heroTags,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  /// Unique to this post's media, so one author's posts never share a tag.
  late final Object _heroScope = Object();
  Object _heroTag(int index) => ('feed-image', _heroScope, index);

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _media);

  Widget _buildMedia() {
    final items = _items;
    Widget tile(int index, BoxFit fit) {
      final item = items[index];
      final media = InkWell(
        key: ValueKey('feed-media-$index'),
        onTap: () => _open(context, index),
        child: _MediaHero(
          tag: item['kind'] == 'image' ? _heroTag(index) : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
            child: item['kind'] == 'image'
                ? FeedAttachmentImage(
                    attachment: item,
                    fit: fit,
                    errorBuilder: (_, _, _) {
                      final latestUrl = widget.items.length > index
                          ? widget.items[index]['url']?.toString() ?? ''
                          : '';
                      if (latestUrl.isNotEmpty && latestUrl != item['url']) {
                        return FeedAttachmentImage(
                          attachment: widget.items[index],
                          fit: fit,
                          errorBuilder: (_, _, _) =>
                              const AppIcon(LucideIcons.imageOff),
                        );
                      }
                      return const SizedBox(
                        height: 120,
                        child: Center(
                          child: AppIcon(
                            LucideIcons.imageOff,
                            color: socoMuted,
                          ),
                        ),
                      );
                    },
                  )
                : item['kind'] == 'video'
                ? FeedVideoPreview(
                    key: ValueKey(item['url']),
                    url: feedAttachmentImageUrl(item['url']?.toString() ?? ''),
                  )
                : const SizedBox(
                    height: 200,
                    width: double.infinity,
                    child: ColoredBox(
                      color: socoNavy,
                      child: Center(
                        child: AppIcon(
                          LucideIcons.play,
                          color: Colors.white,
                          size: 56,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      );
      // The picture has no text, so the tile carries the spoken name.
      return Builder(
        builder: (context) => Semantics(
          button: true,
          label: tr(
            context,
            item['kind'] == 'video' ? 'media.play' : 'feed.openMedia',
          ),
          child: media,
        ),
      );
    }

    if (items.length == 1) {
      return SizedBox(
        width: double.infinity,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 380),
          child: tile(0, BoxFit.cover),
        ),
      );
    }
    return LayoutBuilder(
      builder: (_, constraints) => SizedBox(
        height: 224,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: SocoTokens.space2),
          itemBuilder: (_, index) => SizedBox(
            width: constraints.maxWidth * .85,
            // TH-01: each slide of the peeking carousel shows "1/2".
            child: Stack(
              fit: StackFit.expand,
              children: [
                tile(index, BoxFit.cover),
                PositionedDirectional(
                  top: SocoTokens.space2,
                  end: SocoTokens.space2,
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      child: Container(
                        key: ValueKey('feed-media-counter-$index'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC0F172A),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${index + 1}/${items.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FeedImageViewer extends StatefulWidget {
  const FeedImageViewer({
    super.key,
    required this.images,
    required this.initialIndex,
    this.heroTags,
  });

  final List<Json> images;
  final int initialIndex;

  /// One per image: the tag of its tile in the feed, so it flies back there.
  final List<Object>? heroTags;

  @override
  State<FeedImageViewer> createState() => FeedImageViewerState();
}

class FeedImageViewerState extends State<FeedImageViewer>
    with SingleTickerProviderStateMixin {
  final _zoom = TransformationController();
  late final AnimationController _animation;
  final _pointers = <int>{};
  Offset? _start;
  int? _pointer;
  bool? _vertical;
  bool _closing = false;
  late int _index = widget.initialIndex;
  double _offset = 0, _settleFrom = 0, _settleTo = 0;

  bool get _atRest => _zoom.value.getMaxScaleOnAxis() <= 1.01;

  void _down(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_closing) return;
    if (_pointers.length != 1 || !_atRest) {
      _start = null;
      _pointer = null;
      if (_offset > 0) _settle(false);
      return;
    }
    if (_animation.isAnimating) return;
    _start = event.position;
    _pointer = event.pointer;
    _vertical = null;
  }

  void _move(PointerMoveEvent event) {
    final start = _start;
    if (_closing ||
        start == null ||
        event.pointer != _pointer ||
        _pointers.length != 1 ||
        !_atRest) {
      return;
    }
    final delta = event.position - start;
    if (_vertical == null && delta.distance > 8) {
      _vertical = delta.dy > 0 && delta.dy.abs() > delta.dx.abs() * 1.3;
    }
    if (_vertical == true) {
      setState(
        () => _offset = delta.dy
            .clamp(0.0, MediaQuery.sizeOf(context).height)
            .toDouble(),
      );
    }
  }

  void _end(PointerEvent event, {bool cancel = false}) {
    _pointers.remove(event.pointer);
    if (event.pointer != _pointer) return;
    final start = _start;
    final delta = start == null ? Offset.zero : event.position - start;
    final swipe =
        !cancel &&
        _vertical == false &&
        _atRest &&
        delta.dx.abs() >= 48 &&
        delta.dx.abs() > delta.dy.abs() * 1.3;
    _pointer = null;
    _start = null;
    _vertical = null;
    final threshold = (MediaQuery.sizeOf(context).height * .23).clamp(
      0.0,
      180.0,
    );
    if (_offset > 0) {
      _settle(!cancel && _offset >= threshold);
    } else if (swipe) {
      _showImage(_index + (delta.dx < 0 ? 1 : -1));
    }
  }

  void _showImage(int index) {
    if (_closing ||
        index < 0 ||
        index >= widget.images.length ||
        index == _index) {
      return;
    }
    _zoom.value = Matrix4.identity();
    setState(() => _index = index);
  }

  Future<void> _settle(bool close) async {
    if (_closing) return;
    _closing = close;
    _settleFrom = _offset;
    _settleTo = close ? MediaQuery.sizeOf(context).height : 0;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _offset = _settleTo);
    } else {
      await _animation.forward(from: 0).orCancel.catchError((Object _) {});
    }
    if (close && mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  void initState() {
    super.initState();
    // Made here, not on first use: a viewer closed by its button never
    // touches it, and creating a ticker during dispose is unsafe.
    _animation =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 260),
        )..addListener(() {
          setState(
            () => _offset =
                _settleFrom +
                (_settleTo - _settleFrom) *
                    Curves.easeOutCubic.transform(_animation.value),
          );
        });
  }

  @override
  void dispose() {
    _animation.dispose();
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final backdrop = (1 - _offset / (height * .75)).clamp(0.0, 1.0);
    return Material(
      color: Colors.black.withValues(alpha: backdrop),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _end,
                onPointerCancel: (event) => _end(event, cancel: true),
                child: Transform.translate(
                  offset: Offset(0, _offset),
                  child: Transform.scale(
                    scale: 1 - (_offset / 1800).clamp(0.0, .18),
                    child: InteractiveViewer(
                      transformationController: _zoom,
                      minScale: 1,
                      maxScale: 5,
                      child: Center(
                        child: _MediaHero(
                          tag: widget.heroTags?.elementAtOrNull(_index),
                          child: FeedAttachmentImage(
                            attachment: widget.images[_index],
                            key: ValueKey('feed-gallery-image-$_index'),
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const AppIcon(
                              LucideIcons.imageOff,
                              color: Colors.white70,
                              size: 64,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!_closing)
              Positioned(
                top: 10,
                left: 10,
                child: IconButton(
                  tooltip: tr(context, 'common.close'),
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white12,
                    foregroundColor: Colors.white70,
                    shape: const CircleBorder(),
                  ),
                  icon: const AppIcon(LucideIcons.x, size: SocoTokens.iconLg),
                ),
              ),
            if (!_closing && widget.images.length > 1)
              Positioned(
                left: SocoTokens.space3,
                right: SocoTokens.space3,
                bottom: SocoTokens.space3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _galleryButton(
                      'feed.previousImage',
                      LucideIcons.chevronLeft,
                      _index > 0 ? () => _showImage(_index - 1) : null,
                    ),
                    Text(
                      '${_index + 1} / ${widget.images.length}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    _galleryButton(
                      'feed.nextImage',
                      LucideIcons.chevronRight,
                      _index + 1 < widget.images.length
                          ? () => _showImage(_index + 1)
                          : null,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _galleryButton(String label, IconData icon, VoidCallback? onPressed) =>
      IconButton(
        tooltip: tr(context, label),
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white12,
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white38,
          shape: const CircleBorder(),
        ),
        icon: AppIcon(icon),
      );
}

/// A Hero when there is a tag and motion is allowed; otherwise just [child].
class _MediaHero extends StatelessWidget {
  const _MediaHero({required this.tag, required this.child});
  final Object? tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tag = this.tag;
    if (tag == null || MediaQuery.disableAnimationsOf(context)) return child;
    return Hero(tag: tag, child: child);
  }
}

class TranslatedPostText extends StatefulWidget {
  const TranslatedPostText({
    super.key,
    required this.text,
    required this.api,
    required this.cache,
    required this.target,
    required this.onOpen,
    required this.colored,
    this.maxLines = 5,
    this.fontSize = SocoTokens.subtitle,
    this.linkFontSize = SocoTokens.label,
  });

  final String text, target;
  final Api api;
  final Map<(String, String), Future<String>> cache;
  final VoidCallback onOpen;
  final bool colored;
  final int? maxLines;
  final double fontSize, linkFontSize;

  @override
  State<TranslatedPostText> createState() => TranslatedPostTextState();
}

class TranslatedPostTextState extends State<TranslatedPostText> {
  String? translated;
  bool original = false, failed = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TranslatedPostText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text ||
        widget.target != oldWidget.target ||
        widget.api != oldWidget.api) {
      _load();
    }
  }

  Future<void> _load() async {
    final attempt = ++revision;
    translated = null;
    original = false;
    failed = false;
    final text = widget.text;
    final target = widget.target.trim();
    if (target.isEmpty || text.trim().isEmpty) return;
    final cache = widget.cache;
    final api = widget.api;
    final key = (target, text);
    final future = cache.putIfAbsent(key, () async {
      final result = object(
        await api.request('POST', '/api/translate', {
          'text': text,
          'target': target,
        }),
      );
      final value = result['translatedText']?.toString();
      if (value == null || value.trim().isEmpty) {
        throw StateError('Empty translation');
      }
      return value;
    });
    if (cache.length > 200) cache.remove(cache.keys.first);
    try {
      final value = await future;
      if (!mounted || revision != attempt) return;
      setState(() => translated = value);
    } catch (_) {
      if (identical(cache[key], future)) cache.remove(key);
      if (!mounted || revision != attempt) return;
      setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final canToggle = translated != null && translated != widget.text;
    final visible = original ? widget.text : translated ?? widget.text;
    final style = TextStyle(
      fontSize: widget.fontSize,
      height: 1.4,
      color: widget.colored
          ? Colors.white
          : (dark ? colors.onSurface : socoText),
      fontWeight: widget.colored ? FontWeight.w700 : FontWeight.normal,
    );
    final linkStyle = TextStyle(
      fontSize: widget.linkFontSize,
      fontWeight: FontWeight.w500,
      color: widget.colored
          ? Colors.white70
          : (dark ? colors.onSurfaceVariant : socoMuted),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The toggle is a child node, so the tap target gets its own name.
        Semantics(
          label: tr(context, 'feed.openPost'),
          child: InkWell(
            onTap: widget.onOpen,
            child: Text.rich(
              TextSpan(
                text: visible,
                children: [
                  if (canToggle)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: InkWell(
                          onTap: () => setState(() => original = !original),
                          child: Text(
                            tr(
                              context,
                              original
                                  ? 'feed.showTranslation'
                                  : 'feed.showOriginal',
                            ),
                            style: linkStyle,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              style: style,
              maxLines: widget.maxLines,
              overflow: widget.maxLines == null
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              textAlign: widget.colored ? TextAlign.center : TextAlign.start,
            ),
          ),
        ),
        if (failed)
          InkWell(
            onTap: () => setState(() {
              _load();
            }),
            child: Text(
              tr(context, 'feed.translationFailed'),
              style: linkStyle,
            ),
          ),
      ],
    );
  }
}
