import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../core/theme/soco_dark_theme.dart';
import '../core/theme/soco_tokens.dart';
import '../core/theme/sovo_colors.dart';
import '../localization.dart';
import '../models/json_readers.dart';
import 'channel_list_presenter.dart';
import 'chat_rich_media.dart';

/// Topic list beneath the shared group header. The parent owns search,
/// permission checks and conversation navigation.
class MobileChannelPicker extends StatelessWidget {
  const MobileChannelPicker({
    super.key,
    required this.group,
    required this.channels,
    this.generalChannel,
    required this.searchController,
    required this.loading,
    required this.selectedId,
    required this.onSearchChanged,
    required this.onSelect,
    this.canCreate = false,
    this.onCreate,
    this.currentUserId,
  });

  final JsonMap group;
  final List<JsonMap> channels;
  final JsonMap? generalChannel;
  final TextEditingController searchController;
  final bool loading;
  final int selectedId;
  final VoidCallback onSearchChanged;
  final ValueChanged<int> onSelect;
  final bool canCreate;
  final int? currentUserId;
  final VoidCallback? onCreate;

  static const _accent = Color(0xFF4B98D9);
  static const _muted = Color(0xFF8B9095);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final surfaceColor = context.sovo.surface;
    final borderColor = dark ? SocoDarkColors.line : const Color(0xFFE5E5E5);
    final mutedColor = dark ? colors.onSurfaceVariant : _muted;
    final accentColor = dark ? SocoDarkColors.accentText : _accent;
    final searching = searchController.text.trim().isNotEmpty;
    final entries = channelPreviews(
      channels,
      generalChannel: generalChannel,
      query: searchController.text,
    );
    return Material(
      color: surfaceColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: borderColor)),
        ),
        child: Column(
          children: [
            _sectionHeader(context, mutedColor: mutedColor),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(SocoTokens.space4),
                        child: Text(
                          tr(context, 'inbox.topicNoResults'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: SocoTokens.body,
                            color: mutedColor,
                          ),
                        ),
                      ),
                    )
                  : CustomScrollView(
                      key: const ValueKey('mobile-channel-picker'),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          sliver: SliverList.builder(
                            itemCount: entries.length,
                            itemBuilder: (context, index) => _topicRow(
                              context,
                              entries[index],
                              dark: dark,
                              colors: colors,
                              mutedColor: mutedColor,
                              accentColor: accentColor,
                            ),
                          ),
                        ),
                        if (!searching && channels.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(22),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIcon(
                                      LucideIcons.messageSquare,
                                      size: 72,
                                      color: accentColor,
                                    ),
                                    const SizedBox(height: 18),
                                    Text(
                                      tr(context, 'inbox.topicEmpty'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      tr(
                                        context,
                                        canCreate
                                            ? 'inbox.topicEmptyHint'
                                            : 'inbox.topicEmptyMember',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: SocoTokens.body,
                                        color: mutedColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            SizedBox(
              height: searching || MediaQuery.viewInsetsOf(context).bottom > 0
                  ? 8
                  : 88,
            ),
          ],
        ),
      ),
    );
  }

  /// Discord-style section label; creating a topic lives here, not in a FAB
  /// that would collide with the floating translate shortcut.
  Widget _sectionHeader(BuildContext context, {required Color mutedColor}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr(context, 'chat.textChannels'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  letterSpacing: .6,
                  fontWeight: FontWeight.w700,
                  color: mutedColor,
                ),
              ),
            ),
            if (canCreate && !loading)
              IconButton(
                key: const ValueKey('topic-create-action'),
                tooltip: tr(context, 'inbox.topicCreate'),
                visualDensity: VisualDensity.compact,
                onPressed: onCreate,
                icon: AppIcon(
                  LucideIcons.plus,
                  size: SocoTokens.iconMd,
                  color: mutedColor,
                ),
              ),
          ],
        ),
      );

  Widget _topicRow(
    BuildContext context,
    ChannelPreview channel, {
    required bool dark,
    required ColorScheme colors,
    required Color mutedColor,
    required Color accentColor,
  }) {
    final preview = conversationMessagePreview(channel.lastMessage);
    final sender = preview.isEmpty
        ? ''
        : (channel.lastMessageSenderId != null &&
                  channel.lastMessageSenderId == currentUserId
              ? tr(context, 'inbox.you')
              : channel.lastMessageSender);
    final avatarUrl = channel.id == 0
        ? null
        : resolveAvatarImageUrl(channel.avatarUrl);
    final isSelected = channel.id == selectedId;
    final selectedBg = dark
        ? SocoDarkColors.accentSoft
        : const Color(0xFFE8F1FB);
    final selectedBorder = dark
        ? SocoDarkColors.accentText.withValues(alpha: 0.35)
        : Colors.transparent;
    final titleColor = dark ? colors.onSurface : const Color(0xFF222222);
    final previewColor = preview.isEmpty
        ? mutedColor
        : (dark ? colors.onSurfaceVariant : const Color(0xFF666666));
    final senderColor = dark
        ? SocoDarkColors.accentText
        : const Color(0xFF397FB8);
    final generalHashColor = dark
        ? colors.onSurfaceVariant
        : const Color(0xFFBFC3C6);
    final badgeColor = channel.muted
        ? (dark ? colors.outlineVariant : const Color(0xFFBFC3C6))
        : (dark ? SocoDarkColors.primary : _accent);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: isSelected ? selectedBg : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
          side: isSelected
              ? BorderSide(color: selectedBorder)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('mobile-channel-${channel.id}'),
          onTap: () => onSelect(channel.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 59),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (avatarUrl != null && avatarUrl.isNotEmpty)
                        ClipOval(
                          child: Image.network(
                            avatarUrl,
                            width: 20,
                            height: 20,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => AppIcon(
                              LucideIcons.hash,
                              size: 18,
                              color: mutedColor,
                            ),
                          ),
                        )
                      else
                        AppIcon(
                          LucideIcons.hash,
                          size: 18,
                          color: channel.id == 0
                              ? generalHashColor
                              : accentColor,
                        ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          channel.id == 0
                              ? tr(context, 'inbox.general')
                              : channel.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: SocoTokens.subtitle,
                            fontWeight: channel.unreadCount > 0 || isSelected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: titleColor,
                          ),
                        ),
                      ),
                      if (channel.muted)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: AppIcon(
                            LucideIcons.bellOff,
                            size: 13,
                            color: mutedColor,
                          ),
                        ),
                      if (channel.lastMessageAt.isNotEmpty)
                        Text(
                          channelPreviewTime(
                            channel.lastMessageAt,
                            locale: UiTranslations.localeOf(context),
                          ),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: mutedColor,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontSize: SocoTokens.body,
                              color: previewColor,
                            ),
                            children: [
                              if (sender.isNotEmpty)
                                TextSpan(
                                  text: '$sender: ',
                                  style: TextStyle(
                                    color: senderColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              TextSpan(
                                text: preview.isEmpty
                                    ? tr(context, 'inbox.topicNoMessage')
                                    : preview,
                              ),
                            ],
                          ),
                          key: ValueKey('topic-preview-${channel.id}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (channel.unreadCount > 0)
                        Container(
                          key: ValueKey('mobile-topic-unread-${channel.id}'),
                          margin: const EdgeInsets.only(left: 5),
                          constraints: const BoxConstraints(
                            minWidth: 18,
                            minHeight: 18,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: badgeColor,
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusFull,
                            ),
                          ),
                          child: Text(
                            '${channel.unreadCount}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: SocoTokens.caption,
                              fontWeight: FontWeight.w600,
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
    );
  }
}
