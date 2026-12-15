import 'package:flutter/material.dart';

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
  Widget build(BuildContext context) => IconButton(
    tooltip: tr(context, back ? 'common.close' : 'common.search'),
    onPressed: onPressed,
    style:
        style ??
        IconButton.styleFrom(
          foregroundColor: socoBlue,
          backgroundColor: Colors.transparent,
          hoverColor: socoSoftBlue,
          minimumSize: const Size.square(42),
          maximumSize: const Size.square(42),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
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
  });

  final Key inputKey;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? hintText;

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(22),
    borderSide: BorderSide(color: color),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: hintText == null ? 44 : 42,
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
          color: const Color(0xFF273C60),
        ),
        decoration: InputDecoration(
          hintText: hintText ?? tr(context, 'common.search'),
          hintStyle: TextStyle(
            fontSize: hintText == null ? 14 : 13.5,
            color: const Color(0xFF8393B0),
          ),
          prefixIcon: IconTheme(
            data: const IconThemeData(color: Color(0xFF7991B5)),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: SocoIcon(
                SocoIconType.search,
                size: hintText == null ? 22 : 20,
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
                    width: 40,
                    height: hintText == null ? 44 : 42,
                  ),
                  icon: const Icon(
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
          fillColor: const Color(0xFFF3F6FC),
          border: _border(const Color(0xFFDBE4F5)),
          enabledBorder: _border(const Color(0xFFDBE4F5)),
          focusedBorder: _border(const Color(0xFF8BAEFF)),
        ),
      ),
    ),
  );
}
