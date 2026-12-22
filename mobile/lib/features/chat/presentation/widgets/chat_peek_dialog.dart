import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../presentation/conversation_avatar.dart';

/// CH-01e: blurred quick-preview modal for a conversation row.
Future<void> showChatPeekDialog(
  BuildContext context, {
  required Api api,
  required Json room,
  required String preview,
  required VoidCallback onOpen,
  required VoidCallback onTogglePin,
  required VoidCallback onToggleLock,
  required bool locked,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: tr(context, 'common.close'),
  barrierColor: const Color(0x66080D1A),
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : SocoTokens.motionFast,
  pageBuilder: (dialogContext, _, _) {
    final colors = Theme.of(dialogContext).colorScheme;
    final name = room['name']?.toString() ?? '';
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final unread = (room['unreadCount'] as num?)?.toInt() ?? 0;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(SocoTokens.space5),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Material(
                key: const ValueKey('chat-peek-dialog'),
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(SocoTokens.space4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ConversationAvatarView(
                            room: room,
                            size: 44,
                            fetchProfileImage: !api.isDemo,
                          ),
                          const SizedBox(width: SocoTokens.space3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: SocoTokens.subtitle,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (unread > 0)
                                  Text(
                                    '$unread',
                                    style: TextStyle(
                                      fontSize: SocoTokens.caption,
                                      fontWeight: FontWeight.w700,
                                      color: colors.primary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: SocoTokens.space3),
                      Container(
                        padding: const EdgeInsets.all(SocoTokens.space3),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusMd,
                          ),
                        ),
                        child: Text(
                          preview,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: SocoTokens.body,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: SocoTokens.space3),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(SocoTokens.touch),
                        ),
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          onOpen();
                        },
                        icon: const AppIcon(
                          LucideIcons.messageCircle,
                          size: 18,
                        ),
                        label: Text(tr(dialogContext, 'chat.peekOpen')),
                      ),
                      const SizedBox(height: SocoTokens.space2),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(
                                  SocoTokens.touch,
                                ),
                              ),
                              onPressed: () {
                                Navigator.pop(dialogContext);
                                onTogglePin();
                              },
                              icon: const AppIcon(LucideIcons.pin, size: 16),
                              label: Text(
                                tr(
                                  dialogContext,
                                  pinned ? 'chat.peekUnpin' : 'chat.peekPin',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: SocoTokens.space2),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(
                                  SocoTokens.touch,
                                ),
                              ),
                              onPressed: () {
                                Navigator.pop(dialogContext);
                                onToggleLock();
                              },
                              icon: AppIcon(
                                locked
                                    ? LucideIcons.lockOpen
                                    : LucideIcons.lock,
                                size: 16,
                              ),
                              label: Text(
                                tr(
                                  dialogContext,
                                  locked
                                      ? 'chatLock.unlockRoom'
                                      : 'chatLock.lockRoom',
                                ),
                              ),
                            ),
                          ),
                        ],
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
);
