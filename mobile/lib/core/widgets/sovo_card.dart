import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';
import 'app_icon.dart';
import '../theme/sovo_hues.dart';

/// Bordered surface that groups the rows of a sub-screen.
class SovoCard extends StatelessWidget {
  const SovoCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Material(
    color: context.sovo.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: context.sovo.line),
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
    ),
    child: padding == null ? child : Padding(padding: padding!, child: child),
  );
}

/// Heading above a [SovoCard].
class SovoSectionTitle extends StatelessWidget {
  const SovoSectionTitle(this.text, {super.key, this.textKey});

  final String text;
  final Key? textKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: SocoTokens.space4,
      bottom: SocoTokens.space2,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        key: textKey,
        style: TextStyle(
          fontSize: SocoTokens.subtitle,
          fontWeight: FontWeight.w700,
          color: context.sovo.text,
        ),
      ),
    ),
  );
}

/// White glyph on a coloured rounded square.
class SovoIconTile extends StatelessWidget {
  const SovoIconTile(this.icon, {super.key, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: SocoTokens.controlMd,
    height: SocoTokens.controlMd,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
    ),
    child: AppIcon(icon, size: SocoTokens.iconMd, color: Colors.white),
  );
}

/// Colours of the [SovoIconTile]s. White glyphs stay readable on all of them.
abstract final class SovoTileColors {
  static const blue = SovoHues.blue600;
  static const violet = SovoHues.tileViolet;
  static const teal = SovoHues.teal700;
  static const orange = SovoHues.orange700;
  static const amber = SovoHues.yellow700;
  static const pink = SovoHues.pink700;
  static const red = Color(0xFFBE123C);
  static const sky = SovoHues.sky700;
  static const slate = SovoHues.slate600;
}

/// Row of a [SovoCard]: coloured tile, title, supporting line and trailing.
class SovoRow extends StatelessWidget {
  const SovoRow({
    super.key,
    required this.title,
    this.icon,
    this.color = SovoTileColors.blue,
    this.leading,
    this.subtitle = '',
    this.subtitleMaxLines = 2,
    this.value = '',
    this.trailing,
    this.titleColor,
    this.onTap,
  });

  final IconData? icon;
  final Color color;
  final Widget? leading;
  final String title;
  final String subtitle;

  /// Null shows the whole subtitle.
  final int? subtitleMaxLines;

  /// Short current value before the chevron.
  final String value;
  final Widget? trailing;
  final Color? titleColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final mark =
        leading ?? (icon == null ? null : SovoIconTile(icon!, color: color));
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space3,
                vertical: SocoTokens.space2,
              ),
              child: Row(
                children: [
                  if (mark != null) ...[
                    mark,
                    const SizedBox(width: SocoTokens.space3),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: SocoTokens.body,
                            fontWeight: FontWeight.w600,
                            color: titleColor ?? sovo.text,
                          ),
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: subtitleMaxLines,
                            overflow: subtitleMaxLines == null
                                ? null
                                : TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: SocoTokens.caption,
                              color: sovo.text2,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (value.isNotEmpty)
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 130),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: SocoTokens.space2,
                          ),
                          child: Text(
                            value,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: SocoTokens.label,
                              color: sovo.text2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (trailing != null)
                    trailing!
                  else if (onTap != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: SocoTokens.space2,
                      ),
                      child: AppIcon(
                        LucideIcons.chevronRight,
                        size: SocoTokens.iconSm,
                        color: sovo.text3,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round mark of a selectable row.
class SovoCheckMark extends StatelessWidget {
  const SovoCheckMark({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: SocoTokens.iconLg,
    height: SocoTokens.iconLg,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: selected ? context.sovo.primary : null,
      border: selected
          ? null
          : Border.all(color: context.sovo.text3, width: 1.5),
    ),
    child: selected
        ? const AppIcon(LucideIcons.check, size: 14, color: Colors.white)
        : null,
  );
}

/// Equal-width switch between the sections of one screen.
class SovoSegmented<T> extends StatelessWidget {
  const SovoSegmented({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.itemKey,
  });

  final Map<T, String> items;
  final T value;
  final ValueChanged<T> onChanged;
  final Key Function(T value)? itemKey;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.sovo.surface2,
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
    ),
    child: Row(
      children: [
        for (final MapEntry(:key, value: label) in items.entries)
          Expanded(
            child: Semantics(
              button: true,
              selected: key == value,
              child: InkWell(
                key: itemKey?.call(key),
                borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                onTap: () => onChanged(key),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: SocoTokens.touch,
                  ),
                  child: Container(
                    margin: const EdgeInsets.all(3),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: key == value
                        ? BoxDecoration(
                            color: context.sovo.surface,
                            border: Border.all(color: context.sovo.line),
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusMd - 2,
                            ),
                          )
                        : null,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        fontWeight: FontWeight.w600,
                        color: key == value
                            ? context.sovo.accent
                            : context.sovo.text2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Main action pinned to the bottom of a screen, above the keyboard.
class SovoBottomBar extends StatelessWidget {
  const SovoBottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.sovo.surface,
        border: Border(top: BorderSide(color: context.sovo.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SocoTokens.space4,
            vertical: SocoTokens.space3,
          ),
          child: child,
        ),
      ),
    ),
  );
}
