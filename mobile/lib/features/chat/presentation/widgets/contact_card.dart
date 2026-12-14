import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../localization.dart';
import '../../../../theme.dart';
import '../../../../widgets.dart';

/// Card shown in place of a message that holds a contact card link.
class ContactCard extends StatefulWidget {
  const ContactCard({
    super.key,
    required this.api,
    required this.username,
    required this.onOpen,
  });

  final Api api;
  final String username;
  final void Function(String displayName) onOpen;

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
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        side: const BorderSide(color: socoLine),
      ),
      child: InkWell(
        key: ValueKey('contact-card-${widget.username}'),
        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        onTap: () => widget.onOpen(name),
        child: Container(
          width: 240,
          padding: const EdgeInsets.all(SocoTokens.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'chat.contactCard'),
                style: const TextStyle(
                  color: socoMuted,
                  fontSize: SocoTokens.caption,
                ),
              ),
              const SizedBox(height: SocoTokens.space2),
              Row(
                children: [
                  UserAvatar(
                    name: name,
                    username: widget.username,
                    size: 44,
                    fetchProfileImage: !widget.api.isDemo,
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
                            color: socoText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '@${widget.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: socoMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
