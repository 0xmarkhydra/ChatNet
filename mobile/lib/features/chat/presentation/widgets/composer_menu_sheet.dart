import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

/// The composer "+" sheet. Returns the chosen composer action.
Future<String?> showComposerMenuSheet(
  BuildContext context, {
  required bool group,
  bool cards = false,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => _ComposerMenu(group: group, cards: cards),
);

class _ComposerMenu extends StatelessWidget {
  const _ComposerMenu({required this.group, required this.cards});
  final bool group;

  /// Positions and trips go to the general channel only.
  final bool cards;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String, IconData, Color)>[
      ('media', 'media', LucideIcons.image, const Color(0xFF2563EB)),
      ('file', 'file', LucideIcons.fileText, const Color(0xFF0F766E)),
      ('voice', 'voice', LucideIcons.mic, const Color(0xFF6D4AEF)),
      if (cards) ...[
        ('location', 'location', LucideIcons.mapPin, const Color(0xFFBE185D)),
        ('trip', 'trip', LucideIcons.map, const Color(0xFF0F766E)),
      ],
      ('contact', 'contact', LucideIcons.contact, const Color(0xFF4338CA)),
      if (group) ...[
        (
          'poll',
          'poll',
          LucideIcons.chartNoAxesColumn,
          const Color(0xFF0369A1),
        ),
        ('note', 'note', LucideIcons.stickyNote, const Color(0xFFA16207)),
        (
          'reminder',
          'reminder',
          LucideIcons.alarmClock,
          const Color(0xFFC2410C),
        ),
      ],
      ('@tab:emoji', 'emoji', LucideIcons.smile, const Color(0xFFA16207)),
      ('sticker', 'sticker', LucideIcons.sticker, const Color(0xFFBE185D)),
      ('gif', 'gif', LucideIcons.imagePlay, const Color(0xFF0369A1)),
      ('quick', 'quick', LucideIcons.zap, const Color(0xFFC2410C)),
      ('schedule', 'schedule', LucideIcons.clock, const Color(0xFF475569)),
      ('like', 'like', LucideIcons.thumbsUp, const Color(0xFF2563EB)),
    ];
    return SingleChildScrollView(
      key: const ValueKey('composer-menu-panel'),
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
            tr(context, 'chat.composerMenu.title'),
            style: TextStyle(
              fontSize: SocoTokens.section,
              fontWeight: FontWeight.w700,
              color: context.sovo.text,
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          LayoutBuilder(
            builder: (context, constraints) {
              // Larger text gets wider cells instead of clipped labels.
              final columns = MediaQuery.textScalerOf(context).scale(12) > 17
                  ? 3
                  : 4;
              return Wrap(
                runSpacing: SocoTokens.space3,
                children: [
                  for (final (action, label, icon, color) in items)
                    SizedBox(
                      width: constraints.maxWidth / columns,
                      child: InkWell(
                        key: ValueKey('composer-menu-$label'),
                        borderRadius: BorderRadius.circular(
                          SocoTokens.radiusLg,
                        ),
                        onTap: () => Navigator.pop(context, action),
                        child: Column(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(
                                  SocoTokens.radiusLg,
                                ),
                              ),
                              child: Center(
                                child: AppIcon(
                                  icon,
                                  size: SocoTokens.iconLg,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr(context, 'chat.composerMenu.$label'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: SocoTokens.caption,
                                fontWeight: FontWeight.w600,
                                color: context.sovo.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
