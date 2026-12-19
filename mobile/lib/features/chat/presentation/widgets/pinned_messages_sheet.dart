import 'package:flutter/material.dart';
import '../../../../widgets.dart' show UserAvatar;
import '../../../../core/widgets/app_icon.dart';
import 'message_pin_badge.dart';

class PinnedMessagesSheet extends StatelessWidget {
  const PinnedMessagesSheet({
    super.key,
    required this.pins,
    required this.authorLabel,
    required this.directUsername,
    required this.viewerId,
    required this.fetchProfileImage,
  });

  final List<Map<String, dynamic>> pins;
  final String Function(Map<String, dynamic>) authorLabel;
  final String? directUsername;
  final Object? viewerId;
  final bool fetchProfileImage;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final vi = Localizations.localeOf(context).languageCode == 'vi';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .68,
      minChildSize: .35,
      maxChildSize: .92,
      builder: (context, controller) => SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text(
                vi ? 'Tin nhắn đã ghim' : 'Pinned messages',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                itemCount: pins.length,
                separatorBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(left: 42),
                  child: Divider(height: 24),
                ),
                itemBuilder: (context, index) {
                  final pin = pins[index];
                  final message = Map<String, dynamic>.from(
                    pin['message'] as Map,
                  );
                  final mine = message['senderId'] == viewerId;
                  final author = authorLabel(message);
                  final date = DateTime.tryParse(
                    message['createdAt']?.toString() ?? '',
                  )?.toLocal();
                  final text = message['text']?.toString().trim() ?? '';
                  final username = !mine && directUsername != null
                      ? directUsername
                      : message['sender']?.toString();
                  return InkWell(
                    key: ValueKey('pinned-sheet-message-${message['id']}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.of(context).pop(message),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        UserAvatar(
                          name: author,
                          username: username,
                          size: 30,
                          circular: true,
                          fetchProfileImage: fetchProfileImage,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final authorText = Text(
                                    message['forwarded'] == true
                                        ? (vi
                                              ? '$author đã chuyển tiếp một tin nhắn'
                                              : '$author forwarded a message')
                                        : author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  );
                                  if (date == null) return authorText;
                                  final dateText = Text(
                                    MaterialLocalizations.of(
                                      context,
                                    ).formatShortDate(date),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  );
                                  final largeText =
                                      MediaQuery.textScalerOf(
                                        context,
                                      ).scale(12) >
                                      18;
                                  if (constraints.maxWidth < 185 || largeText) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [authorText, dateText],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      Expanded(child: authorText),
                                      Flexible(child: dateText),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 9),
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    constraints: const BoxConstraints(
                                      maxWidth: 400,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Text(
                                      text.isEmpty
                                          ? (vi ? 'Tệp đính kèm' : 'Attachment')
                                          : text,
                                      maxLines: 12,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        height: 1.4,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                  const Positioned(
                                    top: -13,
                                    left: -8,
                                    child: MessagePinBadge(),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppIcon(
                          LucideIcons.chevronRight,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
