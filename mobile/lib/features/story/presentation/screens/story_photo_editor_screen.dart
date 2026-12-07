import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

const _canvas = Size(720, 1280);
const _colors = [
  Colors.white,
  Colors.black,
  Color(0xffffcc00),
  Color(0xffff5978),
  Color(0xff55e0c0),
  Color(0xff88baff),
];

enum StoryPhotoFilter { none, warm, mono, vivid }

class StoryStroke {
  const StoryStroke(this.color, this.points);
  final Color color;
  final List<Offset> points;
}

typedef _Scene = ({
  List<StoryTextLayer> layers,
  List<StoryStroke> strokes,
  StoryPhotoFilter filter,
});

class StoryTextLayer {
  const StoryTextLayer(
    this.text, {
    this.center = const Offset(360, 640),
    this.scale = 1,
    this.rotation = 0,
    this.color = Colors.white,
    this.fontSize = 44,
    this.alignment = TextAlign.center,
    this.font = 'classic',
    this.background = Colors.transparent,
  });
  final String text;
  final Offset center;
  final double scale, rotation;
  final Color color, background;
  final double fontSize;
  final TextAlign alignment;
  final String font;

  StoryTextLayer copyWith({
    String? text,
    Offset? center,
    double? scale,
    double? rotation,
    Color? color,
    double? fontSize,
    TextAlign? alignment,
    String? font,
    Color? background,
  }) => StoryTextLayer(
    text ?? this.text,
    center: center ?? this.center,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    color: color ?? this.color,
    fontSize: fontSize ?? this.fontSize,
    alignment: alignment ?? this.alignment,
    font: font ?? this.font,
    background: background ?? this.background,
  );
}

class EditedStoryPhoto {
  const EditedStoryPhoto(
    this.bytes,
    this.layers, {
    this.strokes = const [],
    this.filter = StoryPhotoFilter.none,
  });
  final Uint8List bytes;
  final List<StoryTextLayer> layers;
  final List<StoryStroke> strokes;
  final StoryPhotoFilter filter;
}

class StoryPhotoEditorScreen extends StatefulWidget {
  const StoryPhotoEditorScreen({
    super.key,
    required this.original,
    this.initialLayers = const [],
    this.initialStrokes = const [],
    this.initialFilter = StoryPhotoFilter.none,
  });
  final Uint8List original;
  final List<StoryTextLayer> initialLayers;
  final List<StoryStroke> initialStrokes;
  final StoryPhotoFilter initialFilter;

  @override
  State<StoryPhotoEditorScreen> createState() => _StoryPhotoEditorScreenState();
}

class _StoryPhotoEditorScreenState extends State<StoryPhotoEditorScreen> {
  ui.Image? _image;
  bool _failed = false, _exporting = false;
  late List<StoryTextLayer> _layers = List.of(widget.initialLayers);
  final _past = <_Scene>[], _future = <_Scene>[];
  late List<StoryStroke> _strokes = List.of(widget.initialStrokes);
  late StoryPhotoFilter _filter = widget.initialFilter;
  bool _drawing = false;
  Color _penColor = Colors.white;
  List<Offset>? _stroke;
  _Scene get _scene =>
      (layers: List.of(_layers), strokes: List.of(_strokes), filter: _filter);
  void _restore(_Scene scene) {
    _layers = scene.layers;
    _strokes = scene.strokes;
    _filter = scene.filter;
    _selected = null;
  }

  int? _selected;
  _Scene? _beforeDrag;
  StoryTextLayer? _dragStart;
  Offset _fingerStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(widget.original);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final factor = (1280 / descriptor.width).clamp(0.0, 1.0);
      final heightFactor = (1280 / descriptor.height).clamp(0.0, factor);
      codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * heightFactor).round().clamp(1, 1280),
        targetHeight: (descriptor.height * heightFactor).round().clamp(1, 1280),
      );
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _image = frame.image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  void _remember(_Scene before) {
    _past.add(before);
    if (_past.length > 40) _past.removeAt(0);
    _future.clear();
  }

  void _change(List<StoryTextLayer> next, [int? selected]) {
    setState(() {
      _remember(_scene);
      _layers = next;
      _selected = selected;
    });
  }

  void _undo() {
    if (_past.isEmpty) return;
    setState(() {
      _future.add(_scene);
      _restore(_past.removeLast());
    });
  }

  void _redo() {
    if (_future.isEmpty) return;
    setState(() {
      _past.add(_scene);
      _restore(_future.removeLast());
    });
  }

  Future<void> _text() async {
    final selected = _selected;
    final existing = selected == null ? null : _layers[selected];
    final controller = TextEditingController(text: existing?.text ?? '');
    try {
      final text = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr(context, 'story.addText')),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 200,
            maxLines: 4,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: Text(tr(context, 'common.save')),
            ),
          ],
        ),
      );
      if (!mounted || text == null || text.isEmpty) return;
      final next = List<StoryTextLayer>.of(_layers);
      if (existing != null) {
        next[selected!] = existing.copyWith(text: text);
        _change(next, selected);
      } else if (next.length < 20) {
        next.add(StoryTextLayer(text));
        _change(next, next.length - 1);
      }
    } finally {
      controller.dispose();
    }
  }

  void _addText() {
    setState(() => _selected = null);
    _text();
  }

  void _color(Color color) {
    final selected = _selected;
    if (selected == null) return;
    final next = List<StoryTextLayer>.of(_layers);
    next[selected] = next[selected].copyWith(color: color);
    _change(next, selected);
  }

  void _style(StoryTextLayer Function(StoryTextLayer) apply) {
    final selected = _selected;
    if (selected == null) return;
    final next = List<StoryTextLayer>.of(_layers);
    next[selected] = apply(next[selected]);
    _change(next, selected);
  }

  void _cycleFilter() {
    setState(() {
      _remember(_scene);
      _filter = StoryPhotoFilter
          .values[(_filter.index + 1) % StoryPhotoFilter.values.length];
    });
  }

  Future<void> _sticker() async {
    final sticker = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final emoji in [
              '😀',
              '😍',
              '😂',
              '❤️',
              '🔥',
              '✨',
              '🎉',
              '🌈',
              '👍',
              '💯',
              '🥰',
              '💖',
            ])
              TextButton(
                onPressed: () => Navigator.pop(context, emoji),
                child: Text(emoji, style: const TextStyle(fontSize: 32)),
              ),
          ],
        ),
      ),
    );
    if (!mounted || sticker == null || _layers.length >= 20) return;
    _change([
      ..._layers,
      StoryTextLayer(sticker, fontSize: 100),
    ], _layers.length);
  }

  void _remove() {
    final selected = _selected;
    if (selected == null) return;
    _change(List.of(_layers)..removeAt(selected));
  }

  Future<void> _export() async {
    final image = _image;
    if (image == null || _exporting) return;
    setState(() => _exporting = true);
    ui.Picture? picture;
    ui.Image? output;
    try {
      final recorder = ui.PictureRecorder();
      _paintStory(Canvas(recorder), image, _layers, _strokes, _filter);
      picture = recorder.endRecording();
      output = await picture.toImage(720, 1280);
      final bytes = await output.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG export failed');
      if (mounted) {
        Navigator.pop(
          context,
          EditedStoryPhoto(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
            List.unmodifiable(_layers),
            strokes: List.unmodifiable(_strokes),
            filter: _filter,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'story.exportFailed'))),
        );
      }
    } finally {
      output?.dispose();
      picture?.dispose();
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _action(String label, IconData icon, VoidCallback? action) =>
      IconButton(
        tooltip: label,
        onPressed: _exporting ? null : action,
        icon: AppIcon(icon),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(context, 'story.editPhoto')),
      actions: [
        _action(
          tr(context, 'story.undo'),
          LucideIcons.undo2,
          _past.isEmpty ? null : _undo,
        ),
        _action(
          tr(context, 'story.redo'),
          LucideIcons.redo2,
          _future.isEmpty ? null : _redo,
        ),
        TextButton(
          onPressed: _image == null || _exporting ? null : _export,
          child: Text(tr(context, 'common.save')),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: _failed
                    ? Center(child: Text(tr(context, 'story.exportFailed')))
                    : _image == null
                    ? const Center(child: CircularProgressIndicator())
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final scale = constraints.maxWidth / _canvas.width;
                          return ClipRect(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onScaleStart: _exporting
                                  ? null
                                  : (details) {
                                      final point =
                                          details.localFocalPoint / scale;
                                      if (_drawing) {
                                        if (_strokes.length >= 100) return;
                                        setState(() {
                                          _stroke = [point];
                                        });
                                        return;
                                      }
                                      int? hit;
                                      for (
                                        var i = _layers.length - 1;
                                        i >= 0;
                                        i--
                                      ) {
                                        final layer = _layers[i];
                                        final painter = _textPainter(layer);
                                        final distance =
                                            (point - layer.center).distance;
                                        final radius =
                                            (painter.size.longestSide / 2 +
                                                30) *
                                            layer.scale;
                                        painter.dispose();
                                        if (distance <= radius) {
                                          hit = i;
                                          break;
                                        }
                                      }
                                      setState(() => _selected = hit);
                                      _beforeDrag = hit == null ? null : _scene;
                                      _dragStart = hit == null
                                          ? null
                                          : _layers[hit];
                                      _fingerStart = point;
                                    },
                              onScaleUpdate: _exporting
                                  ? null
                                  : (details) {
                                      if (_drawing) {
                                        if (_stroke != null &&
                                            _stroke!.length < 2000) {
                                          setState(
                                            () => _stroke = [
                                              ..._stroke!,
                                              details.localFocalPoint / scale,
                                            ],
                                          );
                                        }
                                        return;
                                      }
                                      final selected = _selected,
                                          start = _dragStart;
                                      if (selected == null || start == null) {
                                        return;
                                      }
                                      final center =
                                          start.center +
                                          details.localFocalPoint / scale -
                                          _fingerStart;
                                      final next = List<StoryTextLayer>.of(
                                        _layers,
                                      );
                                      next[selected] = start.copyWith(
                                        center: Offset(
                                          center.dx.clamp(0, 720),
                                          center.dy.clamp(0, 1280),
                                        ),
                                        scale: (start.scale * details.scale)
                                            .clamp(.25, 4.0),
                                        rotation:
                                            start.rotation + details.rotation,
                                      );
                                      setState(() => _layers = next);
                                    },
                              onScaleEnd: (_) {
                                if (_drawing) {
                                  final points = _stroke;
                                  if (points != null && points.isNotEmpty) {
                                    setState(() {
                                      _remember(_scene);
                                      _strokes = [
                                        ..._strokes,
                                        StoryStroke(
                                          _penColor,
                                          List.unmodifiable(points),
                                        ),
                                      ];
                                      _stroke = null;
                                    });
                                  }
                                  return;
                                }
                                final before = _beforeDrag;
                                if (before != null &&
                                    _selected != null &&
                                    !identical(
                                      before.layers[_selected!],
                                      _layers[_selected!],
                                    )) {
                                  setState(() => _remember(before));
                                }
                                _beforeDrag = null;
                                _dragStart = null;
                              },
                              child: CustomPaint(
                                painter: _StoryPainter(_image!, _layers, [
                                  ..._strokes,
                                  if (_stroke != null)
                                    StoryStroke(_penColor, _stroke!),
                                ], _filter),
                                size: Size.infinite,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _action(
                tr(context, 'story.addText'),
                LucideIcons.type,
                _layers.length >= 20 ? null : _addText,
              ),
              _action(
                tr(context, 'story.editText'),
                LucideIcons.pencil,
                _selected == null ? null : _text,
              ),
              _action(
                tr(context, 'story.removeText'),
                LucideIcons.trash2,
                _selected == null ? null : _remove,
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              _action(
                tr(context, 'story.sticker'),
                LucideIcons.smile,
                _layers.length >= 20 ? null : _sticker,
              ),
              _action(
                tr(context, 'story.filter'),
                LucideIcons.wandSparkles,
                _cycleFilter,
              ),
              _action(
                tr(context, 'story.draw'),
                _drawing ? LucideIcons.check : LucideIcons.pen,
                () => setState(() {
                  _drawing = !_drawing;
                  _selected = null;
                }),
              ),
              if (_selected != null) ...[
                _action(
                  tr(context, 'story.font'),
                  LucideIcons.aLargeSmall,
                  () => _style(
                    (l) => l.copyWith(
                      font:
                          const [
                            'classic',
                            'deco',
                            'elegant',
                            'typewriter',
                          ][(const [
                                    'classic',
                                    'deco',
                                    'elegant',
                                    'typewriter',
                                  ].indexOf(l.font) +
                                  1) %
                              4],
                    ),
                  ),
                ),
                _action(
                  tr(context, 'story.alignment'),
                  LucideIcons.alignCenter,
                  () => _style(
                    (l) => l.copyWith(
                      alignment: l.alignment == TextAlign.center
                          ? TextAlign.left
                          : l.alignment == TextAlign.left
                          ? TextAlign.right
                          : TextAlign.center,
                    ),
                  ),
                ),
                _action(
                  tr(context, 'story.textBackground'),
                  LucideIcons.square,
                  () => _style(
                    (l) => l.copyWith(
                      background: l.background == Colors.transparent
                          ? Colors.black54
                          : l.background == Colors.black54
                          ? Colors.white70
                          : Colors.transparent,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_selected != null || _drawing)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final color in _colors)
                  Semantics(
                    button: true,
                    selected:
                        (_drawing ? _penColor : _layers[_selected!].color) ==
                        color,
                    label:
                        '#${color.toARGB32().toRadixString(16).substring(2)}',
                    child: InkWell(
                      onTap: _exporting
                          ? null
                          : () {
                              if (_drawing) {
                                setState(() => _penColor = color);
                              } else {
                                _color(color);
                              }
                            },
                      child: SizedBox.square(
                        dimension: SocoTokens.touch,
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Theme.of(context).colorScheme.outline,
                                width:
                                    (_drawing
                                            ? _penColor
                                            : _layers[_selected!].color) ==
                                        color
                                    ? 3
                                    : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

TextPainter _textPainter(StoryTextLayer layer) => TextPainter(
  text: TextSpan(
    text: layer.text,
    style: TextStyle(
      color: layer.color,
      fontSize: layer.fontSize,
      fontWeight: layer.font == 'deco' || layer.font == 'elegant'
          ? FontWeight.w400
          : FontWeight.w700,
      fontFamily: layer.font == 'elegant'
          ? 'serif'
          : layer.font == 'typewriter'
          ? 'monospace'
          : null,
      backgroundColor: layer.background,
    ),
  ),
  textAlign: layer.alignment,
  textDirection: TextDirection.ltr,
)..layout(maxWidth: 600);

void _paintStory(
  Canvas canvas,
  ui.Image image,
  List<StoryTextLayer> layers,
  List<StoryStroke> strokes,
  StoryPhotoFilter filter,
) {
  canvas.drawColor(const Color(0xff171717), BlendMode.src);
  final source = Size(image.width.toDouble(), image.height.toDouble());
  final fitted = applyBoxFit(BoxFit.contain, source, _canvas);
  canvas.drawImageRect(
    image,
    Alignment.center.inscribe(fitted.source, Offset.zero & source),
    Alignment.center.inscribe(fitted.destination, Offset.zero & _canvas),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = switch (filter) {
        StoryPhotoFilter.none => null,
        StoryPhotoFilter.mono => const ColorFilter.matrix([
          .299,
          .587,
          .114,
          0,
          0,
          .299,
          .587,
          .114,
          0,
          0,
          .299,
          .587,
          .114,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        StoryPhotoFilter.warm => const ColorFilter.matrix([
          1.05,
          .08,
          0,
          0,
          6,
          0,
          1.02,
          .02,
          0,
          2,
          0,
          0,
          .87,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        StoryPhotoFilter.vivid => const ColorFilter.matrix([
          1.3,
          -.15,
          -.15,
          0,
          0,
          -.15,
          1.3,
          -.15,
          0,
          0,
          -.15,
          -.15,
          1.3,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
      },
  );
  for (final stroke in strokes) {
    if (stroke.points.isEmpty) continue;
    final paint = Paint()
      ..color = stroke.color
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
    for (final point in stroke.points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    if (stroke.points.length == 1) {
      canvas.drawCircle(stroke.points.first, 4, Paint()..color = stroke.color);
    } else {
      canvas.drawPath(path, paint);
    }
  }
  for (final layer in layers) {
    final text = _textPainter(layer);
    canvas.save();
    canvas.translate(layer.center.dx, layer.center.dy);
    canvas.rotate(layer.rotation);
    canvas.scale(layer.scale);
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    canvas.restore();
    text.dispose();
  }
}

class _StoryPainter extends CustomPainter {
  const _StoryPainter(this.image, this.layers, this.strokes, this.filter);
  final ui.Image image;
  final List<StoryTextLayer> layers;
  final List<StoryStroke> strokes;
  final StoryPhotoFilter filter;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _canvas.width, size.height / _canvas.height);
    _paintStory(canvas, image, layers, strokes, filter);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StoryPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.layers != layers ||
      oldDelegate.strokes != strokes ||
      oldDelegate.filter != filter;
}
