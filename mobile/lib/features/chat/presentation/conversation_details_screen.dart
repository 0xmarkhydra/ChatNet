import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../theme.dart';
import '../../../widgets.dart';

/// One tappable row in the details screen. A null [onTap] means the backend
/// feature is not wired yet: it shows a "coming soon" toast and is listed in
/// docs/mobile/MOBILE_DESIGN_GAPS.md.
class DetailsEntry {
  const DetailsEntry(this.title, this.value, {this.onTap, this.icon});
  final String title;
  final String value;
  final VoidCallback? onTap;
  final IconData? icon;
}

/// 02g Conversation details and admin.
class ConversationDetailsScreen extends StatelessWidget {
  const ConversationDetailsScreen({
    super.key,
    required this.conversation,
    this.content = const [],
    this.personal = const [],
    this.admin = const [],
    this.onSearch,
    this.onMute,
    this.onFolder,
    this.muted = false,
  });

  final Json conversation;
  final List<DetailsEntry> content;
  final List<DetailsEntry> personal;
  final List<DetailsEntry> admin;
  final VoidCallback? onSearch;
  final VoidCallback? onMute;
  final VoidCallback? onFolder;
  final bool muted;

  void _soon(BuildContext context) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('Tính năng đang phát triển')));

  @override
  Widget build(BuildContext context) {
    final name = '${conversation['name'] ?? 'Hội thoại'}';
    final group = conversation['type'] == 'group';
    return Scaffold(
      key: const ValueKey('conversation-details-screen'),
      backgroundColor: socoCanvas,
      appBar: AppBar(
        backgroundColor: socoCanvas,
        title: const Text('Thông tin hội thoại'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Center(
            child: UserAvatar(
              name: name,
              size: 72,
              group: group,
              circular: true,
              fetchProfileImage: false,
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          if (group)
            Center(
              child: Text(
                '${conversation['memberCount'] ?? 0} thành viên',
                style: const TextStyle(color: socoMuted),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              _action(context, Icons.search, 'Tìm tin', onSearch),
              _action(
                context,
                muted
                    ? Icons.notifications_off_outlined
                    : Icons.notifications_none,
                'Tắt báo',
                onMute,
              ),
              _action(context, Icons.folder_outlined, 'Thư mục', onFolder),
            ],
          ),
          if (content.isNotEmpty)
            _group(context, 'Nội dung & tiện ích', content),
          if (personal.isNotEmpty)
            _group(context, 'Cá nhân hóa & bảo mật', personal),
          if (admin.isNotEmpty) _group(context, 'Quản trị nhóm', admin),
        ],
      ),
    );
  }

  Widget _action(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback? onTap,
  ) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: OutlinedButton.icon(
        onPressed: onTap ?? () => _soon(context),
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: socoBlue,
          side: const BorderSide(color: socoLine),
          backgroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    ),
  );

  Widget _group(BuildContext context, String title, List<DetailsEntry> rows) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
            child: Text(
              title.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: socoMuted,
                letterSpacing: .4,
              ),
            ),
          ),
          Material(
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: socoLine),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    key: ValueKey('details-${rows[i].title}'),
                    leading: rows[i].icon == null
                        ? null
                        : Icon(rows[i].icon, color: socoBlue),
                    title: Text(
                      rows[i].title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          rows[i].value,
                          style: const TextStyle(
                            color: socoMuted,
                            fontSize: 13,
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: socoMuted),
                      ],
                    ),
                    onTap: rows[i].onTap ?? () => _soon(context),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
}
