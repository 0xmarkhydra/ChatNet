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

class StoryTextLayer {
  const StoryTextLayer(
    this.text, {
    this.center = const Offset(360, 640),
    this.scale = 1,
    this.rotation = 0,
    this.color = Colors.white,
  });
  final String text;
  final Offset center;
  final double scale, rotation;
  final Color color;

  StoryTextLayer copyWith({
    String? text,
    Offset? center,
    double? scale,
    double? rotation,
    Color? color,
  }) => StoryTextLayer(
    text ?? this.text,
    center: center ?? this.center,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    color: color ?? this.color,
  );
}

class EditedStoryPhoto {
  const EditedStoryPhoto(this.bytes, this.layers);
  final Uint8List bytes;
  final List<StoryTextLayer> layers;
}

class StoryPhotoEditorScreen extends StatefulWidget {
  const StoryPhotoEditorScreen({
    super.key,
    required this.original,
    this.initialLayers = const [],
  });
  final Uint8List original;
  final List<StoryTextLayer> initialLayers;

  @override
  State<StoryPhotoEditorScreen> createState() => _StoryPhotoEditorScreenState();
}

class _StoryPhotoEditorScreenState extends State<StoryPhotoEditorScreen> {
  ui.Image? _image;
  bool _failed = false, _exporting = false;
  late List<StoryTextLayer> _layers = List.of(widget.initialLayers);
  final _past = <List<StoryTextLayer>>[], _future = <List<StoryTextLayer>>[];
  int? _selected;
  List<StoryTextLayer>? _beforeDrag;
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

  void _remember(List<StoryTextLayer> before) {
    _past.add(List.of(before));
    if (_past.length > 40) _past.removeAt(0);
    _future.clear();
  }

  void _change(List<StoryTextLayer> next, [int? selected]) {
    setState(() {
      _remember(_layers);
      _layers = next;
      _selected = selected;
    });
  }

  void _undo() {
    if (_past.isEmpty) return;
    setState(() {
      _future.add(_layers);
      _layers = _past.removeLast();
      _selected = null;
    });
  }

  void _redo() {
    if (_future.isEmpty) return;
    setState(() {
      _past.add(_layers);
      _layers = _future.removeLast();
      _selected = null;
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
      _paintStory(Canvas(recorder), image, _layers);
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
                                      _beforeDrag = hit == null
                                          ? null
                                          : List.of(_layers);
                                      _dragStart = hit == null
                                          ? null
                                          : _layers[hit];
                                      _fingerStart = point;
                                    },
                              onScaleUpdate: _exporting
                                  ? null
                                  : (details) {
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
                                final before = _beforeDrag;
                                if (before != null &&
                                    _selected != null &&
                                    !identical(
                                      before[_selected!],
                                      _layers[_selected!],
                                    )) {
                                  setState(() => _remember(before));
                                }
                                _beforeDrag = null;
                                _dragStart = null;
                              },
                              child: CustomPaint(
                                painter: _StoryPainter(_image!, _layers),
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
          if (_selected != null)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final color in _colors)
                  Semantics(
                    button: true,
                    selected: _layers[_selected!].color == color,
                    label:
                        '#${color.toARGB32().toRadixString(16).substring(2)}',
                    child: InkWell(
                      onTap: _exporting ? null : () => _color(color),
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
                                width: _layers[_selected!].color == color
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
      fontSize: 44,
      fontWeight: FontWeight.w700,
    ),
  ),
  textAlign: TextAlign.center,
  textDirection: TextDirection.ltr,
)..layout(maxWidth: 600);

void _paintStory(Canvas canvas, ui.Image image, List<StoryTextLayer> layers) {
  canvas.drawColor(const Color(0xff171717), BlendMode.src);
  final source = Size(image.width.toDouble(), image.height.toDouble());
  final fitted = applyBoxFit(BoxFit.contain, source, _canvas);
  canvas.drawImageRect(
    image,
    Alignment.center.inscribe(fitted.source, Offset.zero & source),
    Alignment.center.inscribe(fitted.destination, Offset.zero & _canvas),
    Paint()..filterQuality = FilterQuality.medium,
  );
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
  const _StoryPainter(this.image, this.layers);
  final ui.Image image;
  final List<StoryTextLayer> layers;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _canvas.width, size.height / _canvas.height);
    _paintStory(canvas, image, layers);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StoryPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.layers != layers;
}
