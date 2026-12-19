import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

const messageActionReactions = ['❤️', '👍', '😂', '😮', '😢', '🙏'];

/// Long-press actions for one chat message. Resolves to an action id
/// (`pin`, `forward`, `reply`, `copy`, `translate`, `edit`, `recall`), to one
/// of [messageActionReactions], or to null when the sheet is dismissed.
Future<String?> showMessageActionsSheet(
  BuildContext context, {
  required bool mine,
  required bool canCopy,
  String? translationAction,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _MessageActionsSheet(
      mine: mine,
      canCopy: canCopy,
      translationAction: translationAction,
    ),
  );
}

class _MessageActionsSheet extends StatelessWidget {
  const _MessageActionsSheet({
    required this.mine,
    required this.canCopy,
    required this.translationAction,
  });

  final bool mine;
  final bool canCopy;

  /// `translate`, `original` or `translation`; null hides the action.
  final String? translationAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget action(String id, IconData icon, String label, {Color? color}) =>
        ListTile(
          leading: AppIcon(icon, color: color),
          title: Text(
            label,
            style: color == null ? null : TextStyle(color: color),
          ),
          onTap: () => Navigator.pop(context, id),
        );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .76,
        ),
        child: SingleChildScrollView(
          key: const ValueKey('message-actions-sheet'),
          child: ListTileTheme(
            data: const ListTileThemeData(minTileHeight: 44),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  child: Material(
                    key: const ValueKey('message-actions-reactions'),
                    color: scheme.surfaceContainerLow,
                    shape: StadiumBorder(
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final emoji in messageActionReactions)
                            InkWell(
                              key: ValueKey('message-action-reaction-$emoji'),
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.pop(context, emoji),
                              child: SizedBox.square(
                                dimension: 44,
                                child: Center(
                                  child: Text(
                                    emoji,
                                    style: const TextStyle(fontSize: 21),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                action(
                  'pin',
                  LucideIcons.pin,
                  tr(context, 'chat.actions.pinToggle'),
                ),
                action(
                  'forward',
                  LucideIcons.forward,
                  tr(context, 'chat.actions.forward'),
                ),
                action(
                  'reply',
                  LucideIcons.reply,
                  tr(context, 'chat.actions.reply'),
                ),
                if (canCopy)
                  action(
                    'copy',
                    LucideIcons.copy,
                    tr(context, 'chat.actions.copy'),
                  ),
                if (translationAction != null)
                  action(
                    'translate',
                    LucideIcons.languages,
                    tr(
                      context,
                      switch (translationAction) {
                        'original' => 'chat.actions.viewOriginal',
                        'translation' => 'chat.actions.viewTranslation',
                        _ => 'chat.actions.translate',
                      },
                    ),
                  ),
                if (mine && canCopy)
                  action(
                    'edit',
                    LucideIcons.pencil,
                    tr(context, 'chat.actions.edit'),
                  ),
                if (mine)
                  action(
                    'recall',
                    LucideIcons.trash2,
                    tr(context, 'chat.actions.recall'),
                    color: scheme.error,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
