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
    final entries = channelPreviews(channels,
      generalChannel: generalChannel, query: searchController.text);
    return Material(
      color: Colors.white,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(left: BorderSide(color: Color(0xFFE5E5E5))),
        ),
        child: Column(
          children: [
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : entries.isEmpty
                  ? Center(child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(tr(context, 'inbox.topicNoResults'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 14, color: _muted)),
                    ))
                  : CustomScrollView(
                      key: const ValueKey('mobile-channel-picker'),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          sliver: SliverList.builder(
                            itemCount: entries.length,
                            itemBuilder: (context, index) => _topicRow(context, entries[index]),
                          ),
                        ),
                        if (!searching && channels.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.forum_outlined, size: 84, color: _accent),
                                  const SizedBox(height: 18),
                                  Text(tr(context, 'inbox.topicEmpty'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 10),
                                  Text(tr(context, canCreate ? 'inbox.topicEmptyHint' : 'inbox.topicEmptyMember'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 14, color: _muted)),
                                ],
                              ),
                            )),
                          ),
                      ],
                    ),
            ),
            if (canCreate && !loading && !searching && MediaQuery.viewInsetsOf(context).bottom == 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 14, 88),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: onCreate,
                        child: Text(tr(context, 'inbox.topicCreateHint'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: _muted, fontSize: 14)),
                      ),
                    ),
                    FloatingActionButton(
                      heroTag: 'topic-create-${group['id']}',
                      key: const ValueKey('topic-create-action'),
                      tooltip: tr(context, 'inbox.topicCreate'),
                      backgroundColor: _accent,
                      foregroundColor: Colors.white,
                      elevation: 1,
                      shape: const CircleBorder(),
                      onPressed: onCreate,
                      child: const Icon(Icons.post_add_rounded, size: 26),
                    ),
                  ],
                ),
              )
            else
              SizedBox(height: searching || MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 88),
          ],
        ),
      ),
    );
  }

  Widget _topicRow(BuildContext context, ChannelPreview channel) {
    final preview = conversationMessagePreview(channel.lastMessage);
    final sender = preview.isEmpty ? '' : (channel.lastMessageSenderId != null && channel.lastMessageSenderId == currentUserId ? tr(context, 'inbox.you') : channel.lastMessageSender);
    final avatarUrl = channel.id == 0 ? null : resolveAvatarImageUrl(channel.avatarUrl);
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFECECEC))),
      ),
      child: InkWell(
        key: ValueKey('mobile-channel-${channel.id}'),
        onTap: () => onSelect(channel.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (avatarUrl != null && avatarUrl.isNotEmpty)
                    ClipOval(child: Image.network(avatarUrl, width: 20, height: 20,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.tag, size: 20, color: _muted)))
                  else
                    Icon(Icons.tag_rounded, size: 20,
                      color: channel.id == 0 ? const Color(0xFFBFC3C6) : _accent),
                  const SizedBox(width: 5),
                  Expanded(child: Text(channel.id == 0 ? tr(context, 'inbox.general') : channel.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF222222)))),
                  if (channel.muted)
                    const Padding(padding: EdgeInsets.only(right: 4),
                      child: Icon(Icons.notifications_off_outlined, size: 13, color: _muted)),
                  if (channel.lastMessageAt.isNotEmpty)
                    Text(channelPreviewTime(channel.lastMessageAt, locale: UiTranslations.localeOf(context)),
                      style: const TextStyle(fontSize: 12, color: _muted)),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(child: Text.rich(
                    TextSpan(
                      style: TextStyle(fontSize: 15, color: preview.isEmpty ? _muted : const Color(0xFF666666)),
                      children: [
                        if (sender.isNotEmpty) TextSpan(text: '$sender: ', style: const TextStyle(color: Color(0xFF397FB8), fontWeight: FontWeight.w600)),
                        TextSpan(text: preview.isEmpty ? tr(context, 'inbox.topicNoMessage') : preview),
                      ],
                    ),
                    key: ValueKey('topic-preview-${channel.id}'),
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                  )),
                  if (channel.unreadCount > 0)
                    Container(
                      margin: const EdgeInsets.only(left: 5),
                      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: channel.muted ? const Color(0xFFBFC3C6) : _accent,
                        borderRadius: BorderRadius.circular(14)),
                      child: Text('${channel.unreadCount}',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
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