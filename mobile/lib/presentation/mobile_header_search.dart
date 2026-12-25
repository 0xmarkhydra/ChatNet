import 'package:flutter/material.dart';

import '../core/theme/soco_dark_theme.dart';
import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';
import '../core/widgets/app_icon.dart';

/// One search action for the app header and nested channel header.
class MobileSearchAction extends StatelessWidget {
  const MobileSearchAction({
    super.key,
    required this.onPressed,
    this.back = false,
    this.color,
  });

  final VoidCallback onPressed;
  final bool back;

  /// Icon colour on a scene; the accent colour elsewhere.
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr(context, back ? 'common.close' : 'common.search'),
    onPressed: onPressed,
    style: IconButton.styleFrom(
      foregroundColor:
          color ??
          (Theme.of(context).brightness == Brightness.dark
              ? SocoDarkColors.accentText
              : socoBlue),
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
        ? const AppIcon(LucideIcons.arrowLeft, size: 22)
        : const SocoIcon(SocoIconType.search, size: 24, strokeWidth: 2),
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
  });

  final Key inputKey;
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
      // Header search boxes match the tab search height (40).
      height: inConversation ? 44 : 40,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          key: inputKey,
          controller: controller,
          focusNode: focusNode,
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
              minHeight: inConversation ? 44 : 40,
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
                      height: inConversation ? 44 : 40,
                    ),
                    icon: useScheme
                        ? AppIcon(LucideIcons.x, size: 18, color: iconColor)
                        : const AppIcon(
                            LucideIcons.x,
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
