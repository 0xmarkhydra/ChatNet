import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_hues.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../models/passport_book.dart';

part 'passport_book_3d/passport_book_turning.dart';
part 'passport_book_3d/passport_book_boards.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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
}

const _slices = 12;

const _buttonSpace = SocoTokens.touch + SocoTokens.space4 * 2;

const _turnTime = Duration(milliseconds: 1000);

const _closed = -1;

const _tabLeaf = 1;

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
