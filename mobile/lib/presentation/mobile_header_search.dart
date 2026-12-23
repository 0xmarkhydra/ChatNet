import 'package:flutter/material.dart';

import '../core/theme/soco_dark_theme.dart';
import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import '../core/widgets/app_icon.dart';
import '../core/widgets/mobile_page_header.dart';

/// One search action for the app header and nested channel header.
class MobileSearchAction extends StatelessWidget {
  const MobileSearchAction({
    super.key,
    required this.onPressed,
    this.back = false,
  });

  final VoidCallback onPressed;
  final bool back;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr(context, back ? 'common.close' : 'common.search'),
    onPressed: onPressed,
    style: IconButton.styleFrom(
      foregroundColor: Theme.of(context).brightness == Brightness.dark
          ? SocoDarkColors.accentText
          : socoBlue,
      backgroundColor: Colors.transparent,
      hoverColor: Theme.of(context).brightness == Brightness.dark
          ? SocoDarkColors.surfaceSoft
          : socoSoftBlue,
      minimumSize: const Size.square(42),
      maximumSize: const Size.square(42),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    icon: back
        ? const Icon(Icons.arrow_back_rounded, size: 22)
        : const SocoIcon(SocoIconType.search, size: 24, strokeWidth: 2),
  );
}

/// The header Search trigger. It copies the Khám phá header action (size,
/// circle, color and Lucide glyph) so every screen opens search the same way.
class MobileHeaderSearchButton extends StatelessWidget {
  const MobileHeaderSearchButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: tr(context, 'common.search'),
      style: MobilePageHeader.actionStyle(context),
      onPressed: onPressed,
      icon: AppIcon(
        LucideIcons.search,
        color: dark ? SocoDarkColors.accentText : socoBlue,
      ),
    );
  }
}

/// The search input that takes over the whole header row while open.
/// Closing it hands the row back to the original title and actions.
class MobileExpandedHeaderSearch extends StatelessWidget {
  const MobileExpandedHeaderSearch({
    super.key,
    required this.inputKey,
    required this.controller,
    required this.onClose,
    this.closeKey = const ValueKey('header-search-close'),
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
  });

  final Key inputKey;
  final Key closeKey;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback onClose;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240),
    curve: Curves.easeOut,
    builder: (context, progress, child) => Opacity(
      opacity: .45 + .55 * progress,
      child: Transform.translate(
        offset: Offset(14 * (1 - progress), 0),
        child: child,
      ),
    ),
    child: Row(
      children: [
        MobileSearchAction(key: closeKey, back: true, onPressed: onClose),
        const SizedBox(width: 6),
        Expanded(
          child: MobileHeaderSearchField(
            inputKey: inputKey,
            controller: controller,
            focusNode: focusNode,
            autofocus: autofocus,
            onChanged: onChanged ?? (_) {},
            onSubmitted: onSubmitted,
          ),
        ),
      ],
    ),
  );
}

/// Same PWA-style input dimensions, icon family and colors everywhere.
class MobileHeaderSearchField extends StatelessWidget {
  const MobileHeaderSearchField({
    super.key,
    required this.inputKey,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.hintText,
    this.inConversation = false,
    this.autofocus = false,
  });

  final Key inputKey;
  final bool autofocus;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? hintText;
  final bool inConversation;

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(inConversation ? 12 : 22),
    borderSide: BorderSide(color: color),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final useScheme = inConversation || dark;
    final iconColor = useScheme
        ? scheme.onSurfaceVariant
        : const Color(0xFF7991B5);
    final borderColor = useScheme
        ? scheme.outlineVariant
        : const Color(0xFFDBE4F5);
    return SizedBox(
      height: inConversation || hintText == null ? 44 : 42,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          key: inputKey,
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          textInputAction: TextInputAction.search,
          textAlignVertical: TextAlignVertical.center,
          style: TextStyle(
            fontSize: hintText == null ? 14 : 16,
            color: useScheme ? scheme.onSurface : const Color(0xFF273C60),
          ),
          decoration: InputDecoration(
            hintText: hintText ?? tr(context, 'common.search'),
            hintStyle: TextStyle(
              fontSize: hintText == null ? 14 : 13.5,
              color: useScheme
                  ? scheme.onSurfaceVariant
                  : const Color(0xFF8393B0),
            ),
            prefixIcon: IconTheme(
              data: IconThemeData(color: iconColor),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: SocoIcon(
                  SocoIconType.search,
                  size: inConversation
                      ? 18
                      : hintText == null
                      ? 22
                      : 20,
                  strokeWidth: 2,
                ),
              ),
            ),
            prefixIconConstraints: BoxConstraints(
              minWidth: hintText == null ? 42 : 40,
              minHeight: hintText == null ? 44 : 40,
            ),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).deleteButtonTooltip,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints.tightFor(
                      width: inConversation ? 44 : 40,
                      height: inConversation || hintText == null ? 44 : 42,
                    ),
                    icon: useScheme
                        ? AppIcon(LucideIcons.x, size: 18, color: iconColor)
                        : const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Color(0xFF7991B5),
                          ),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                      focusNode?.requestFocus();
                    },
                  ),
            isDense: true,
            contentPadding: const EdgeInsets.only(right: 10),
            filled: true,
            fillColor: inConversation
                ? scheme.surface
                : dark
                ? SocoDarkColors.surfaceSoft
                : const Color(0xFFF3F6FC),
            border: _border(borderColor),
            enabledBorder: _border(borderColor),
            focusedBorder: _border(
              inConversation
                  ? scheme.primary
                  : dark
                  ? SocoDarkColors.accentText
                  : const Color(0xFF8BAEFF),
            ),
          ),
        ),
      ),
    );
  }
}
