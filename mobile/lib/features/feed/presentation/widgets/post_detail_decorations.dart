part of '../../../../feed_post_detail.dart';

/// Rounded branch from a parent avatar's vertical thread line.
class _CommentConnectorPainter extends CustomPainter {
  const _CommentConnectorPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(1, 0)
      ..lineTo(1, size.height - 14)
      ..quadraticBezierTo(1, size.height - 1, 14, size.height - 1)
      ..lineTo(size.width, size.height - 1);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _CommentConnectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Native Dart equivalent of the PWA PostCommentsPage.
/// A single post and its discussion live together, with the composer anchored
/// while the post body and comments can scroll.

/// The six quick reactions offered on a post, with the current one marked.
Future<String?> _showPostReactionPicker(BuildContext context, String? current) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          heightFactor: 1,
          child: Material(
            color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 3,
                runSpacing: 4,
                children: [
                  for (final item in ['👍', '❤️', '😂', '😮', '😢', '😡'])
                    Semantics(
                      selected: item == current,
                      child: TextButton(
                        key: ValueKey('post-detail-reaction-$item'),
                        onPressed: () => Navigator.pop(ctx, item),
                        style: TextButton.styleFrom(
                          minimumSize: const Size.square(44),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: const CircleBorder(),
                          backgroundColor: item == current
                              ? Theme.of(ctx).colorScheme.primaryContainer
                              : null,
                        ),
                        child: Text(
                          item,
                          style: TextStyle(fontSize: item == current ? 26 : 22),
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
}
