import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../presentation/chat_rich_media.dart' show chatStickers;

const _reactions = ['❤️', '😂', '😮', '😢', '😡', '👍'];
// Local feature labels follow the existing mobile locale without adding to the server bundle.
const _actionLabels = <String, Map<String, String>>{
  'vi': {
    'translate': 'Dịch',
    'original': 'Xem bản gốc',
    'translation': 'Xem bản dịch',
    'forward': 'Chuyển tiếp',
    'pin': 'Ghim',
    'unpin': 'Bỏ ghim',
  },
  'en': {
    'translate': 'Translate',
    'original': 'See original',
    'translation': 'See translation',
    'forward': 'Forward',
    'pin': 'Pin',
    'unpin': 'Unpin',
  },
  'zh': {
    'translate': '翻译',
    'original': '查看原文',
    'translation': '查看译文',
    'forward': '转发',
    'pin': '置顶',
    'unpin': '取消置顶',
  },
  'ja': {
    'translate': '翻訳',
    'original': '原文を見る',
    'translation': '翻訳を見る',
    'forward': '転送',
    'pin': 'ピン留め',
    'unpin': 'ピン留めを解除',
  },
  'ko': {
    'translate': '번역',
    'original': '원문 보기',
    'translation': '번역 보기',
    'forward': '전달',
    'pin': '고정',
    'unpin': '고정 해제',
  },
};

Future<String?> showMessageContextMenu(
  BuildContext context, {
  required Widget preview,
  required Offset position,
  required bool canCopy,
  bool canSave = false,
  String? selectedReaction,
  String? translationAction,
  required bool isPinned,
  bool mine = false,
  bool canInteract = true,
}) {
  final reply = tr(context, 'chat.actions.reply');
  final copy = tr(context, 'chat.actions.copy');
  final localizations = MaterialLocalizations.of(context);
  final more = localizations.moreButtonTooltip;
  HapticFeedback.selectionClick();
  var expanded = false;
  var fullActions = false;
  final locale = UiTranslations.localeOf(context).split(RegExp('[-_]')).first;
  final labels = _actionLabels[locale] ?? _actionLabels['en']!;
  return showGeneralDialog<String>(
    context: context,
    barrierLabel: localizations.modalBarrierDismissLabel,
    barrierDismissible: true,
    barrierColor: Colors.transparent,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SocoTokens.motionNormal,
    pageBuilder: (context, _, _) {
      final colors = Theme.of(context).colorScheme;
      final textStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
        color: colors.onSurface,
        fontSize: SocoTokens.subtitle,
        fontWeight: FontWeight.w400,
      );
      void close(String result) => Navigator.of(context).pop(result);
      Widget action(
        String label,
        IconData icon,
        String result, {
        VoidCallback? onTap,
        bool destructive = false,
      }) => InkWell(
        key: ValueKey('message-context-$result'),
        onTap: onTap ?? () => close(result),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SocoTokens.touch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: destructive
                        ? textStyle?.copyWith(color: colors.error)
                        : textStyle,
                  ),
                ),
                const SizedBox(width: 12),
                AppIcon(
                  icon,
                  size: SocoTokens.iconMd,
                  color: destructive ? colors.error : colors.onSurface,
                ),
              ],
            ),
          ),
        ),
      );
      Widget separator({bool section = false}) => ColoredBox(
        color: colors.outlineVariant.withValues(alpha: section ? .56 : .32),
        child: SizedBox(height: section ? 5 : .5, width: double.infinity),
      );

      Widget reaction(String emoji, {bool quick = false}) => Semantics(
        button: true,
        selected: selectedReaction == emoji,
        child: InkWell(
          key: ValueKey('message-context-reaction-$emoji'),
          borderRadius: BorderRadius.circular(24),
          onTap: () => close(emoji),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selectedReaction == emoji
                  ? colors.primary.withValues(alpha: .12)
                  : Colors.transparent,
            ),
            child: SizedBox(
              width: SocoTokens.touch,
              height: quick ? 48 : SocoTokens.touch,
              child: Center(
                child: Text(emoji, style: TextStyle(fontSize: quick ? 31 : 28)),
              ),
            ),
          ),
        ),
      );

      // Handle taps on empty layout/preview areas as well as the backdrop.
      // Child buttons and scroll gestures win their own gesture arenas.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => Navigator.of(context).pop(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: ColoredBox(color: colors.surface.withValues(alpha: .10)),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = math.max(
                    0.0,
                    math.min(400.0, constraints.maxWidth - 24),
                  );
                  final availableHeight = math.max(
                    0.0,
                    constraints.maxHeight - 24,
                  );
                  final alignmentY =
                      (position.dy / MediaQuery.sizeOf(context).height * 2 - 1)
                          .clamp(-1.0, 1.0)
                          .toDouble();
                  return Align(
                    alignment: Alignment(mine ? 1 : -1, alignmentY),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: width,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: availableHeight,
                          ),
                          child: SingleChildScrollView(
                            child: Material(
                              type: MaterialType.transparency,
                              child: StatefulBuilder(
                                builder: (context, refresh) => Column(
                                  key: const ValueKey('message-context-menu'),
                                  crossAxisAlignment: mine
                                      ? CrossAxisAlignment.end
                                      : CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (canInteract)
                                      Material(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(40),
                                        elevation: 3,
                                        shadowColor: Colors.black.withValues(
                                          alpha: .12,
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: SizedBox(
                                          width: width,
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 4,
                                            ),
                                            child: SizedBox(
                                              width: math.max(
                                                width - 12,
                                                7 * SocoTokens.touch,
                                              ),
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  for (final emoji
                                                      in _reactions)
                                                    reaction(
                                                      emoji,
                                                      quick: true,
                                                    ),
                                                  InkWell(
                                                    key: const ValueKey(
                                                      'message-context-more-reactions',
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          24,
                                                        ),
                                                    onTap: () => refresh(
                                                      () =>
                                                          expanded = !expanded,
                                                    ),
                                                    child: SizedBox(
                                                      width: SocoTokens.touch,
                                                      height: 48,
                                                      child: Center(
                                                        child: DecoratedBox(
                                                          decoration: BoxDecoration(
                                                            color: colors
                                                                .surfaceContainerHighest,
                                                            shape:
                                                                BoxShape.circle,
                                                          ),
                                                          child: Padding(
                                                            padding:
                                                                const EdgeInsets.all(
                                                                  8,
                                                                ),
                                                            child: AppIcon(
                                                              expanded
                                                                  ? LucideIcons
                                                                        .minus
                                                                  : LucideIcons
                                                                        .plus,
                                                              size: 22,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (expanded) ...[
                                      const SizedBox(height: 8),
                                      Material(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(20),
                                        clipBehavior: Clip.antiAlias,
                                        child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxHeight: math.min(
                                              176,
                                              availableHeight * .34,
                                            ),
                                          ),
                                          child: SingleChildScrollView(
                                            padding: const EdgeInsets.all(8),
                                            child: Wrap(
                                              children: [
                                                for (final emoji
                                                    in chatStickers)
                                                  if (!_reactions.contains(
                                                    emoji,
                                                  ))
                                                    reaction(emoji),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight: math.min(
                                          180,
                                          availableHeight * .30,
                                        ),
                                      ),
                                      child: ClipRect(
                                        child: SingleChildScrollView(
                                          child: ExcludeSemantics(
                                            child: IgnorePointer(
                                              child: TickerMode(
                                                enabled: false,
                                                child: preview,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    SizedBox(
                                      width: math.min(236, width),
                                      child: Material(
                                        color: colors.surface.withValues(
                                          alpha: .97,
                                        ),
                                        elevation: 3,
                                        shadowColor: Colors.black.withValues(
                                          alpha: .10,
                                        ),
                                        borderRadius: BorderRadius.circular(18),
                                        clipBehavior: Clip.antiAlias,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (fullActions) ...[
                                              if (translationAction !=
                                                  null) ...[
                                                action(
                                                  labels[translationAction]!,
                                                  LucideIcons.languages,
                                                  'translate',
                                                ),
                                                separator(),
                                              ],
                                              action(
                                                labels['forward']!,
                                                LucideIcons.forward,
                                                'forward',
                                              ),
                                              if (canSave) ...[
                                                separator(),
                                                action(
                                                  tr(context, 'chat.saveText'),
                                                  LucideIcons.bookmark,
                                                  'save',
                                                ),
                                              ],
                                              separator(),
                                              action(
                                                tr(
                                                  context,
                                                  'chat.selectedCount',
                                                ).replaceAll('{count}', '1'),
                                                LucideIcons.checkSquare,
                                                'select',
                                              ),
                                              if (canInteract) ...[
                                                separator(),
                                                action(
                                                  labels[isPinned
                                                      ? 'unpin'
                                                      : 'pin']!,
                                                  LucideIcons.pin,
                                                  'pin',
                                                ),
                                              ],
                                              if (mine) ...[
                                                if (canCopy) ...[
                                                  separator(),
                                                  action(
                                                    tr(
                                                      context,
                                                      'chat.actions.edit',
                                                    ),
                                                    LucideIcons.pencil,
                                                    'edit',
                                                  ),
                                                ],
                                                separator(),
                                                action(
                                                  tr(
                                                    context,
                                                    'chat.actions.recall',
                                                  ),
                                                  LucideIcons.trash2,
                                                  'recall',
                                                  destructive: true,
                                                ),
                                              ],
                                            ] else ...[
                                              if (canInteract)
                                                action(
                                                  reply,
                                                  LucideIcons.reply,
                                                  'reply',
                                                ),
                                              if (canCopy) ...[
                                                if (canInteract) separator(),
                                                action(
                                                  copy,
                                                  LucideIcons.copy,
                                                  'copy',
                                                ),
                                              ],
                                            ],
                                            if (fullActions ||
                                                canInteract ||
                                                canCopy)
                                              separator(section: true),
                                            action(
                                              more,
                                              LucideIcons.ellipsis,
                                              'more',
                                              onTap: () => refresh(() {
                                                fullActions = !fullActions;
                                                expanded = false;
                                              }),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}
