import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../localization.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../models/contact_card_link.dart';
import '../../../../widgets.dart';

/// Card shown in place of a message that holds a contact card link.
class ContactCard extends StatefulWidget {
  const ContactCard({
    super.key,
    required this.api,
    required this.username,
    this.onOpen,
    this.friend = false,
    this.showQr = true,
    this.showPhone = false,
    this.phone = '',
  });

  final Api api;
  final String username;
  final void Function(String displayName)? onOpen;
  final bool friend;
  final bool showQr;
  final bool showPhone;
  final String phone;

  @override
  State<ContactCard> createState() => _ContactCardState();
}

class _ContactCardState extends State<ContactCard> {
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
    final colors = Theme.of(context).colorScheme;
    final foreground = widget.friend ? colors.onSurface : Colors.white;
    final radius = BorderRadius.circular(SocoTokens.radiusLg);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        width: 288,
        decoration: BoxDecoration(
          gradient: widget.friend
              ? null
              : const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xff293781), Color(0xff5145e5)],
                ),
        ),
        child: InkWell(
          key: ValueKey('contact-card-${widget.username}'),
          onTap: widget.onOpen == null ? null : () => widget.onOpen!(name),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.friend
                        ? colors.tertiary.withValues(alpha: .14)
                        : Colors.white12,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    child: Text(
                      tr(context, 'chat.contactCard').toUpperCase(),
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: widget.friend ? colors.tertiary : foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    UserAvatar(
                      name: name,
                      username: widget.username,
                      size: 44,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                    const SizedBox(width: 10),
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
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '@${widget.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: widget.friend
                                  ? colors.onSurfaceVariant
                                  : Colors.white,
                              fontSize: SocoTokens.caption,
                            ),
                          ),
                          if (widget.showPhone &&
                              widget.phone.trim().isNotEmpty)
                            Text(
                              widget.phone.trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: widget.friend
                                    ? colors.onSurfaceVariant
                                    : Colors.white70,
                                fontSize: SocoTokens.caption,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (widget.showQr) ...[
                      const SizedBox(width: 6),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusSm,
                          ),
                        ),
                        child: QrImageView(
                          data: contactCardUrl(widget.username),
                          size: 56,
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
    );
  }
}
