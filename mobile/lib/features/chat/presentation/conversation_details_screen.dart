import 'package:soco/localization.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/sky_app_bar.dart';
import 'package:soco/core/widgets/sky_scene.dart';

import '../../../api.dart';
import '../../../core/theme/sovo_colors.dart';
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
  ).showSnackBar(SnackBar(content: Text(tr(context, 'ui.comingSoon'))));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final canvas = dark ? theme.scaffoldBackgroundColor : context.sovo.bg;
    final name = '${conversation['name'] ?? tr(context, 'ui.chat')}';
    final group = conversation['type'] == 'group';
    return Scaffold(
      key: const ValueKey('conversation-details-screen'),
      backgroundColor: canvas,
      appBar: SkyAppBar(
        title: tr(context, 'chat.details'),
        scene: group ? SkyScene.explore : SkyScene.chat,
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
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (group)
            Center(
              child: Text(
                tr(
                  context,
                  'feedx.members',
                ).replaceFirst('{n}', '${conversation['memberCount'] ?? 0}'),
                style: TextStyle(
                  color: dark ? scheme.onSurfaceVariant : context.sovo.text2,
                ),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              _action(
                context,
                LucideIcons.search,
                tr(context, 'chat.info.search'),
                onSearch,
              ),
              _action(
                context,
                muted ? LucideIcons.bellOff : LucideIcons.bell,
                tr(context, 'chat.info.mute'),
                onMute,
              ),
              _action(
                context,
                LucideIcons.folder,
                tr(context, 'ui.folder'),
                onFolder,
              ),
            ],
          ),
          if (content.isNotEmpty)
            _group(context, tr(context, 'ui.contentAndTools'), content),
          if (personal.isNotEmpty)
            _group(
              context,
              tr(context, 'ui.personalizationAndSecurity'),
              personal,
            ),
          if (admin.isNotEmpty)
            _group(context, tr(context, 'ui.groupAdmin'), admin),
        ],
      ),
    );
  }

  Widget _action(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback? onTap,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: OutlinedButton.icon(
          onPressed: onTap ?? () => _soon(context),
          icon: AppIcon(icon, size: 18),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            foregroundColor: dark ? scheme.secondary : context.sovo.accent,
            side: BorderSide(
              color: dark ? scheme.outlineVariant : context.sovo.line,
            ),
            backgroundColor: dark ? scheme.surface : Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
      ),
    );
  }

  Widget _group(BuildContext context, String title, List<DetailsEntry> rows) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final secondary = dark ? scheme.onSurfaceVariant : context.sovo.text2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: secondary,
              letterSpacing: .4,
            ),
          ),
        ),
        Material(
          color: dark ? scheme.surface : Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: dark ? scheme.outlineVariant : context.sovo.line,
            ),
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
                      : AppIcon(
                          rows[i].icon!,
                          size: 24,
                          color: dark ? scheme.secondary : context.sovo.accent,
                        ),
                  title: Text(
                    rows[i].title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rows[i].value,
                        style: TextStyle(color: secondary, fontSize: 13),
                      ),
                      AppIcon(LucideIcons.chevronRight, color: secondary),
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
}
