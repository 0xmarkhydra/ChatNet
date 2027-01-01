part of '../../../../chat_screen.dart';

/// Channel list, conversation list and message search panel.
extension _ChatInboxList on _ChatScreenState {
  Widget _mobileChannelList() => NotificationListener<ScrollNotification>(
    onNotification: (notification) {
      if (notification.depth == 0) {
        widget.onMobileScroll?.call(notification, 'chat-channels');
      }
      return false;
    },
    child: MobileReverseScrollRegion(
      onReverseScroll: widget.onMobileReverseScroll,
      child: MobileChannelPicker(
        key: ValueKey(pickerGroup!['id']),
        group: pickerGroup!,
        currentUserId: (widget.api.user['id'] as num?)?.toInt(),
        channels: channels,
        generalChannel: generalChannel,
        searchController: channelSearchController,
        loading: channelsLoading,
        selectedId: selectedChannelId,
        onSearchChanged: () => _rebuild(() {}),
        onSelect: _openChannel,
        canCreate:
            _topicPermissionRoom == pickerGroup?['id'] &&
            _topicPermissionEpoch == widget.api.generation &&
            _canCreateTopic,
        onCreate: () {
          final group = pickerGroup;
          if (group != null) unawaited(_createGroupChannel(group));
        },
      ),
    ),
  );

  Widget _conversationList(List<Json> filtered) {
    return ColoredBox(
      color: context.sovo.surface,
      child: Column(
        children: [
          SectionHeading(
            eyebrow: _t('ui.messages'),
            title: _t('feedx.chat'),
            description: _t(
              'ui.chatsConnectWithoutBorders',
            ).replaceFirst('{n}', '${conversations.length}'),
            action: TextButton.icon(
              key: const ValueKey('connect-action'),
              onPressed: _newChat,
              style: TextButton.styleFrom(
                foregroundColor: context.sovo.onPrimarySoft,
                backgroundColor: context.sovo.primarySoft,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: context.sovo.line),
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const AppIcon(LucideIcons.arrowUpRight, size: 15),
              label: Text(
                _t('ui.connect'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (loading && conversations.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (error.isNotEmpty && conversations.isEmpty)
            Expanded(
              child: EmptyState(
                icon: LucideIcons.cloudOff,
                title: _t('ui.notConnected'),
                description: error,
                action: FilledButton(
                  onPressed: _refresh,
                  child: Text(_t('ui.retry')),
                ),
              ),
            )
          else if (filtered.isEmpty)
            Expanded(
              child: EmptyState(
                icon: LucideIcons.searchX,
                title: _t('ui.noChatFound'),
                description: _t('ui.tryAnotherNameOrText'),
              ),
            )
          else
            Expanded(
              child: SovoRefresh(
                onRefresh: _refresh,
                child: ListView.builder(
                  controller: conversationListScrollController,
                  padding: const EdgeInsets.fromLTRB(9, 0, 9, 12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final room = filtered[index];
                    final sender =
                        room['lastMessageSenderId'] != null &&
                            room['lastMessageSenderId'] == widget.api.user['id']
                        ? tr(context, 'inbox.you')
                        : room['lastMessageSender']?.toString() ?? '';
                    final selected = active?['id'] == room['id'];
                    final unread = (room['unreadCount'] as num?)?.toInt() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        child: Ink(
                          decoration: BoxDecoration(
                            gradient: selected
                                ? LinearGradient(
                                    colors: [
                                      context.sovo.primarySoft,
                                      _tone(
                                        SovoHues.washLilac,
                                        (c) => c.surface2,
                                      ),
                                    ],
                                  )
                                : null,
                            border: selected
                                ? Border(
                                    left: BorderSide(
                                      color: context.sovo.primary,
                                      width: 3,
                                    ),
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: InkWell(
                            onTap: () => _loadMessages(room),
                            borderRadius: BorderRadius.circular(16),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 72),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                                child: Row(
                                  children: [
                                    ConversationAvatarView(
                                      room: room,
                                      api: widget.api,
                                      size: 52,
                                      fetchProfileImage: !widget.api.isDemo,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: context.sovo.line,
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room['name']?.toString() ??
                                                        '',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: context.sovo.text,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  conversationPreviewTime(
                                                    room['lastMessageAt'],
                                                    locale:
                                                        UiTranslations.localeOf(
                                                          context,
                                                        ),
                                                  ),
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room['lastMessage']
                                                                ?.toString()
                                                                .isNotEmpty ==
                                                            true
                                                        ? '${sender.isNotEmpty ? '$sender: ' : ''}${_messagePreview(room['lastMessage'].toString())}'
                                                        : room['type'] ==
                                                              'group'
                                                        ? _t(
                                                            'feedx.members',
                                                          ).replaceFirst(
                                                            '{n}',
                                                            '${room['memberCount']}',
                                                          )
                                                        : _t(
                                                            'contacts.startChat',
                                                          ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(
                                                      context,
                                                    ).textTheme.bodySmall,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (unread > 0 ||
                                        room['manualUnread'] == true) ...[
                                      const SizedBox(width: 6),
                                      _inboxBadge(
                                        unread,
                                        room['muted'] == true,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool get _hasMessageSearchFilters =>
      messageSearchController.text.trim().isNotEmpty ||
      searchSenderId != null ||
      searchDates != null;

  String? _searchSenderUsername() {
    final senderId = searchSenderId;
    if (senderId == null) return null;
    if (widget.api.user['id']?.toString() == senderId) {
      return widget.api.user['username']?.toString();
    }
    for (final member in mentionMembers) {
      if (member.userId?.toString() == senderId) {
        return member.username;
      }
    }
    if (active?['otherUserId']?.toString() == senderId) {
      return active?['otherUsername']?.toString();
    }
    for (final message in messages) {
      if (message['senderId']?.toString() == senderId) {
        return message['sender']?.toString();
      }
    }
    return null;
  }

  String _messageSearchQuery({int? before}) {
    String day(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
    final params = <String, String>{
      'limit': '40',
      'channelId': '$selectedChannelId',
      'tzOffset': '${-DateTime.now().timeZoneOffset.inMinutes}',
      if (messageSearchController.text.trim().isNotEmpty)
        'search': messageSearchController.text.trim(),
      if (_searchSenderUsername() case final sender? when sender.isNotEmpty)
        'sender': sender.replaceFirst(RegExp(r'^@'), ''),
      if (searchDates != null) 'from': day(searchDates!.start),
      if (searchDates != null) 'to': day(searchDates!.end),
      if (before != null) 'before': '$before',
    };
    return Uri(queryParameters: params).query;
  }

  void _scheduleMessageSearch() {
    searchDebounce?.cancel();
    final generation = ++searchGeneration;
    if (!searchingMessages || !_hasMessageSearchFilters) {
      _rebuild(() {
        searchLoading = false;
        serverSearchResults = null;
        searchHasMore = false;
        searchError = '';
      });
      return;
    }
    _rebuild(() {
      searchLoading = true;
      searchError = '';
      serverSearchResults = null;
      searchHasMore = false;
    });
    searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      final conversationId = active?['id'];
      if (conversationId == null) return;
      try {
        final data = objects(
          await widget.api.request(
            'GET',
            '/api/conversations/$conversationId/messages?'
                '${_messageSearchQuery()}',
          ),
        );
        if (!mounted ||
            generation != searchGeneration ||
            active?['id'] != conversationId ||
            !searchingMessages) {
          return;
        }
        _rebuild(() {
          serverSearchResults = data;
          searchHasMore = data.length >= 40;
          searchLoading = false;
        });
      } catch (error) {
        if (!mounted || generation != searchGeneration) return;
        _rebuild(() {
          searchLoading = false;
          searchError = '${_t('ui.couldNotLoadMoreResults')}: $error';
        });
      }
    });
  }

  Future<void> _loadMoreMessageSearch() async {
    final current = serverSearchResults;
    if (searchLoading ||
        !searchHasMore ||
        current == null ||
        current.isEmpty ||
        active == null) {
      return;
    }
    final before = (current.last['id'] as num?)?.toInt();
    if (before == null) return;
    final conversationId = active!['id'];
    final generation = searchGeneration;
    _rebuild(() => searchLoading = true);
    try {
      final older = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/$conversationId/messages?'
              '${_messageSearchQuery(before: before)}',
        ),
      );
      if (!mounted ||
          generation != searchGeneration ||
          active?['id'] != conversationId) {
        return;
      }
      final ids = current.map((message) => message['id']).toSet();
      _rebuild(() {
        serverSearchResults = [
          ...current,
          for (final message in older)
            if (!ids.contains(message['id'])) message,
        ];
        searchHasMore = older.length >= 40;
      });
    } catch (error) {
      if (mounted && generation == searchGeneration) {
        _rebuild(
          () => searchError = '${_t('ui.couldNotLoadMoreResults')}: $error',
        );
      }
    } finally {
      if (mounted && generation == searchGeneration) {
        _rebuild(() => searchLoading = false);
      }
    }
  }

  List<Json> _filteredMessages() {
    if (!searchingMessages) return messages;
    if (serverSearchResults != null && _hasMessageSearchFilters) {
      return serverSearchResults!;
    }
    final query = messageSearchController.text.trim().toLowerCase();
    return messages.where((message) {
      if (query.isNotEmpty &&
          !(message['text']?.toString() ?? '').toLowerCase().contains(query)) {
        return false;
      }
      if (searchSenderId != null &&
          message['senderId']?.toString() != searchSenderId) {
        return false;
      }
      final dates = searchDates;
      if (dates != null) {
        final created = DateTime.tryParse(
          message['createdAt']?.toString() ?? '',
        );
        if (created == null) return false;
        final date = DateTime(created.year, created.month, created.day);
        if (date.isBefore(dates.start) || date.isAfter(dates.end)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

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
      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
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
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        key: const ValueKey('conversation-search-sender'),
                        isExpanded: true,
                        value: searchSenderId,
                        style: TextStyle(
                          fontFamily: 'Be Vietnam Pro',
                          color: scheme.onSurface,
                          fontSize: 13,
                        ),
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
                          _rebuild(() => searchSenderId = value);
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
                      _rebuild(() => searchDates = selection);
                      _scheduleMessageSearch();
                    }
                  },
                  icon: const AppIcon(LucideIcons.calendarDays, size: 17),
                  label: Text(
                    searchDates == null
                        ? tr(context, 'chat.find.period')
                        : '${MaterialLocalizations.of(context).formatShortMonthDay(searchDates!.start)}'
                              ' – ${MaterialLocalizations.of(context).formatShortMonthDay(searchDates!.end)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (searchDates != null)
                IconButton(
                  tooltip: tr(context, 'chat.find.clearDates'),
                  onPressed: () {
                    _rebuild(() => searchDates = null);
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
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: SocoTokens.caption,
              ),
            ),
          ),
          if (searchLoading) const LinearProgressIndicator(minHeight: 2),
          if (searchError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                searchError,
                style: TextStyle(
                  color: scheme.error,
                  fontSize: SocoTokens.caption,
                ),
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
