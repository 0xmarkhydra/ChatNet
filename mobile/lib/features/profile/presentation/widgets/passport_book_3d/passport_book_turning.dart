part of '../passport_book_3d.dart';

/// Page state, gestures, the scene and turning pages.
extension _PassportTurning on _PassportBook3DState {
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
    _rebuild(() => _leaf = leaf);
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
    _rebuild(() {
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
      _rebuild(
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
}
