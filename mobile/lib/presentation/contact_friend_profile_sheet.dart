import 'package:flutter/material.dart';

import '../api.dart';
import '../call_surface.dart';
import '../theme.dart';
import '../widgets.dart';

/// PWA ContactsView / ContactFriendProfile mobile layout:
/// avatar/name, icon-only message/call actions, and contact options.
class ContactFriendProfileSheet extends StatelessWidget {
  const ContactFriendProfileSheet({
    super.key,
    required this.person,
    required this.metadata,
    required this.api,
    required this.onMessage,
    required this.onViewProfile,
    required this.onUpdateMetadata,
    required this.onUnfriend,
    required this.onBlock,
    required this.onReport,
  });

  final Json person;
  final Json metadata;
  final Api api;
  final VoidCallback onMessage;
  final VoidCallback onViewProfile;
  final Future<void> Function(String field) onUpdateMetadata;
  final Future<void> Function() onUnfriend;
  final Future<void> Function() onBlock;
  final Future<void> Function() onReport;

  @override
  Widget build(BuildContext context) {
    final name = (metadata['nickname']?.toString().isNotEmpty ?? false)
        ? metadata['nickname'].toString()
        : (person['displayName']?.toString() ??
              person['username']?.toString() ??
              '');
    final blocked =
        person['blockedByMe'] == true || person['blockedByOther'] == true;
    final note = metadata['note']?.toString() ?? '';
    final favorite = metadata['favorite'] == true;

    Widget actionButton({
      required IconData icon,
      required String tooltip,
      required VoidCallback? onTap,
    }) => IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        backgroundColor: icon == Icons.chat_bubble_outline_rounded
            ? socoBlue
            : const Color(0xFFEDF2FF),
        foregroundColor: icon == Icons.chat_bubble_outline_rounded
            ? Colors.white
            : socoBlue,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      icon: Icon(icon, size: 20),
    );

    Widget option({required String title, required VoidCallback onTap}) =>
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF7185A9),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            textStyle: const TextStyle(fontSize: 11),
          ),
          onPressed: onTap,
          child: Text(title),
        );

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        key: const ValueKey('friend-profile-dialog'),
        constraints: const BoxConstraints(maxWidth: 354),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Thông tin bạn bè',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: Color(0xFF182947),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('friend-profile-close'),
                    tooltip: 'Đóng hồ sơ bạn bè',
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFEEF2FA),
                      foregroundColor: const Color(0xFF415679),
                      fixedSize: const Size(32, 32),
                      minimumSize: const Size(32, 32),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 19),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                key: const ValueKey('friend-profile-content'),
                padding: const EdgeInsets.fromLTRB(13, 0, 13, 15),
                children: [
                  Container(
                    key: const ValueKey('friend-profile-hero'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                    decoration: BoxDecoration(
                      color: socoSurfaceMuted,
                      border: Border.all(color: socoLine),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        UserAvatar(
                          key: const ValueKey('friend-profile-avatar'),
                          name: name,
                          username: person['username']?.toString(),
                          online: person['online'] == true && !blocked,
                          size: 76,
                          circular: true,
                          fetchProfileImage: !api.isDemo,
                        ),
                        const SizedBox(height: 7),
                        Text(
                          name,
                          style: const TextStyle(
                            color: socoNavy,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            person['blockedByOther'] == true
                                ? 'Bạn đã bị chặn'
                                : person['blockedByMe'] == true
                                ? 'Bạn đã chặn người này'
                                : person['online'] == true
                                ? 'Đang hoạt động'
                                : 'Ngoại tuyến',
                            if (person['mutualGroups'] is num &&
                                (person['mutualGroups'] as num) > 0)
                              '${person['mutualGroups']} nhóm chung',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11,
                            color: person['online'] == true && !blocked
                                ? const Color(0xFF00A86E)
                                : const Color(0xFF798AAB),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            actionButton(
                              icon: Icons.chat_bubble_outline_rounded,
                              tooltip: 'Nhắn tin',
                              onTap: onMessage,
                            ),
                            const SizedBox(width: 12),
                            actionButton(
                              icon: Icons.call_outlined,
                              tooltip: 'Gọi thoại',
                              onTap: blocked
                                  ? null
                                  : () async {
                                      try {
                                        if (!api.isDemo) {
                                          await showCallSurface(
                                            context,
                                            api: api,
                                            conversation: const {},
                                            video: false,
                                          );
                                          return;
                                        }
                                        final conversation = object(
                                          await api.request(
                                            'POST',
                                            '/api/conversations/direct',
                                            {'username': person['username']},
                                          ),
                                        );
                                        if (!context.mounted) return;
                                        await showCallSurface(
                                          context,
                                          api: api,
                                          conversation: conversation,
                                          video: false,
                                        );
                                      } catch (error) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(content: Text('$error')),
                                          );
                                        }
                                      }
                                    },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Divider(color: Color(0xFFE7EDF7), height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Thông tin bạn bè',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: Color(0xFF182947),
                          ),
                        ),
                        const SizedBox(height: 9),
                        _info(
                          Icons.person_outline,
                          '@${person['username'] ?? ''}',
                        ),
                        if (person['mutualGroups'] is num) ...[
                          const SizedBox(height: 9),
                          _info(
                            Icons.people_outline,
                            '${person['mutualGroups']} nhóm chung',
                          ),
                        ],
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 9),
                          _info(Icons.favorite_border, note),
                        ],
                        const SizedBox(height: 9),
                        InkWell(
                          onTap: onViewProfile,
                          child: _info(Icons.person_outline, 'Xem hồ sơ'),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F7FB),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.more_horiz,
                              size: 20,
                              color: Color(0xFF697EA4),
                            ),
                            SizedBox(width: 9),
                            Text(
                              'Tùy chọn',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            option(
                              title: 'Đặt biệt danh',
                              onTap: () => onUpdateMetadata('nickname'),
                            ),
                            option(
                              title: favorite ? 'Bỏ yêu thích' : 'Ghim',
                              onTap: () => onUpdateMetadata('favorite'),
                            ),
                            if (person['blockedByOther'] != true)
                              option(
                                title: person['blockedByMe'] == true
                                    ? 'Bỏ chặn'
                                    : 'Chặn',
                                onTap: onBlock,
                              ),
                            option(title: 'Báo cáo', onTap: onReport),
                            option(title: 'Hủy kết bạn', onTap: onUnfriend),
                            option(
                              title: 'Ghi chú riêng',
                              onTap: () => onUpdateMetadata('note'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _info(IconData icon, String label) => Row(
    children: [
      Icon(icon, size: 19, color: socoBlue),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF30415F)),
        ),
      ),
    ],
  );
}
