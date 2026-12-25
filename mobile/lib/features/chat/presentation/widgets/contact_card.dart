import 'package:soco/localization.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_dark_theme.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../widgets.dart';
import '../../models/contact_card_link.dart';
import '../../../../core/theme/sovo_hues.dart';

/// Card shown in place of a message that holds a contact card link.
/// Styled to match FigCraft 03b (CC-D1 Sovo Pass).
class ContactCard extends StatefulWidget {
  const ContactCard({
    super.key,
    required this.api,
    required this.username,
    this.onOpen,
    this.onCall,
    this.onMessage,
    this.onAddFriend,
    this.friend = false,
    this.showQr = true,
    this.showPhone = false,
    this.phone = '',
  });

  final Api api;
  final String username;
  final void Function(String displayName)? onOpen;
  final void Function(String displayName)? onCall;
  final void Function(String displayName)? onMessage;
  final void Function(String displayName)? onAddFriend;
  final bool friend;
  final bool showQr;
  final bool showPhone;
  final String phone;

  @override
  State<ContactCard> createState() => _ContactCardState();
}

class _ContactCardState extends State<ContactCard> {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  String displayName = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ContactCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.username != widget.username) {
      displayName = '';
      _load();
    }
  }

  Future<void> _load() async {
    final username = widget.username;
    try {
      final profile = object(
        await widget.api.request(
          'GET',
          '/api/users/${Uri.encodeComponent(username)}/profile',
        ),
      );
      final name = profile['displayName']?.toString().trim() ?? '';
      if (mounted && widget.username == username && name.isNotEmpty) {
        setState(() => displayName = name);
      }
    } catch (_) {
      // The username alone is enough to show the card.
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = displayName.isEmpty ? widget.username : displayName;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final isFriend = widget.friend;
    final foreground = isFriend
        ? (dark ? context.sovo.text : colors.onSurface)
        : Colors.white;
    final subtitleColor = isFriend
        ? (dark ? context.sovo.text2 : colors.onSurfaceVariant)
        : SovoHues.white.withValues(alpha: 0.82);
    final accentAction = dark ? context.sovo.accent : colors.primary;
    final dividerColor = isFriend
        ? (dark ? context.sovo.line : colors.outlineVariant)
        : Colors.white12;
    final footerBg = isFriend
        ? (dark ? context.sovo.surface : colors.surfaceContainerLow)
        : (dark ? SovoHues.nightCard : SovoHues.cardInk);
    final radius = BorderRadius.circular(SocoTokens.radiusLg);
    final badgeText = isFriend ? _t('ui.sovoPassFriend') : 'SOVO PASS';

    Widget actionButton({
      required IconData icon,
      required String label,
      required Color color,
      required VoidCallback? onTap,
    }) => Expanded(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final fallbackOpen = widget.onOpen == null
        ? null
        : () => widget.onOpen!(name);
    final hasFooter =
        fallbackOpen != null ||
        widget.onCall != null ||
        widget.onMessage != null ||
        widget.onAddFriend != null;

    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 296,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Ink(
              decoration: BoxDecoration(
                color: isFriend
                    ? (dark ? context.sovo.surface2 : colors.surface)
                    : null,
                gradient: isFriend
                    ? null
                    : const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [SovoHues.cardIndigo, SovoHues.cardViolet],
                      ),
              ),
              child: InkWell(
                key: ValueKey('contact-card-${widget.username}'),
                onTap: fallbackOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: isFriend
                                  ? (dark
                                        ? SocoDarkColors.emeraldText.withValues(
                                            alpha: 0.14,
                                          )
                                        : colors.tertiary.withValues(
                                            alpha: 0.14,
                                          ))
                                  : SovoHues.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusFull,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isFriend) ...[
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: dark
                                            ? SocoDarkColors.emeraldText
                                            : colors.tertiary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                  ],
                                  Text(
                                    badgeText,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 12,
                                      letterSpacing: 0.3,
                                      color: isFriend
                                          ? (dark
                                                ? SocoDarkColors.emeraldText
                                                : colors.tertiary)
                                          : Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '@${widget.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 12,
                                color: subtitleColor,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          UserAvatar(
                            name: name,
                            username: widget.username,
                            size: 48,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: foreground,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isFriend
                                      ? _t('ui.sovoFriend')
                                      : '@${widget.username}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: subtitleColor,
                                    fontSize: SocoTokens.caption,
                                  ),
                                ),
                                if (widget.showPhone &&
                                    widget.phone.trim().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    widget.phone.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isFriend
                                          ? accentAction
                                          : Colors.white70,
                                      fontSize: SocoTokens.caption,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (widget.showQr) ...[
                            const SizedBox(width: 8),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: QrImageView(
                                data: contactCardUrl(widget.username),
                                size: 58,
                                padding: const EdgeInsets.all(5),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (hasFooter)
              ColoredBox(
                color: footerBg,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: dividerColor)),
                  ),
                  child: Row(
                    children: [
                      if (isFriend) ...[
                        actionButton(
                          icon: LucideIcons.phone,
                          label: _t('ui.call'),
                          color: foreground,
                          onTap: widget.onCall != null
                              ? () => widget.onCall!(name)
                              : fallbackOpen,
                        ),
                        SizedBox(
                          width: 1,
                          height: 20,
                          child: ColoredBox(color: dividerColor),
                        ),
                        actionButton(
                          icon: LucideIcons.messageCircle,
                          label: _t('friend.message'),
                          color: accentAction,
                          onTap: widget.onMessage != null
                              ? () => widget.onMessage!(name)
                              : fallbackOpen,
                        ),
                        SizedBox(
                          width: 1,
                          height: 20,
                          child: ColoredBox(color: dividerColor),
                        ),
                        actionButton(
                          icon: LucideIcons.user,
                          label: _t('friend.title'),
                          color: subtitleColor,
                          onTap: fallbackOpen,
                        ),
                      ] else ...[
                        actionButton(
                          icon: LucideIcons.userPlus,
                          label: _t('map.addFriend'),
                          color: SovoColors.dark.accent,
                          onTap: widget.onAddFriend != null
                              ? () => widget.onAddFriend!(name)
                              : fallbackOpen,
                        ),
                        SizedBox(
                          width: 1,
                          height: 20,
                          child: ColoredBox(color: Colors.white12),
                        ),
                        actionButton(
                          icon: LucideIcons.messageCircle,
                          label: _t('friend.message'),
                          color: Colors.white,
                          onTap: widget.onMessage != null
                              ? () => widget.onMessage!(name)
                              : fallbackOpen,
                        ),
                        SizedBox(
                          width: 1,
                          height: 20,
                          child: ColoredBox(color: Colors.white12),
                        ),
                        actionButton(
                          icon: LucideIcons.user,
                          label: _t('friend.title'),
                          color: Colors.white70,
                          onTap: fallbackOpen,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
