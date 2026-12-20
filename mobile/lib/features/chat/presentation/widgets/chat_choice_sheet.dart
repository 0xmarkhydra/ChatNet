import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../theme.dart';

/// Shared heading and close control for chat information and option sheets.
class ChatSheetHeader extends StatelessWidget {
  const ChatSheetHeader({
    super.key,
    required this.title,
    required this.onClose,
    this.action,
    this.closeKey,
    this.closeLabel = 'Đóng',
  });
  final String title;
  final VoidCallback onClose;
  final Widget? action;
  final Key? closeKey;
  final String closeLabel;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: socoNavy,
            ),
          ),
        ),
        ?action,
        IconButton(
          key: closeKey,
          tooltip: closeLabel,
          onPressed: onClose,
          icon: const AppIcon(LucideIcons.x),
        ),
      ],
    ),
  );
}

class ChatSheetChoice<T> {
  const ChatSheetChoice({
    required this.value,
    required this.label,
    required this.leading,
  });
  final T value;
  final String label;
  final Widget leading;
}

/// Shared list layout for conversation actions with list-based choices.
Future<T?> showChatChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<ChatSheetChoice<T>> options,
  T? selected,
  bool compactOptions = false,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheetContext) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatSheetHeader(
          title: title,
          onClose: () => Navigator.pop(sheetContext),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: compactOptions
                ? const EdgeInsets.fromLTRB(20, 0, 20, 12)
                : const EdgeInsets.only(bottom: 12),
            children: [
              for (final option in options)
                ListTile(
                  minTileHeight: compactOptions ? 48 : null,
                  visualDensity: compactOptions ? VisualDensity.standard : null,
                  contentPadding: compactOptions
                      ? const EdgeInsets.symmetric(horizontal: 10)
                      : null,
                  shape: compactOptions
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        )
                      : null,
                  leading: option.leading,
                  title: Text(option.label),
                  trailing: selected == option.value
                      ? const AppIcon(LucideIcons.check, color: socoBlue)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, option.value),
                ),
            ],
          ),
        ),
      ],
    ),
  ),
);
