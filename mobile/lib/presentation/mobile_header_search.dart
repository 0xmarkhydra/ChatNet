import 'package:flutter/material.dart';

import '../core/theme/soco_tokens.dart';
import '../localization.dart';
import '../theme.dart';
import '../widgets.dart';

/// One search action for the app header and nested channel header.
class MobileSearchAction extends StatelessWidget {
  const MobileSearchAction({
    super.key,
    required this.onPressed,
    this.back = false,
    this.style,
  });

  final VoidCallback onPressed;
  final bool back;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return IconButton(
      tooltip: tr(context, back ? 'common.close' : 'common.search'),
      onPressed: onPressed,
      style:
          style ??
          IconButton.styleFrom(
            foregroundColor: c.text,
            backgroundColor: Colors.transparent,
            hoverColor: c.surface2,
            minimumSize: const Size.square(SocoTokens.touch),
            maximumSize: const Size.square(SocoTokens.touch),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const CircleBorder(),
          ),
      icon: back
          ? Icon(Icons.arrow_back_rounded, size: style == null ? 22 : 20)
          : SocoIcon(
              SocoIconType.search,
              size: style == null ? 24 : 20,
              strokeWidth: 2,
            ),
    );
  }
}

/// Search pill used by every header: surface2 fill, text3 placeholder and a
/// 1.5px accent ring on focus.
class MobileHeaderSearchField extends StatelessWidget {
  const MobileHeaderSearchField({
    super.key,
    required this.inputKey,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.hintText,
  });

  final Key inputKey;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? hintText;

  static OutlineInputBorder _border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(SocoTokens.touch / 2),
        borderSide: color.a == 0
            ? BorderSide.none
            : BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return SizedBox(
      height: SocoTokens.touch,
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
          cursorColor: c.accent,
          style: TextStyle(fontSize: 15, color: c.text),
          decoration: InputDecoration(
            hintText: hintText ?? tr(context, 'common.search'),
            hintStyle: TextStyle(fontSize: 15, color: c.text3),
            prefixIcon: IconTheme(
              data: IconThemeData(color: c.text3),
              child: const Center(
                widthFactor: 1,
                heightFactor: 1,
                child: SocoIcon(
                  SocoIconType.search,
                  size: SocoTokens.iconMd,
                  strokeWidth: 2,
                ),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 42,
              minHeight: SocoTokens.touch,
            ),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).deleteButtonTooltip,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: SocoTokens.touch,
                      height: SocoTokens.touch,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.transparent,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: c.text3,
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
            fillColor: c.surface2,
            border: _border(Colors.transparent),
            enabledBorder: _border(Colors.transparent),
            focusedBorder: _border(c.accent, 1.5),
          ),
        ),
      ),
    );
  }
}
