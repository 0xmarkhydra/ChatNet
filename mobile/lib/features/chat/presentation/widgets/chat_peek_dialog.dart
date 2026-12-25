import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../../../presentation/conversation_avatar.dart';
import '../../../../core/theme/sovo_hues.dart';

/// One row of the menu under the quick preview.
typedef ChatPeekAction = ({
  String id,
  IconData icon,
  String label,
  VoidCallback? onTap,
});

/// CH-01e: quick preview of a conversation row with its actions. Shows only
/// data the inbox already has, so opening it never marks messages as read.
Future<void> showChatPeekDialog(
  BuildContext context, {
  required Api api,
  required Json room,
  required String preview,
  required VoidCallback onOpen,
  required List<ChatPeekAction> actions,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: tr(context, 'common.close'),
  barrierColor: SovoHues.nightCanvasA99,
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : SocoTokens.motionFast,
  pageBuilder: (dialogContext, _, _) => BackdropFilter(
    filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
    child: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(SocoTokens.space5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 350),
            child: Column(
              key: const ValueKey('chat-peek-dialog'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PeekCard(
                  api: api,
                  room: room,
                  preview: preview,
                  onOpen: () {
                    Navigator.pop(dialogContext);
                    onOpen();
                  },
                ),
                const SizedBox(height: SocoTokens.space3),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 270),
                  child: SovoCard(
                    child: Column(
                      children: [
                        for (final action in actions)
                          _PeekRow(
                            action: action,
                            onTap: () {
                              Navigator.pop(dialogContext);
                              action.onTap!();
                            },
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
);

class _PeekCard extends StatelessWidget {
  const _PeekCard({
    required this.api,
    required this.room,
    required this.preview,
    required this.onOpen,
  });

  final Api api;
  final Json room;
  final String preview;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final unread = (room['unreadCount'] as num?)?.toInt() ?? 0;
    return SovoCard(
      child: Semantics(
        button: true,
        hint: tr(context, 'chat.peekOpen'),
        child: InkWell(
          key: const ValueKey('chat-peek-open'),
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(SocoTokens.space3),
                child: Row(
                  children: [
                    ConversationAvatarView(
                      room: room,
                      size: 40,
                      fetchProfileImage: !api.isDemo,
                    ),
                    const SizedBox(width: SocoTokens.space3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            room['name']?.toString() ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: SocoTokens.subtitle,
                              fontWeight: FontWeight.w700,
                              color: sovo.text,
                            ),
                          ),
                          Text(
                            tr(
                              context,
                              unread > 0 ? 'peek.unreadHint' : 'peek.title',
                            ),
                            style: TextStyle(
                              fontSize: SocoTokens.caption,
                              color: sovo.text2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (unread > 0)
                      Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: sovo.primary,
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusFull,
                          ),
                        ),
                        child: Text(
                          '$unread',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: SocoTokens.caption,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                color: sovo.bg,
                padding: const EdgeInsets.all(SocoTokens.space3),
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: sovo.bubbleIn,
                    border: Border.all(color: sovo.line),
                    borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                  ),
                  child: Text(
                    preview,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: SocoTokens.body,
                      height: 1.45,
                      color: sovo.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeekRow extends StatelessWidget {
  const _PeekRow({required this.action, required this.onTap});

  final ChatPeekAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = action.id == 'clear'
        ? Theme.of(context).colorScheme.error
        : context.sovo.text;
    return InkWell(
      key: ValueKey('chat-peek-${action.id}'),
      onTap: action.onTap == null ? null : onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
          child: Row(
            children: [
              AppIcon(action.icon, size: SocoTokens.iconMd, color: color),
              const SizedBox(width: SocoTokens.space3),
              Expanded(
                child: Text(
                  action.label,
                  style: TextStyle(
                    fontSize: SocoTokens.body,
                    fontWeight: FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
