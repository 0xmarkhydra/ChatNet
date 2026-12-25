part of '../../../../presentation/chat_information_sheet.dart';

/// Shared heading and close control for chat information and option sheets.
class ChatSheetHeader extends StatelessWidget {
  const ChatSheetHeader({
    super.key,
    required this.title,
    required this.onClose,
    this.action,
    this.closeKey,
    this.closeLabel,
  });
  final String title;
  final VoidCallback onClose;
  final Widget? action;
  final Key? closeKey;
  final String? closeLabel;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Theme.of(context).colorScheme.onSurface
                  : socoNavy,
            ),
          ),
        ),
        ?action,
        IconButton(
          key: closeKey,
          tooltip: closeLabel ?? tr(context, 'common.close'),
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
    this.leading,
  });
  final T value;
  final String label;
  final Widget? leading;
}

/// Shared list layout for conversation actions with list-based choices.
/// Without [confirmLabel] a tap picks the option at once. [onCreate] runs
/// after the sheet closes through the [createLabel] button.
Future<T?> showChatChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<ChatSheetChoice<T>> options,
  T? selected,
  String? confirmLabel,
  String? createLabel,
  VoidCallback? onCreate,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ChatChoiceSheet<T>(
    title: title,
    options: options,
    selected: selected,
    confirmLabel: confirmLabel,
    createLabel: createLabel,
    onCreate: onCreate,
  ),
);

class _ChatChoiceSheet<T> extends StatefulWidget {
  const _ChatChoiceSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.confirmLabel,
    required this.createLabel,
    required this.onCreate,
  });

  final String title;
  final List<ChatSheetChoice<T>> options;
  final T? selected;
  final String? confirmLabel;
  final String? createLabel;
  final VoidCallback? onCreate;

  @override
  State<_ChatChoiceSheet<T>> createState() => _ChatChoiceSheetState<T>();
}

class _ChatChoiceSheetState<T> extends State<_ChatChoiceSheet<T>> {
  late T? selected = widget.selected;

  @override
  Widget build(BuildContext context) {
    final confirm = widget.confirmLabel;
    final create = widget.createLabel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SocoTokens.space4,
        0,
        SocoTokens.space4,
        SocoTokens.space6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: SocoTokens.section,
              fontWeight: FontWeight.w700,
              color: context.sovo.text,
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Flexible(
            child: SingleChildScrollView(
              child: SovoCard(
                child: Column(
                  children: [
                    for (final option in widget.options)
                      ListTile(
                        minTileHeight: option.leading == null ? 48 : 56,
                        leading: option.leading,
                        title: Text(option.label),
                        trailing: confirm == null
                            ? const AppIcon(LucideIcons.chevronRight)
                            : SovoCheckMark(selected: selected == option.value),
                        onTap: () => confirm == null
                            ? Navigator.pop(context, option.value)
                            : setState(() => selected = option.value),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (confirm != null) ...[
            const SizedBox(height: SocoTokens.space3),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('chat-choice-confirm'),
                    onPressed: () => Navigator.pop(context, selected),
                    child: Text(confirm),
                  ),
                ),
                if (create != null) ...[
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('chat-choice-create'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.sovo.accent,
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onCreate?.call();
                      },
                      icon: const AppIcon(
                        LucideIcons.plus,
                        size: SocoTokens.iconSm,
                      ),
                      label: Text(create),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
