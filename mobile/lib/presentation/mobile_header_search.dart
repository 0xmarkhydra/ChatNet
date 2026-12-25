import 'package:flutter/material.dart';

import '../core/theme/soco_dark_theme.dart';
import '../core/theme/soco_tokens.dart';
import '../core/widgets/mobile_page_header.dart';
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

/// The opened search box. It has the size, corners, icon and text of
/// [MobileHeaderSearchPrompt], so tapping the prompt only adds the focus ring.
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

  /// Full touch height, with colours from the colour scheme.
  final bool inConversation;

  OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: MobilePageHeader.searchRadius,
    borderSide: BorderSide(color: color),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final height = inConversation
        ? SocoTokens.touch
        : MobilePageHeader.searchHeight;
    final hint = inConversation
        ? scheme.onSurfaceVariant
        : MobilePageHeader.searchHint(context);
    final line = inConversation
        ? scheme.outlineVariant
        : MobilePageHeader.searchLine(context);
    return SizedBox(
      height: height,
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
            fontSize: SocoTokens.body,
            color: inConversation ? scheme.onSurface : context.sovo.text,
          ),
          decoration: InputDecoration(
            hintText: hintText ?? tr(context, 'common.search'),
            hintMaxLines: 1,
            hintStyle: TextStyle(fontSize: SocoTokens.body, color: hint),
            prefixIcon: const Padding(
              // The input adds 4 of its own before the text.
              padding: EdgeInsets.only(left: 15, right: 6),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: SocoIcon(SocoIconType.search, size: 19),
              ),
            ),
            prefixIconColor: inConversation
                ? hint
                : IconTheme.of(context).color,
            prefixIconConstraints: BoxConstraints(minHeight: height),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).deleteButtonTooltip,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints.tightFor(
                      width: SocoTokens.touch,
                      height: height,
                    ),
                    icon: AppIcon(LucideIcons.x, size: 18, color: hint),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                      focusNode?.requestFocus();
                    },
                  ),
            isDense: true,
            contentPadding: const EdgeInsets.only(right: 14),
            filled: true,
            fillColor: inConversation
                ? scheme.surface
                : MobilePageHeader.searchFill(context),
            border: _border(line),
            enabledBorder: _border(line),
            focusedBorder: _border(
              inConversation ? scheme.primary : context.sovo.accent,
            ),
          ),
        ),
      ),
    );
  }
}
