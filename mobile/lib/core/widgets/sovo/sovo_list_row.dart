import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';

/// A list row: optional leading avatar or icon, a title, an optional
/// one- or two-line subtitle and an optional trailing widget.
class SovoListRow extends StatelessWidget {
  const SovoListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.dense = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Tighter vertical padding for long lists.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: dense ? 48 : 56),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: SovoSpace.page,
              vertical: dense ? SovoSpace.s2 : SovoSpace.s3,
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: SovoSpace.s3),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SovoText.title(context),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: SovoText.secondary(context),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: SovoSpace.s3),
                  trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
