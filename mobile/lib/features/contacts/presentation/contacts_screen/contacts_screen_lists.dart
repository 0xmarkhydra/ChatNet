part of '../../../../contacts_screen.dart';

/// Compact friends, groups and list sections.
extension _ContactsLists on _ContactsScreenState {
  Widget _buildCompactFriends(List<Json> filtered) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
    final panel = dark ? SocoDarkColors.surface : Colors.white;
    final line = dark ? SocoDarkColors.line : context.sovo.line;
    final ink = dark ? SocoDarkColors.ink : context.sovo.text;
    final actionInk = dark ? SocoDarkColors.ink : context.sovo.text;
    final actionAccent = dark ? SocoDarkColors.accentText : context.sovo.accent;
    final actionSoft = dark ? SocoDarkColors.surfaceSoft : socoSoftBlue;
    final online = dark ? SocoDarkColors.emeraldText : SovoHues.green600;
    final offline = dark ? SocoDarkColors.muted : context.sovo.text2;
    Widget action(
      Key key,
      IconData icon,
      bool soft,
      VoidCallback onTap,
      String label,
    ) => Tooltip(
      message: label,
      child: Semantics(
        button: true,
        child: SizedBox.square(
          dimension: 44,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: key,
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: Ink(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: soft ? actionSoft : panel,
                    border: soft ? null : Border.all(color: line),
                  ),
                  child: AppIcon(
                    icon,
                    size: 18,
                    color: soft ? actionAccent : actionInk,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return ColoredBox(
      key: const ValueKey('contacts-compact-friends-surface'),
      color: canvas,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('contacts-friends-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        error,
                        style: TextStyle(
                          color: dark
                              ? SocoDarkColors.reactionLike
                              : Theme.of(context).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: loading ? null : _load,
                      child: Text(_t('ui.retry')),
                    ),
                  ],
                ),
              ),
            if (friendFilter != FriendListFilter.all)
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  label: Text(tr(context, 'contacts.onlineFilterOn')),
                  onPressed: () =>
                      _rebuild(() => friendFilter = FriendListFilter.all),
                ),
              ),
            if (filtered.isEmpty && error.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    loading
                        ? _t('ui.loadingFriends')
                        : friends.isEmpty
                        ? _t('ui.noFriendsYetTapTheAdd')
                        : _t('ui.noMatchingFriends'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: dark ? SocoDarkColors.muted : context.sovo.text2,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            for (final person in filtered)
              Padding(
                padding: EdgeInsets.zero,
                child: InkWell(
                  key: ValueKey('friend-row-${person['id']}'),
                  onTap: () => _showFriendProfile(person),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 64),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        UserAvatar(
                          name:
                              person['displayName']?.toString() ??
                              person['username']?.toString() ??
                              '',
                          username: person['username']?.toString(),
                          size: 48,
                          online: person['online'] == true,
                          fetchProfileImage: !widget.api.isDemo,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (person['nickname']?.toString().isNotEmpty ==
                                            true
                                        ? person['nickname'].toString()
                                        : person['displayName']?.toString()) ??
                                    person['username']?.toString() ??
                                    '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: ink,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                person['blockedByOther'] == true
                                    ? _t('friend.blockedByOther')
                                    : person['blockedByMe'] == true
                                    ? _t('ui.blocked')
                                    : friendPresenceLabel(
                                        person,
                                        DateTime.now(),
                                        (key) => tr(context, key),
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: person['online'] == true
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: person['online'] == true
                                      ? online
                                      : offline,
                                ),
                              ),
                            ],
                          ),
                        ),
                        action(
                          ValueKey('friend-chat-${person['id']}'),
                          LucideIcons.messageCircle,
                          true,
                          () => _message(person),
                          tr(
                            context,
                            'contacts.messageFriend',
                          ).replaceAll('{name}', _friendName(person)),
                        ),
                        action(
                          ValueKey('friend-call-${person['id']}'),
                          LucideIcons.phone,
                          false,
                          () => _show(_t('settings.soon')),
                          tr(
                            context,
                            'contacts.callFriend',
                          ).replaceAll('{name}', _friendName(person)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroups() {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final query = widget.query.trim().toLowerCase();
    bool matches(Json room) =>
        query.isEmpty ||
        (room['name']?.toString() ?? '').toLowerCase().contains(query);
    final matchingGroups = groups.where(matches).toList();
    final matchingContacts = otherContacts.where(matches).toList();

    Widget row(Json room, {required bool group}) => ListTile(
      key: ValueKey("contacts-group-directory-row-${room['id']}"),
      dense: true,
      minTileHeight: 52,
      minVerticalPadding: 2,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      leading: ConversationAvatarView(
        room: room,
        size: 40,
        fetchProfileImage: !widget.api.isDemo,
      ),
      title: Text(
        room['name']?.toString() ??
            (group ? _t('callHistory.group') : _t('ui.contact')),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        group
            ? _t(
                'feedx.members',
              ).replaceFirst('{n}', '${room['memberCount'] ?? 0}')
            : room['online'] == true
            ? _t('newChat.online')
            : _t('ui.privateChat2'),
        style: TextStyle(
          color: dark ? colors.onSurfaceVariant : context.sovo.text2,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final video in [false, true])
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: IconButton(
                key: ValueKey(
                  'contact-group-call-${room['id']}-${video ? 'video' : 'audio'}',
                ),
                tooltip: video ? _t('callHistory.video') : _t('friend.call'),
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
                style: IconButton.styleFrom(
                  backgroundColor: dark
                      ? colors.surfaceContainer
                      : context.sovo.primarySoft,
                  foregroundColor: dark
                      ? colors.secondary
                      : context.sovo.accent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                onPressed:
                    room['blockedByMe'] == true ||
                        room['blockedByOther'] == true
                    ? null
                    : () => showCallSurface(
                        context,
                        api: widget.api,
                        conversation: room,
                        video: video,
                      ),
                icon: AppIcon(
                  video ? LucideIcons.video : LucideIcons.phone,
                  size: 19,
                ),
              ),
            ),
        ],
      ),
      onTap: () => widget.onOpenConversation(room),
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const ValueKey('contacts-groups-screen'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 28),
        children: [
          if (groupLoading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (groupError.isNotEmpty) ...[
            Text(
              groupError,
              style: TextStyle(
                color: dark
                    ? colors.error
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            TextButton.icon(
              onPressed: _loadGroups,
              icon: const AppIcon(LucideIcons.refreshCw),
              label: Text(tr(context, 'ui.retry')),
            ),
          ],
          const SizedBox(height: 12),
          if (matchingGroups.isNotEmpty)
            _section(
              _t(
                'ui.yourGroups',
              ).replaceFirst('{n}', '${matchingGroups.length}'),
              [for (final room in matchingGroups) row(room, group: true)],
              oled: dark,
              surfaceKey: const ValueKey('contacts-group-directory-panel'),
            ),
          if (matchingContacts.isNotEmpty)
            _section(
              _t(
                'ui.otherContacts',
              ).replaceFirst('{n}', '${matchingContacts.length}'),
              [for (final room in matchingContacts) row(room, group: false)],
              oled: dark,
            ),
          if (!groupLoading &&
              groupError.isEmpty &&
              matchingGroups.isEmpty &&
              matchingContacts.isEmpty)
            EmptyState(
              icon: LucideIcons.users,
              title: query.isEmpty
                  ? _t('ui.noGroupsOrOtherContactsYet')
                  : _t('callHistory.noMatch'),
              description: query.isEmpty
                  ? _t('ui.groupChatsAndOtherContactsShow')
                  : _t('ui.tryAnotherKeyword'),
            ),
        ],
      ),
    );
  }

  Widget _section(
    String title,
    List<Widget> children, {
    Key? surfaceKey,
    bool oled = false,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Container(
          key: surfaceKey,
          margin: const EdgeInsets.fromLTRB(11, 0, 11, 14),
          decoration: BoxDecoration(
            color: oled ? SocoDarkColors.surface : Colors.white,
            border: Border.all(
              color: oled ? SocoDarkColors.line : context.sovo.line,
            ),
            borderRadius: BorderRadius.circular(19),
            boxShadow: oled
                ? null
                : const [
                    BoxShadow(
                      color: SovoHues.shadowCardA0D,
                      blurRadius: 24,
                      offset: Offset(0, 7),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(17, 15, 17, 11),
                child: Text(
                  title,
                  style: TextStyle(
                    color: oled ? SocoDarkColors.ink : context.sovo.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ...children.map(
                (child) =>
                    Material(type: MaterialType.transparency, child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
