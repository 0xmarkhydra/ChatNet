import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../presentation/chat_information_sheet.dart';

typedef ChatWallpaperOption = ({String value, String label, Color color});

Future<String?> showChatWallpaperSheet(
  BuildContext context, {
  required List<ChatWallpaperOption> options,
  required String selected,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .72,
    ),
    child: Column(
      key: const ValueKey('chat-wallpaper-sheet'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatSheetHeader(
          title: tr(context, 'chat.wallpaperTitle'),
          closeKey: const ValueKey('chat-wallpaper-close'),
          onClose: () => Navigator.pop(context),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const gap = 8.0;
                final columns = constraints.maxWidth >= 224 ? 3 : 2;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final option in options)
                      SizedBox(
                        width: width,
                        child: _WallpaperTile(
                          option: option,
                          selected: selected == option.value,
                          onTap: () => Navigator.pop(context, option.value),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    ),
  ),
);

class _WallpaperTile extends StatelessWidget {
  const _WallpaperTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ChatWallpaperOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    return Semantics(
      key: ValueKey('chat-wallpaper-${option.value}'),
      selected: selected,
      button: true,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    key: ValueKey('chat-wallpaper-swatch-${option.value}'),
                    decoration: BoxDecoration(
                      color: option.color,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 40,
                      child: selected
                          ? Align(
                              alignment: AlignmentDirectional.topEnd,
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: scheme.primary,
                                    shape: BoxShape.circle,
                                  ),
                                  child: AppIcon(
                                    LucideIcons.check,
                                    color: scheme.onPrimary,
                                    size: 18,
                                  ),
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    option.label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium,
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
