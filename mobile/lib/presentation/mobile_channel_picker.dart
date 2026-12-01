import 'package:flutter/material.dart';

import '../api.dart';
import '../models/json_readers.dart';
import 'channel_list_presenter.dart';
import 'chat_rich_media.dart';

/// PWA-style channel picker connected to the same animated avatar boundary.
/// Search remains owned by the parent so expanding/collapsing the avatar rail
/// never discards the query or selected channel.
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
  });

  final JsonMap group;
  final List<JsonMap> channels;
  final JsonMap? generalChannel;
  final TextEditingController searchController;
  final bool loading;
  final int selectedId;
  final VoidCallback onSearchChanged;
  final ValueChanged<int> onSelect;

  static const _tones = [
    Color(0xFFEAF0FF),
    Color(0xFFFCECE8),
    Color(0xFFE7F6ED),
    Color(0xFFF3EDFB),
    Color(0xFFFFF2DB),
    Color(0xFFE6F4F8),
  ];

  static const _toneText = [
    Color(0xFF477BE2),
    Color(0xFFCA7264),
    Color(0xFF449B71),
    Color(0xFF9870C4),
    Color(0xFFB78A44),
    Color(0xFF478CA1),
  ];

  @override
  Widget build(BuildContext context) {
    final entries = channelPreviews(
      channels,
      generalChannel: generalChannel,
      query: searchController.text,
    );
    return Material(
      color: Colors.white,
      child: Column(
        children: [
          SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 9, 10, 8),
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: 34,
                  child: TextField(
                    key: const ValueKey('mobile-channel-search'),
                    controller: searchController,
                    onChanged: (_) => onSearchChanged(),
                    textAlignVertical: TextAlignVertical.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF273C60),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Tìm kênh hội thoại...',
                      hintStyle: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92A0B4),
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Color(0xFF7991B5),
                        size: 16,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      suffixIcon: searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Xóa tìm kiếm kênh',
                              onPressed: () {
                                searchController.clear();
                                onSearchChanged();
                              },
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.close_rounded, size: 15),
                            ),
                      suffixIconConstraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF4F7FD),
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: const BorderSide(color: Color(0xFFE0E8F6)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(11),
                        borderSide: const BorderSide(color: Color(0xFF8BAEFF)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : entries.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Không tìm thấy kênh phù hợp.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF91A0B4),
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    key: const ValueKey('mobile-channel-picker'),
                    padding: const EdgeInsets.fromLTRB(10, 13, 10, 12),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final channel = entries[index];
                      final selected = channel.id == selectedId;
                      return Padding(
                        padding: EdgeInsets.zero,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: Color(0xFFEEF2FA)),
                            ),
                          ),
                          child: Material(
                            color: selected
                                ? const Color(0xFFEAF1FF)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(9),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey('mobile-channel-${channel.id}'),
                              onTap: () => onSelect(channel.id),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 75,
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  9,
                                  12,
                                  0,
                                  12,
                                ),
                                child: Row(
                                  children: [
                                    _avatar(channel, selected),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        channel.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Color(
                                                            0xFF1E2B41,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    if (channel.muted) ...[
                                                      const SizedBox(width: 4),
                                                      const Icon(
                                                        Icons
                                                            .notifications_off_outlined,
                                                        size: 13,
                                                        color: Color(
                                                          0xFF8999B4,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                              if (channel
                                                  .lastMessageAt
                                                  .isNotEmpty)
                                                Text(
                                                  channelPreviewTime(
                                                    channel.lastMessageAt,
                                                  ),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Color(0xFF8997AB),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 5),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  channel.lastMessage.isEmpty
                                                      ? 'Chưa có tin nhắn'
                                                      : conversationMessagePreview(
                                                          channel.lastMessage,
                                                        ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color: Color(0xFF7B899F),
                                                  ),
                                                ),
                                              ),
                                              if (channel.unreadCount > 0)
                                                Container(
                                                  margin: const EdgeInsets.only(
                                                    left: 4,
                                                  ),
                                                  height: 23,
                                                  constraints:
                                                      const BoxConstraints(
                                                        minWidth: 23,
                                                      ),
                                                  alignment: Alignment.center,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                      0xFF3473E7,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    channel.unreadCount > 99
                                                        ? '99+'
                                                        : '${channel.unreadCount}',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _avatar(ChannelPreview channel, bool selected) {
    final imageUrl = resolveAvatarImageUrl(
      channel.id == 0 ? group['avatarUrl']?.toString() : channel.avatarUrl,
    );
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF477BE2) : _tones[channel.tone],
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          channel.initials,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : _toneText[channel.tone],
          ),
        ),
      ),
    );
    return SizedBox.square(
      dimension: 44,
      child: imageUrl == null || imageUrl.isEmpty
          ? fallback
          : ClipOval(
              child: Image.network(
                imageUrl,
                fit: BoxFit.cover,
                webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                frameBuilder: (_, child, frame, synchronous) =>
                    frame != null || synchronous ? child : fallback,
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
    );
  }
}
