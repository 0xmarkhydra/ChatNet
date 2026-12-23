import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';
import '../app_icon.dart';

/// How much a [SovoButton] stands out.
enum SovoButtonVariant {
  /// The one main action on a screen.
  primary,

  /// Other actions next to a primary one.
  secondary,

  /// Low-emphasis text action.
  ghost,

  /// Destructive action (delete, leave, block).
  danger,
}

enum SovoButtonSize { medium, small }

/// The app's button. One look per variant, in light and dark, so screens no
/// longer hand-pick colours, radii and label styles.
class SovoButton extends StatelessWidget {
  const SovoButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = SovoButtonVariant.primary,
    this.size = SovoButtonSize.medium,
    this.icon,
    this.expand = false,
    this.loading = false,
  });

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final SovoButtonVariant variant;
  final SovoButtonSize size;
  final IconData? icon;

  /// Fill the available width.
  final bool expand;

  /// Show a spinner and ignore taps, keeping the normal colours.
  final bool loading;

  (Color, Color) _colors(SovoColors c) => switch (variant) {
    SovoButtonVariant.primary => (c.primary, c.onPrimary),
    SovoButtonVariant.secondary => (c.primarySoft, c.onPrimarySoft),
    SovoButtonVariant.ghost => (Colors.transparent, c.accent),
    // The dark danger red is light, so it takes dark text.
    SovoButtonVariant.danger => (c.danger, c.isDark ? c.bg : c.onPrimary),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    final (fill, ink) = _colors(c);
    final small = size == SovoButtonSize.small;
    final height = small ? 36.0 : SovoSize.touch;
    final enabled = onPressed != null || loading;
    final style = ButtonStyle(
      backgroundColor: WidgetStatePropertyAll(enabled ? fill : c.surface2),
      foregroundColor: WidgetStatePropertyAll(enabled ? ink : c.text3),
      overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: .1)),
      elevation: const WidgetStatePropertyAll(0),
      minimumSize: WidgetStatePropertyAll(Size(height, height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: small ? SovoSpace.s3 : SovoSpace.s5),
      ),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: SovoRadius.pill),
      ),
      textStyle: WidgetStatePropertyAll(
        sovoButtonLabel.copyWith(fontSize: small ? SovoText.label : 15),
      ),
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox.square(
            dimension: SovoSize.iconSm,
            child: CircularProgressIndicator(strokeWidth: 2, color: ink),
          )
        else if (icon != null)
          AppIcon(
            icon!,
            size: small ? SovoSize.iconSm : 18,
            color: enabled ? ink : c.text3,
          ),
        if (loading || icon != null) const SizedBox(width: SovoSpace.s2),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    final button = TextButton(
      style: style,
      onPressed: loading ? () {} : onPressed,
      child: content,
    );
    return Semantics(
      enabled: enabled && !loading,
      child: expand ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}
