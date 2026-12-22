import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';

import '../api.dart';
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
    final searching = searchController.text.trim().isNotEmpty;
    final entries = channelPreviews(
      channels,
      generalChannel: generalChannel,
      query: searchController.text,
    );
    return Material(
      color: Colors.white,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(left: BorderSide(color: Color(0xFFE5E5E5))),
        ),
        child: Column(
          children: [
            _sectionHeader(context),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          tr(context, 'inbox.topicNoResults'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14, color: _muted),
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
                            itemBuilder: (context, index) =>
                                _topicRow(context, entries[index]),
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
                                    const AppIcon(
                                      Icons.forum_outlined,
                                      size: 84,
                                      color: _accent,
                                    ),
                                    const SizedBox(height: 18),
                                    Text(
                                      tr(context, 'inbox.topicEmpty'),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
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
                                      style: const TextStyle(
                                        fontSize: 14,
                                        color: _muted,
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
  Widget _sectionHeader(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 6, 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            tr(context, 'chat.textChannels'),
            style: const TextStyle(
              fontSize: 12,
              letterSpacing: .6,
              fontWeight: FontWeight.w800,
              color: _muted,
            ),
          ),
        ),
        if (canCreate && !loading)
          IconButton(
            key: const ValueKey('topic-create-action'),
            tooltip: tr(context, 'inbox.topicCreate'),
            visualDensity: VisualDensity.compact,
            onPressed: onCreate,
            icon: const AppIcon(LucideIcons.plus, size: 22, color: _muted),
          ),
      ],
    ),
  );

  Widget _topicRow(BuildContext context, ChannelPreview channel) {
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: channel.id == selectedId
            ? const Color(0xFFE8F1FB)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('mobile-channel-${channel.id}'),
          onTap: () => onSelect(channel.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 59),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.tag, size: 20, color: _muted),
                          ),
                        )
                      else
                        AppIcon(
                          Icons.tag_rounded,
                          size: 20,
                          color: channel.id == 0
                              ? const Color(0xFFBFC3C6)
                              : _accent,
                        ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          channel.id == 0
                              ? tr(context, 'inbox.general')
                              : channel.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: channel.unreadCount > 0
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: Color(0xFF222222),
                          ),
                        ),
                      ),
                      if (channel.muted)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: AppIcon(
                            Icons.notifications_off_outlined,
                            size: 13,
                            color: _muted,
                          ),
                        ),
                      if (channel.lastMessageAt.isNotEmpty)
                        Text(
                          channelPreviewTime(
                            channel.lastMessageAt,
                            locale: UiTranslations.localeOf(context),
                          ),
                          style: const TextStyle(fontSize: 12, color: _muted),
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
                              fontSize: 15,
                              color: preview.isEmpty
                                  ? _muted
                                  : const Color(0xFF666666),
                            ),
                            children: [
                              if (sender.isNotEmpty)
                                TextSpan(
                                  text: '$sender: ',
                                  style: const TextStyle(
                                    color: Color(0xFF397FB8),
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
                            color: channel.muted
                                ? const Color(0xFFBFC3C6)
                                : _accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            '${channel.unreadCount}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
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
