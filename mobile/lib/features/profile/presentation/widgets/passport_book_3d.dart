import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_hues.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../models/passport_book.dart';

/// Every sheet is laid out at this size and scaled to the screen, so its
/// content fits on any phone.
const passportSheet = Size(300, 426);

/// Which side of the spine a sheet lies on, for its corners and its fold.
class PassportSide extends InheritedWidget {
  const PassportSide({super.key, required this.left, required super.child});

  final bool left;

  static bool isLeft(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PassportSide>()?.left ?? false;

  @override
  bool updateShouldNotify(PassportSide oldWidget) => left != oldWidget.left;
}

/// Something that sticks out of the first page, so it stays visible from the
/// other pages. Each side is drawn at the size of a whole sheet.
typedef PassportTab = ({Widget front, Widget back});

typedef _Leaf = ({Widget front, Widget back, bool stiff});

/// A passport that opens, turns its pages and closes in 3D.
///
/// Upright phones show one page, centred, with the spine near the left edge.
/// Wide screens show two pages.
class PassportBook3D extends StatefulWidget {
  const PassportBook3D({
    super.key,
    required this.pages,
    required this.cover,
    required this.back,
    required this.lining,
    required this.blank,
    required this.tab,
    required this.color,
    required this.gloss,
  });

  final List<Widget> pages;
  final Widget cover;
  final Widget back;

  /// The inner side of both covers. Nothing is written on it.
  final Widget lining;
  final Widget blank;
  final PassportTab tab;

  /// Colour of the covers. The spine and the board edges are a darker shade.
  final Color color;

  /// How the covers reflect the lamp: opacity of the reflection and its radius
  /// as a share of the width.
  final ({double strength, double radius}) gloss;

  @override
  State<PassportBook3D> createState() => _PassportBook3DState();
}

class _PassportBook3DState extends State<PassportBook3D>
    with TickerProviderStateMixin {
  static const _slices = 12;
  static const _buttonSpace = SocoTokens.touch + SocoTokens.space4 * 2;
  static const _turnTime = Duration(milliseconds: 1000);
  static const _closed = -1;
  static const _tabLeaf = 1;

  late final _progress = AnimationController(vsync: this);
  late final _home =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _attitude = BookAttitude.rest;
      });
  final _tumble = ValueNotifier(0);

  int _page = _closed;
  int? _leaf;
  bool _dragging = false;
  BookAttitude _attitude = BookAttitude.rest;

  // Set by build; the gestures use them.
  bool _spread = false;
  double _width = 1;
  List<_Leaf> _leaves = const [];

  @override
  void dispose() {
    _progress.dispose();
    _home.dispose();
    _tumble.dispose();
    super.dispose();
  }

  int get _pageCount => _spread
      ? widget.pages.length + widget.pages.length % 2
      : widget.pages.length;

  int get _turned {
    if (_page < 0) return 0;
    // The page count changes when the phone is rotated.
    final page = math.min(_page, _pageCount);
    return _spread ? (page + 1) ~/ 2 + 1 : page + 1;
  }

  /// Turning the last leaf closes the book, so it is back at the start. Single
  /// pages end with the inside of the back cover, one past the last page.
  int _pageAfter(int turned) {
    if (turned <= 0 || turned >= _leaves.length) return _closed;
    return _spread ? math.max(0, turned * 2 - 3) : turned - 1;
  }

  Color get _boardColor => Color.lerp(widget.color, SovoHues.nightInk, .35)!;

  /// The back of the tab shows behind the back of its own page.
  Widget _reverse(int leaf, Widget back) => leaf == _tabLeaf
      ? Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [widget.tab.back, back],
        )
      : back;

  List<_Leaf> _buildLeaves() {
    final pages = [...widget.pages];
    if (_spread && pages.length.isOdd) {
      pages.insert(pages.length - 1, widget.blank);
    }
    final paper = _spread ? pages.length ~/ 2 : pages.length;
    return [
      (front: widget.cover, back: widget.lining, stiff: true),
      for (var i = 1; i <= paper; i++)
        (
          front: pages[_spread ? i * 2 - 2 : i - 1],
          back: _reverse(i, _spread ? pages[i * 2 - 1] : widget.blank),
          stiff: false,
        ),
      (front: widget.lining, back: widget.back, stiff: true),
    ];
  }

  bool _begin(int direction) {
    final leaf = direction > 0 ? _turned : _turned - 1;
    if (_leaf != null || leaf < 0 || leaf >= _leaves.length) return false;
    _home.stop();
    _attitude = BookAttitude.rest;
    _progress.value = direction > 0 ? 0 : 1;
    setState(() => _leaf = leaf);
    return true;
  }

  Future<void> _settle(double target, Curve curve) async {
    final leaf = _leaf!;
    final share = math.max(.22, (target - _progress.value).abs());
    try {
      await _progress
          .animateTo(target, duration: _turnTime * share, curve: curve)
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    HapticFeedback.selectionClick();
    final turned = leaf + target.round();
    setState(() {
      _page = _pageAfter(turned);
      _leaf = null;
    });
    if (turned == _leaves.length) {
      // The back cover is up. Turn the whole book over to its front.
      _attitude = const BookAttitude(0, 1, 0, 0);
      _home.forward(from: 0);
    }
  }

  void _turn(int direction) {
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(
        () =>
            _page = _pageAfter((_turned + direction).clamp(0, _leaves.length)),
      );
      return;
    }
    if (_begin(direction)) {
      _settle(direction > 0 ? 1 : 0, Curves.easeInOutCubic);
    }
  }

  bool get _resting => _leaf == null && _turned == 0;

  void _panUpdate(DragUpdateDetails details) {
    if (_resting) {
      _home.stop();
      _attitude = _attitude.dragged(details.delta.dx, details.delta.dy);
      _home.value = 0;
      _tumble.value++;
      return;
    }
    if (_leaf == null) {
      final dx = details.delta.dx;
      if (dx.abs() <= details.delta.dy.abs() || !_begin(dx < 0 ? 1 : -1)) {
        return;
      }
      _dragging = true;
    }
    if (_dragging) _progress.value -= details.delta.dx / (_width * 1.5);
  }

  void _panEnd(double speed) {
    if (_dragging) {
      _dragging = false;
      final target = speed.abs() > 350
          ? (speed < 0 ? 1.0 : 0.0)
          : _progress.value > .5
          ? 1.0
          : 0.0;
      _settle(target, Curves.easeOutCubic);
    } else if (_resting && !identical(_attitude, BookAttitude.rest)) {
      _home.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _spread = box.maxWidth >= 560 && box.maxWidth > box.maxHeight * .9;
      // Wide screens have room for the arrows beside the book.
      final stage = _spread
          ? Size(
              box.maxWidth - _buttonSpace * 2,
              box.maxHeight - SocoTokens.space8,
            )
          : Size(box.maxWidth, box.maxHeight - _buttonSpace);
      final ratio = passportSheet.height / passportSheet.width;
      // A lifted page comes closer and looks taller, so keep room.
      _width = math.min(
        stage.width * (_spread ? .46 : .84),
        stage.height / ratio / 1.18,
      );
      _leaves = _buildLeaves();
      final turned = _turned;
      final previous = _button(
        'passportPrevious',
        LucideIcons.chevronLeft,
        turned > 0 ? () => _turn(-1) : null,
      );
      final next = _button(
        'passportNext',
        LucideIcons.chevronRight,
        () => _turn(1),
      );
      final book = SizedBox.fromSize(
        size: stage,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: _panUpdate,
          onPanEnd: (details) => _panEnd(details.velocity.pixelsPerSecond.dx),
          onPanCancel: () => _panEnd(0),
          child: AnimatedBuilder(
            animation: Listenable.merge([_progress, _home, _tumble]),
            builder: (context, _) =>
                _scene(context, stage, _width, _width * ratio),
          ),
        ),
      );
      final status = Expanded(child: Center(child: _status(context, turned)));
      return Column(
        children: _spread
            ? [
                Row(children: [previous, book, next]),
                status,
              ]
            : [
                book,
                Expanded(child: Row(children: [previous, status, next])),
              ],
      );
    },
  );

  Widget _button(String key, IconData icon, VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.all(SocoTokens.space4),
    child: IconButton(
      key: ValueKey(key),
      tooltip: tr(context, 'travel.$key'),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(SocoTokens.touch),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: SovoHues.nightScrimACC,
        disabledBackgroundColor: SovoHues.nightScrimA59,
        foregroundColor: SovoHues.white,
        disabledForegroundColor: SovoHues.whiteA66,
      ),
      icon: AppIcon(icon),
    ),
  );

  Widget _status(BuildContext context, int turned) {
    if (_page >= _pageCount) return const SizedBox.shrink();
    return Text(
      turned == 0
          ? tr(context, 'travel.passportHint')
          : tr(context, 'travel.passportPage')
                .replaceAll('{page}', '${_page + 1}')
                .replaceAll('{total}', '$_pageCount'),
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: SovoHues.white,
        fontSize: SocoTokens.label,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _scene(BuildContext context, Size stage, double width, double height) {
    final turned = _turned, leaf = _leaf, last = _leaves.length;
    final value = _progress.value;
    // The book is centred while closed. The spine moves as a cover opens.
    final opened = leaf == 0
        ? value
        : (leaf == null && turned == 0 ? 0.0 : 1.0);
    final ended = leaf == last - 1 ? value : 0.0;
    final spine = _spread
        ? stage.width / 2 + (opened - 1 + ended) * width / 2
        : (stage.width - width) / 2 + ended * width;
    final middle = Offset(stage.width / 2, stage.height / 2);
    final distance = width * 3.8;

    // Puts a point of a sheet into the scene. Depth grows towards the viewer.
    Matrix4 place(double x, double z, Matrix4 turn) =>
        Matrix4.translationValues(middle.dx, middle.dy, 0)
          ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / distance))
          ..multiply(Matrix4.translationValues(spine - middle.dx + x, 0, z))
          ..multiply(turn)
          ..multiply(Matrix4.translationValues(0, -height / 2, 0));

    Widget sheet(Widget child, bool left) => PassportSide(
      left: left,
      child: SizedBox(
        width: width,
        height: height,
        child: FittedBox(
          child: SizedBox.fromSize(
            size: passportSheet,
            child: MediaQuery.withNoTextScaling(
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      ),
    );

    if (_resting) {
      return _closedBook(context, sheet, place, width, height);
    }
    final lift = leaf == null ? 0.0 : math.sin(math.pi * value);
    Widget lying(Widget child, bool left) => Positioned(
      key: ValueKey(left ? 'passport-left' : 'passport-right'),
      left: left ? spine - width : spine,
      top: middle.dy - height / 2,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: SovoHues.blackA66,
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: SovoHues.nightInk.withValues(alpha: .16 * lift),
          ),
          child: sheet(child, left),
        ),
      ),
    );
    final leftLeaf = (leaf ?? turned) - 1;
    final rightLeaf = leaf == null ? turned : leaf + 1;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (_tabLeaf < leftLeaf)
          Positioned(
            left: spine - width,
            top: middle.dy - height / 2,
            child: ExcludeSemantics(child: sheet(widget.tab.back, true)),
          ),
        if (_tabLeaf > rightLeaf)
          Positioned(
            left: spine,
            top: middle.dy - height / 2,
            child: ExcludeSemantics(child: sheet(widget.tab.front, false)),
          ),
        if (leftLeaf >= 0) lying(_leaves[leftLeaf].back, true),
        if (rightLeaf < last) lying(_leaves[rightLeaf].front, false),
        if (leaf != null)
          ...(_leaves[leaf].stiff ? _turningBoard : _turning)(
            _leaves[leaf],
            value,
            lift,
            width,
            height,
            sheet,
            place,
          ),
      ],
    );
  }

  /// The turning leaf, cut into narrow slices that follow a curve. Slices are
  /// painted from the spine outwards because the free edge is always on top.
  List<Widget> _turning(
    _Leaf leaf,
    double value,
    double lift,
    double width,
    double height,
    Widget Function(Widget, bool) sheet,
    Matrix4 Function(double, double, Matrix4) place,
  ) {
    const count = _slices;
    final step = width / count;
    final front = sheet(leaf.front, false), back = sheet(leaf.back, true);
    final slices = leafSlices(value, width, count);
    // Half the change of angle from one slice to the next.
    final bend = (slices[1].angle - slices[0].angle) / 2;
    return [
      for (final (i, slice) in slices.indexed)
        () {
          final matrix = place(
            slice.x,
            slice.z,
            Matrix4.rotationY(-slice.angle),
          );
          final from = MatrixUtils.transformPoint(matrix, Offset.zero).dx;
          final to = MatrixUtils.transformPoint(matrix, Offset(step, 0)).dx;
          final showsBack = to < from;
          if (showsBack) {
            matrix.multiply(
              Matrix4.translationValues(step, 0, 0)
                ..multiply(Matrix4.rotationY(math.pi)),
            );
          }
          final outer = i == count - 1;
          return Positioned(
            left: 0,
            top: 0,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Transform(
                  transform: matrix,
                  child: ClipRect(
                    clipper: _SliceClipper(
                      left: outer && showsBack ? 40 : 0,
                      right: outer && !showsBack ? 40 : .6,
                    ),
                    child: SizedBox(
                      width: step,
                      height: height,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: -step * (showsBack ? count - 1 - i : i),
                            top: 0,
                            child: showsBack ? back : front,
                          ),
                          // Covers the overlap too, or it shows as a line.
                          Positioned(
                            left: 0,
                            top: 0,
                            right: -1,
                            bottom: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    for (final edge in [-bend, bend])
                                      SovoHues.nightInk.withValues(
                                        alpha: BookLight.paperShade(
                                          slice.angle +
                                              (showsBack ? -edge : edge),
                                          back: showsBack,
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
                  ),
                ),
              ),
            ),
          );
        }(),
    ];
  }

  /// A turning cover: a stiff board with a visible edge.
  List<Widget> _turningBoard(
    _Leaf leaf,
    double value,
    double lift,
    double width,
    double height,
    Widget Function(Widget, bool) sheet,
    Matrix4 Function(double, double, Matrix4) place,
  ) {
    // The board turns about its lower face at the start and its upper face at
    // the end, so it lands flat on both sides.
    final sink = _board * (value - 1);
    Matrix4 at(double z) =>
        place(0, 0, Matrix4.rotationY(-math.pi * value))
          ..multiply(Matrix4.translationValues(0, 0, sink + z));
    bool facesRight(double z) {
      final matrix = at(z);
      return MatrixUtils.transformPoint(matrix, Offset(width, 0)).dx >
          MatrixUtils.transformPoint(matrix, Offset.zero).dx;
    }

    final showsFront = facesRight(_board), showsBack = !facesRight(0);
    final page = Size(width, height), radius = _radius(width);
    Widget side(Widget content, bool left) => _LitFace(
      turn: Matrix4.rotationY(-math.pi * value + (left ? math.pi : 0)),
      corners: _corners(width, left: left),
      gloss: identical(content, widget.lining) ? null : widget.gloss,
      child: sheet(content, left),
    );
    final parts = [
      for (var i = 0; i <= _board; i++)
        (
          at(showsBack ? _board - i : i.toDouble()),
          _BoardLayer(size: page, left: false, color: _boardColor) as Widget,
        ),
      (
        at(0)
          ..multiply(Matrix4.translationValues(width, radius, 0))
          ..multiply(Matrix4.rotationY(-math.pi / 2)),
        SizedBox(
          width: _board,
          height: height - radius * 2,
          child: _LitFace(
            turn: Matrix4.rotationY(-math.pi * value + math.pi / 2),
            child: ColoredBox(color: _boardColor),
          ),
        ),
      ),
      if (showsFront) (at(_board), side(leaf.front, false)),
      if (showsBack)
        (
          at(0)
            ..multiply(Matrix4.translationValues(width, 0, 0))
            ..multiply(Matrix4.rotationY(math.pi)),
          side(leaf.back, true),
        ),
    ];
    return [
      for (final (matrix, child) in parts)
        Positioned(
          left: 0,
          top: 0,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Transform(transform: matrix, child: child),
            ),
          ),
        ),
    ];
  }

  /// The closed passport is a thin box. Only the faces towards the viewer are
  /// painted, so they never need sorting.
  Widget _closedBook(
    BuildContext context,
    Widget Function(Widget, bool) sheet,
    Matrix4 Function(double, double, Matrix4) place,
    double width,
    double height,
  ) {
    const thick = _board * 2 + 12;
    final centre = width / 2;
    final q = _attitude.scaled(
      1 - Curves.easeInOutCubic.transform(_home.value),
    );
    final spin = Matrix4(
      1 - 2 * (q.y * q.y + q.z * q.z),
      2 * (q.x * q.y + q.z * q.w),
      2 * (q.x * q.z - q.y * q.w),
      0,
      2 * (q.x * q.y - q.z * q.w),
      1 - 2 * (q.x * q.x + q.z * q.z),
      2 * (q.y * q.z + q.x * q.w),
      0,
      2 * (q.x * q.z + q.y * q.w),
      2 * (q.y * q.z - q.x * q.w),
      1 - 2 * (q.x * q.x + q.y * q.y),
      0,
      0,
      0,
      0,
      1,
    );
    final page = Size(width, height);
    Widget? face(Matrix4 at, Size size, Widget child, {Key? key}) {
      final matrix = place(centre, -thick / 2, spin.clone())
        // place() lifts by half a page; undo it before turning the box.
        ..multiply(Matrix4.translationValues(0, height / 2, 0))
        ..multiply(at)
        ..multiply(
          Matrix4.translationValues(-size.width / 2, -size.height / 2, 0),
        );
      final a = MatrixUtils.transformPoint(matrix, Offset.zero);
      final b = MatrixUtils.transformPoint(matrix, Offset(size.width, 0));
      final c = MatrixUtils.transformPoint(matrix, Offset(0, size.height));
      final facing = (b - a).dx * (c - a).dy - (b - a).dy * (c - a).dx;
      if (facing <= 0) return null;
      return Positioned(
        key: key,
        left: 0,
        top: 0,
        child: Transform(
          transform: matrix,
          child: SizedBox.fromSize(
            size: size,
            child: _LitFace(
              turn: spin.multiplied(at),
              corners: size == page ? _corners(width, left: key == null) : null,
              gloss: size == page ? widget.gloss : null,
              child: child,
            ),
          ),
        ),
      );
    }

    final cover = sheet(widget.cover, false);
    final behind = sheet(widget.back, true);
    final board = ColoredBox(color: _boardColor);
    final radius = _radius(width);
    final frontFaces =
        face(
          Matrix4.translationValues(0, 0, thick / 2),
          page,
          const SizedBox.shrink(),
        ) !=
        null;
    Widget layer(double z) => Transform(
      transform: place(centre, -thick / 2, spin.clone())
        ..multiply(Matrix4.translationValues(-width / 2, 0, z)),
      child: _BoardLayer(
        size: page,
        left: false,
        color: z.abs() < thick / 2 - _board
            ? SovoHues.surfaceMuted
            : _boardColor,
      ),
    );
    // Only the part of the tab outside the book is drawn. It lies next to the
    // front cover board.
    Widget tab() {
      final matrix = place(centre, -thick / 2, spin.clone())
        ..multiply(
          Matrix4.translationValues(-width / 2, 0, thick / 2 - _board - 1),
        );
      if (!frontFaces) {
        matrix
          ..multiply(Matrix4.translationValues(width, 0, 0))
          ..multiply(Matrix4.rotationY(math.pi));
      }
      return IgnorePointer(
        child: ExcludeSemantics(
          child: Transform(
            transform: matrix,
            child: ClipRect(
              clipper: _SliceClipper(
                left: frontFaces ? -width : 40,
                right: frontFaces ? 40 : -width,
              ),
              child: sheet(
                frontFaces ? widget.tab.front : widget.tab.back,
                !frontFaces,
              ),
            ),
          ),
        ),
      );
    }

    // The edge of the pages between the edges of the two cover boards.
    Widget edge({required bool upright}) {
      final line = BorderSide(color: _boardColor, width: _board);
      return Container(
        decoration: BoxDecoration(
          border: upright
              ? Border(left: line, right: line)
              : Border(top: line, bottom: line),
        ),
        child: const _PaperEdge(),
      );
    }

    Matrix4 side(double x, double angle) =>
        Matrix4.translationValues(x, 0, 0)..multiply(Matrix4.rotationY(angle));
    Matrix4 end(double y, double angle) =>
        Matrix4.translationValues(-radius / 2, y, 0)
          ..multiply(Matrix4.rotationX(angle));
    final pageEdge = face(
      side(width / 2, math.pi / 2),
      Size(thick, height - radius * 2),
      edge(upright: true),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // The shadow stays on the desk while the book turns above it.
        Transform(
          transform: place(centre - width / 2, 0, Matrix4.identity()),
          child: Container(
            width: width,
            height: height,
            decoration: const BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: SovoHues.blackA66,
                  blurRadius: 28,
                  spreadRadius: -4,
                  offset: Offset(0, 14),
                ),
              ],
            ),
          ),
        ),
        // The tab is behind the book unless the page edges face the viewer.
        if (pageEdge == null) tab(),
        // Stacked sheets give the rounded corners their depth.
        for (var i = 0; i <= thick; i++)
          layer(frontFaces ? i - thick / 2 : thick / 2 - i),
        ?face(
          Matrix4.translationValues(0, 0, -thick / 2)
            ..multiply(Matrix4.rotationY(math.pi)),
          page,
          behind,
        ),
        ?face(side(-width / 2, -math.pi / 2), Size(thick, height), board),
        ?pageEdge,
        ?face(
          end(-height / 2, math.pi / 2),
          Size(width - radius, thick),
          edge(upright: false),
        ),
        ?face(
          end(height / 2, -math.pi / 2),
          Size(width - radius, thick),
          edge(upright: false),
        ),
        if (pageEdge != null) tab(),
        ?face(
          Matrix4.translationValues(0, 0, thick / 2),
          page,
          Semantics(
            button: true,
            label: tr(context, 'travel.passportOpen'),
            excludeSemantics: true,
            onTap: () => _turn(1),
            child: GestureDetector(onTap: () => _turn(1), child: cover),
          ),
          key: const ValueKey('passport-cover'),
        ),
      ],
    );
  }
}

/// Lights a face by its angle to the lamp. A glossy face also shows the lamp's
/// reflection, which slides over it as the book turns.
class _LitFace extends StatelessWidget {
  const _LitFace({
    required this.turn,
    required this.child,
    this.corners,
    this.gloss,
  });

  final Matrix4 turn;
  final Widget child;

  /// Rounded corners of a cover.
  final BorderRadius? corners;
  final ({double strength, double radius})? gloss;

  BookVector _axis(int column) => (
    x: turn.entry(0, column),
    y: turn.entry(1, column),
    z: turn.entry(2, column),
  );

  @override
  Widget build(BuildContext context) {
    final gloss = this.gloss;
    final light = BookLight.brightness(_axis(2));
    final shade = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: light < 0
            ? SovoHues.nightInk.withValues(alpha: -light * .6)
            : SovoHues.white.withValues(alpha: light * .14),
        borderRadius: corners,
      ),
      child: child,
    );
    if (gloss == null) return shade;
    final spot = BookLight.reflection(
      _axis(0),
      _axis(1),
      _axis(2),
      passportSheet.height / passportSheet.width,
    );
    if (spot == null) return shade;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: corners,
        gradient: RadialGradient(
          center: Alignment(spot.x, spot.y),
          radius: gloss.radius,
          stops: const [0, .3, .65, 1],
          colors: [
            for (final share in [1.0, .5, .14, 0.0])
              SovoHues.white.withValues(alpha: gloss.strength * share),
          ],
        ),
      ),
      child: shade,
    );
  }
}

BorderRadius _corners(double width, {required bool left}) {
  final corner = Radius.circular(_radius(width));
  return left
      ? BorderRadius.horizontal(left: corner)
      : BorderRadius.horizontal(right: corner);
}

/// Thickness of a cover board.
const _board = 5.0;

/// The sheet's corner radius after scaling to [width].
double _radius(double width) =>
    SocoTokens.radiusMd * width / passportSheet.width;

class _BoardLayer extends StatelessWidget {
  const _BoardLayer({
    required this.size,
    required this.left,
    required this.color,
  });

  final Size size;
  final bool left;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: _corners(size.width, left: left),
      ),
    ),
  );
}

/// Clips a slice at its two cut edges and leaves room above and below it.
class _SliceClipper extends CustomClipper<Rect> {
  const _SliceClipper({required this.left, required this.right});

  final double left;
  final double right;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-left, -40, size.width + right, size.height + 40);

  @override
  bool shouldReclip(_SliceClipper oldClipper) =>
      left != oldClipper.left || right != oldClipper.right;
}

class _PaperEdge extends StatelessWidget {
  const _PaperEdge();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: box.maxWidth < box.maxHeight
              ? const Alignment(-.6, -1)
              : const Alignment(-1, -.6),
          colors: const [
            SovoHues.surfaceMuted,
            SovoHues.threadLine,
            SovoHues.surfaceMuted,
          ],
          tileMode: TileMode.repeated,
        ),
      ),
    ),
  );
}
