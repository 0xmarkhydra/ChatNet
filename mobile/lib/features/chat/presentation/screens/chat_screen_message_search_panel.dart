part of '../../../../chat_screen.dart';

/// In-chat search bar with its filters and results.
extension _ChatMessageSearchPanel on _ChatScreenState {
  Widget _messageSearchPanel() {
    final participants = <String, String>{};
    for (final message in messages) {
      final id = message['senderId']?.toString() ?? '';
      if (id.isNotEmpty) {
        participants.putIfAbsent(
          id,
          () =>
              message['sender']?.toString() ??
              tr(context, 'chat.find.unknownSender').replaceFirst('{id}', id),
        );
      }
    }
    final scheme = Theme.of(context).colorScheme;
    final filterShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: scheme.outlineVariant),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Material(
                  color: scheme.surfaceContainerLow,
                  shape: filterShape,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        key: const ValueKey('conversation-search-sender'),
                        isExpanded: true,
                        value: searchSenderId,
                        style: TextStyle(color: scheme.onSurface, fontSize: 13),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr(context, 'chat.find.allSenders')),
                          ),
                          for (final entry in participants.entries)
                            DropdownMenuItem<String?>(
                              value: entry.key,
                              child: Text(
                                entry.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          _update(() => searchSenderId = value);
                          _scheduleMessageSearch();
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: OutlinedButton.icon(
                  key: const ValueKey('conversation-search-date'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: scheme.onSurface,
                    backgroundColor: scheme.surfaceContainerLow,
                    side: BorderSide(color: scheme.outlineVariant),
                    shape: filterShape,
                  ),
                  onPressed: () async {
                    final selection = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      initialDateRange: searchDates,
                      helpText: tr(context, 'chat.find.calendarTitle'),
                    );
                    if (selection != null && mounted) {
                      _update(() => searchDates = selection);
                      _scheduleMessageSearch();
                    }
                  },
                  icon: const AppIcon(LucideIcons.calendarDays, size: 17),
                  label: Text(
                    searchDates == null
                        ? tr(context, 'chat.find.period')
                        : '${searchDates!.start.day}/${searchDates!.start.month}'
                              ' – ${searchDates!.end.day}/${searchDates!.end.month}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (searchDates != null)
                IconButton(
                  tooltip: tr(context, 'chat.find.clearDates'),
                  onPressed: () {
                    _update(() => searchDates = null);
                    _scheduleMessageSearch();
                  },
                  icon: const AppIcon(LucideIcons.x, size: 16),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              tr(
                context,
                'chat.find.count',
              ).replaceFirst('{count}', _filteredMessages().length.toString()),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
            ),
          ),
          if (searchLoading) const LinearProgressIndicator(minHeight: 2),
          if (searchError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                searchError,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ),
          if (searchHasMore)
            TextButton.icon(
              onPressed: searchLoading ? null : _loadMoreMessageSearch,
              icon: const AppIcon(LucideIcons.chevronDown, size: 17),
              label: Text(tr(context, 'chat.find.loadMore')),
            ),
        ],
      ),
    );
  }
}
