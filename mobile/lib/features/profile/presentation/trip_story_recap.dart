import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// What a finished trip adds up to, from its planned stops alone: nothing
/// is shared that the traveller did not already put in their plan.
class TripStory {
  const TripStory({
    required this.title,
    required this.range,
    required this.days,
    required this.stops,
    required this.places,
    this.photo,
    this.photoPlace,
    this.busiestDay,
    this.busiestStops = 0,
  });

  /// Builds the story of [trip] from its [stages]. [dayLabel] formats a
  /// `yyyy-mm-dd` day for display.
  factory TripStory.from(
    Json trip,
    List<Json> stages, {
    required String range,
    required String Function(String day) dayLabel,
  }) {
    final title = [trip['title'], trip['destination']]
        .map((v) => (v ?? '').toString().trim())
        .firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final ordered = [...stages]
      ..sort(
        (a, b) =>
            (a['day'] ?? '').toString().compareTo((b['day'] ?? '').toString()),
      );
    final seen = <String>{};
    final places = [
      for (final stage in ordered)
        if ((stage['placeName'] ?? '').toString().trim() case final place
            when place.isNotEmpty && seen.add(place.toLowerCase()))
          place,
    ];
    final perDay = <String, int>{};
    for (final stage in ordered) {
      final day = (stage['day'] ?? '').toString();
      if (day.length >= 10) perDay[day] = (perDay[day] ?? 0) + 1;
    }
    final busiest = perDay.entries.fold<MapEntry<String, int>?>(
      null,
      (best, e) => best == null || e.value > best.value ? e : best,
    );
    // The stop with the most photos stands for the trip.
    Json? moment;
    var most = 0;
    for (final stage in ordered) {
      final photos = objects(
        stage['photos'],
      ).where((p) => (p['url'] ?? '').toString().trim().isNotEmpty).toList();
      if (photos.length > most) {
        most = photos.length;
        moment = {...photos.first, 'place': stage['placeName']};
      }
    }
    final start = DateTime.tryParse((trip['startDate'] ?? '').toString());
    final end = DateTime.tryParse((trip['endDate'] ?? '').toString());
    final days = start != null && end != null && !end.isBefore(start)
        ? end.difference(start).inDays + 1
        : perDay.length;
    return TripStory(
      title: title,
      range: range,
      days: days,
      stops: stages.length,
      places: places,
      photo: moment?['url']?.toString().trim(),
      photoPlace: (moment?['place'] ?? '').toString().trim(),
      busiestDay: busiest == null ? null : dayLabel(busiest.key),
      busiestStops: busiest?.value ?? 0,
    );
  }

  final String title;
  final String range;
  final int days;
  final int stops;
  final List<String> places;
  final String? photo;
  final String? photoPlace;
  final String? busiestDay;
  final int busiestStops;

  /// The frames worth showing: a frame with nothing to say is left out.
  List<TripStoryFrame> get frames => [
    TripStoryFrame.intro,
    if (stops > 0 && days > 0) TripStoryFrame.numbers,
    if (places.isNotEmpty) TripStoryFrame.places,
    if ((photo ?? '').isNotEmpty) TripStoryFrame.moment,
    if (busiestDay != null && busiestStops >= 2) TripStoryFrame.busiest,
    TripStoryFrame.outro,
  ];
}

enum TripStoryFrame { intro, numbers, places, moment, busiest, outro }

/// Full-screen story of a finished trip. Frames move on by themselves;
/// tapping the left third goes back and anything else goes forward.
/// Reduce motion keeps each frame until it is tapped.
class TripStoryRecap extends StatefulWidget {
  const TripStoryRecap({super.key, required this.story, this.share});

  final TripStory story;

  /// Shares the current frame's picture; defaults to the system sheet.
  final Future<void> Function(Uint8List png)? share;

  static const frameTime = Duration(seconds: 5);

  static Future<void> open(BuildContext context, TripStory story) =>
      Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<void>(
          fullscreenDialog: true,
          transitionDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : SocoTokens.motionSlow,
          pageBuilder: (_, _, _) => TripStoryRecap(story: story),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );

  @override
  State<TripStoryRecap> createState() => _TripStoryRecapState();
}

class _TripStoryRecapState extends State<TripStoryRecap>
    with TickerProviderStateMixin {
  late final AnimationController _clock;
  late final AnimationController _enter;
  final _frameKey = GlobalKey();
  int _index = 0;
  bool _sharing = false;

  List<TripStoryFrame> get _frames => widget.story.frames;

  @override
  void initState() {
    super.initState();
    _clock =
        AnimationController(
          vsync: this,
          duration: TripStoryRecap.frameTime,
          // Reduce motion is read from MediaQuery below.
          animationBehavior: AnimationBehavior.preserve,
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) _go(1);
        });
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _play();
    }
  }

  void _play() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 0;
      _enter.value = 1;
      return;
    }
    unawaited(_enter.forward(from: 0));
    // The last frame stays until the traveller closes or shares it.
    if (_index < _frames.length - 1) unawaited(_clock.forward(from: 0));
  }

  void _go(int step) {
    final next = (_index + step).clamp(0, _frames.length - 1);
    if (next == _index) {
      if (step < 0) _play();
      return;
    }
    setState(() => _index = next);
    _clock.stop();
    _play();
  }

  Future<void> _shareFrame() async {
    final boundary =
        _frameKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || _sharing) return;
    setState(() => _sharing = true);
    _clock.stop();
    final failed = tr(context, 'profile.storyShareFailed');
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('no picture');
      final png = data.buffer.asUint8List();
      final share = widget.share;
      if (share != null) {
        await share(png);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(png, mimeType: 'image/png')],
            fileNameOverrides: ['sovo-trip-story.png'],
          ),
        );
      }
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final ground = HSLColor.fromColor(
      s.secondary,
    ).withSaturation(.55).withLightness(.2).toColor();
    final frame = _frames[_index];
    final close = MaterialLocalizations.of(context).closeButtonTooltip;
    return Scaffold(
      key: const ValueKey('trip-story'),
      backgroundColor: ground,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final width = MediaQuery.sizeOf(context).width;
                _go(details.localPosition.dx < width / 3 ? -1 : 1);
              },
              child: RepaintBoundary(
                key: _frameKey,
                child: ColoredBox(
                  color: ground,
                  child: AnimatedBuilder(
                    animation: _enter,
                    builder: (context, _) => _FrameView(
                      key: ValueKey('trip-story-frame-${frame.name}'),
                      frame: frame,
                      story: widget.story,
                      enter: _enter.value,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SocoTokens.space3,
                SocoTokens.space2,
                SocoTokens.space2,
                0,
              ),
              child: Column(
                children: [
                  ExcludeSemantics(
                    child: AnimatedBuilder(
                      animation: _clock,
                      builder: (context, _) => Row(
                        children: [
                          for (var i = 0; i < _frames.length; i++) ...[
                            if (i > 0) const SizedBox(width: SocoTokens.space1),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  SocoTokens.radiusFull,
                                ),
                                child: LinearProgressIndicator(
                                  key: ValueKey('trip-story-bar-$i'),
                                  minHeight: 3,
                                  value: i < _index
                                      ? 1
                                      : i > _index
                                      ? 0
                                      // Without motion the current bar is full.
                                      : MediaQuery.disableAnimationsOf(context)
                                      ? 1
                                      : _clock.value,
                                  color: s.onPrimary,
                                  backgroundColor: s.onPrimary.withValues(
                                    alpha: .3,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(context, 'profile.storyBrand'),
                          style: TextStyle(
                            fontSize: SocoTokens.label,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                            color: context.sovo.text,
                          ).copyWith(color: s.onPrimary),
                        ),
                      ),
                      Semantics(
                        label: tr(context, 'profile.storyFrame')
                            .replaceAll('{i}', '${_index + 1}')
                            .replaceAll('{n}', '${_frames.length}'),
                        liveRegion: true,
                        child: const SizedBox.square(dimension: 1),
                      ),
                      IconButton(
                        key: const ValueKey('trip-story-close'),
                        tooltip: close,
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(SocoTokens.touch),
                          backgroundColor: s.onPrimary.withValues(alpha: .14),
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: AppIcon(LucideIcons.x, color: s.onPrimary),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: SocoTokens.space4,
            right: SocoTokens.space4,
            bottom: 0,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: SocoTokens.space5),
              child: FilledButton.icon(
                key: const ValueKey('trip-story-share'),
                onPressed: _sharing ? null : _shareFrame,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: s.onPrimary,
                  foregroundColor: ground,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                  ),
                  textStyle: socoButtonLabel.copyWith(
                    fontSize: SocoTokens.subtitle,
                  ),
                ),
                icon: AppIcon(LucideIcons.share, color: ground),
                label: Text(tr(context, 'profile.storyShare')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FrameView extends StatelessWidget {
  const _FrameView({
    super.key,
    required this.frame,
    required this.story,
    required this.enter,
  });

  final TripStoryFrame frame;
  final TripStory story;
  final double enter;

  /// Each line rises into place a little after the one above it.
  Widget _rise(int order, Widget child) {
    final t = Curves.easeOutCubic.transform(
      ((enter - order * .15) / .55).clamp(0.0, 1.0),
    );
    return Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final on = s.onPrimary;
    final lead =
        TextStyle(
          fontSize: SocoTokens.subtitle,
          fontWeight: FontWeight.w700,
          height: 1.35,
          color: context.sovo.text,
        ).copyWith(
          color: HSLColor.fromColor(s.warning).withLightness(.8).toColor(),
        );
    final huge =
        TextStyle(
          fontSize: SocoTokens.page,
          fontWeight: FontWeight.w700,
          height: 1.35,
          color: context.sovo.text,
        ).copyWith(
          color: on,
          fontSize: SocoTokens.display * 3.4,
          height: .95,
          fontWeight: FontWeight.w700,
          letterSpacing: -2,
        );
    final big = TextStyle(
      fontSize: SocoTokens.page,
      fontWeight: FontWeight.w700,
      height: 1.35,
      color: context.sovo.text,
    ).copyWith(color: on, fontSize: SocoTokens.display * 1.3);
    final body = TextStyle(
      fontSize: SocoTokens.subtitle,
      fontWeight: FontWeight.w700,
      height: 1.35,
      color: context.sovo.text,
    ).copyWith(color: on);
    String t(String key) => tr(context, key);

    final content = switch (frame) {
      TripStoryFrame.intro => [
        _rise(0, Text(t('profile.storyIntro'), style: lead)),
        _rise(
          1,
          Text(
            story.title,
            key: const ValueKey('trip-story-title'),
            style: big,
          ),
        ),
        if (story.range.isNotEmpty) _rise(2, Text(story.range, style: body)),
      ],
      TripStoryFrame.numbers => [
        _rise(0, Text(t('profile.storyDaysLead'), style: lead)),
        _rise(
          1,
          Text(
            t('profile.storyDays').replaceAll('{n}', '${story.days}'),
            style: huge,
          ),
        ),
        _rise(
          2,
          Text(
            t('profile.storyStops').replaceAll('{n}', '${story.stops}'),
            style: body,
          ),
        ),
      ],
      TripStoryFrame.places => [
        _rise(0, Text(t('profile.storyPlacesLead'), style: lead)),
        _rise(
          1,
          Text(
            t(
              'profile.storyPlacesCount',
            ).replaceAll('{n}', '${story.places.length}'),
            style: huge,
          ),
        ),
        const SizedBox(height: SocoTokens.space4),
        _rise(
          2,
          Wrap(
            spacing: SocoTokens.space2,
            runSpacing: SocoTokens.space2,
            children: [
              for (final place in story.places.take(8))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SocoTokens.space3,
                    vertical: SocoTokens.space1 + 2,
                  ),
                  decoration: BoxDecoration(
                    color: on.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                  ),
                  child: Text(
                    place,
                    style: TextStyle(
                      fontSize: SocoTokens.label,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                      color: context.sovo.text,
                    ).copyWith(color: on),
                  ),
                ),
            ],
          ),
        ),
      ],
      TripStoryFrame.moment => [
        _rise(0, Text(t('profile.storyPhotoLead'), style: lead)),
        const SizedBox(height: SocoTokens.space3),
        _rise(
          1,
          ClipRRect(
            borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: Image.network(
                story.photo!,
                key: const ValueKey('trip-story-photo'),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: on.withValues(alpha: .12),
                  child: Center(
                    child: AppIcon(LucideIcons.imageOff, color: on),
                  ),
                ),
              ),
            ),
          ),
        ),
        if ((story.photoPlace ?? '').isNotEmpty) ...[
          const SizedBox(height: SocoTokens.space2),
          _rise(2, Text(story.photoPlace!, style: body)),
        ],
      ],
      TripStoryFrame.busiest => [
        _rise(0, Text(t('profile.storyBusyLead'), style: lead)),
        _rise(1, Text(story.busiestDay!, style: big)),
        _rise(
          2,
          Text(
            t('profile.storyBusy').replaceAll('{n}', '${story.busiestStops}'),
            style: body,
          ),
        ),
      ],
      TripStoryFrame.outro => [
        _rise(0, Text(story.title, style: lead)),
        _rise(1, Text(t('profile.storyOutro'), style: big)),
      ],
    };
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _Blobs(
              colors: [s.like, s.warning, s.secondary],
              seed: frame.index,
              grow: Curves.easeOutBack.transform(enter.clamp(0.0, 1.0)),
            ),
          ),
        ),
        Padding(
          // Room for the bars above and the share button below.
          padding: const EdgeInsets.fromLTRB(
            SocoTokens.space5,
            128,
            SocoTokens.space5,
            120,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: frame == TripStoryFrame.moment
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              for (final child in content)
                Flexible(fit: FlexFit.loose, child: child),
            ],
          ),
        ),
      ],
    );
  }
}

/// Three soft shapes in the corners, placed differently on each frame.
class _Blobs extends CustomPainter {
  _Blobs({required this.colors, required this.seed, required this.grow});

  final List<Color> colors;
  final int seed;
  final double grow;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed * 7 + 3);
    for (final (i, colour) in colors.indexed) {
      final r = size.shortestSide * (.14 + random.nextDouble() * .16) * grow;
      final right = (i + seed).isEven;
      final centre = Offset(
        right
            ? size.width * (.85 + random.nextDouble() * .2)
            : size.width * (-.05 + random.nextDouble() * .2),
        // Low on the frame and hugging the sides, away from the words.
        size.height * (.7 + random.nextDouble() * .22),
      );
      canvas.drawCircle(
        centre,
        r,
        Paint()..color = colour.withValues(alpha: .55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Blobs old) =>
      old.seed != seed || old.grow != grow || old.colors != colors;
}
