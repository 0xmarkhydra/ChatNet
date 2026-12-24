import 'package:flutter/material.dart';

import '../../../../core/widgets/sovo/sovo_burst.dart';

/// A chat reaction the user has just added: the shared [SovoBurst].
class ReactionBurst extends StatelessWidget {
  const ReactionBurst({
    super.key,
    required this.child,
    required this.color,
    this.startedAt,
  });

  final Widget child;
  final Color color;
  final DateTime? startedAt;
  static const duration = SovoBurst.duration;

  @override
  Widget build(BuildContext context) => SovoBurst(
    color: color,
    startedAt: startedAt,
    sparksKey: const ValueKey('reaction-burst-sparks'),
    child: child,
  );
}
