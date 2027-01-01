part of '../passport_book_3d.dart';

/// Turning boards and the closed book.
extension _PassportBoards on _PassportBook3DState {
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
