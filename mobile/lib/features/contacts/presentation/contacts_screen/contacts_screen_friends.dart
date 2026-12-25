part of '../../../../contacts_screen.dart';

/// Discover and the friends list.
extension _ContactsFriends on _ContactsScreenState {
  Widget _buildDiscover() {
    if (loading) return const Center(child: CircularProgressIndicator());
    final searching = widget.query.trim().isNotEmpty;
    final asyncSearch = ref.watch(contactSearchProvider);
    if (searching && asyncSearch.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (searching && asyncSearch.hasError) {
      return EmptyState(
        icon: LucideIcons.cloudOff,
        title: _t('ui.couldNotFindFriends'),
        description: asyncSearch.error.toString(),
        action: FilledButton(
          onPressed: () =>
              ref.read(contactSearchProvider.notifier).search(widget.query),
          child: Text(_t('ui.retry')),
        ),
      );
    }
    final list = searching
        ? (asyncSearch.value ?? const [])
              .map((person) => person.toJson())
              .toList()
        : suggestions;
    final filtered = list.where((person) {
      final id = (person['id'] as num?)?.toInt();
      if (id == null || id == widget.api.user['id']) return false;
      return widget.query.trim().isNotEmpty || _relationship(id) == 'none';
    }).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          _section(
            widget.query.trim().isEmpty
                ? _t('explore.familiar')
                : _t('ui.searchResults'),
            filtered.isEmpty
                ? [
                    Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        _t('ui.noNewSuggestions'),
                        style: TextStyle(color: context.sovo.text2),
                      ),
                    ),
                  ]
                : filtered.take(4).map((person) {
                    final relation = _relationship(
                      (person['id'] as num).toInt(),
                    );
                    return _PersonRow(
                      person: person,
                      fetchProfileImage: !widget.api.isDemo,
                      onProfile: () => _openPersonProfile(person),
                      busy: busyId == person['id'],
                      label: switch (relation) {
                        'accepted' => _t('friend.message'),
                        'incoming' => _t('noti.accept'),
                        'outgoing' => _t('ui.sent'),
                        _ => _t('map.addFriend'),
                      },
                      onTap: () => relation == 'accepted'
                          ? _message(person)
                          : _act(person),
                    );
                  }).toList(),
          ),
          Padding(
            key: const ValueKey('contacts-discovery-stats'),
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
            child: Row(
              children: [
                _contactStat(
                  count: '${friends.length}',
                  label: _t('settings.friendsOnly'),
                  icon: LucideIcons.users,
                  onTap: () => _selectContactTab(0),
                ),
                _contactStat(
                  count:
                      '${requests.where((r) => r['direction'] == 'incoming').length}',
                  label: _t('ui.receivedRequests'),
                  icon: LucideIcons.userPlus,
                  onTap: () => _selectContactTab(2),
                ),
                _contactStat(
                  count: '${filtered.length}',
                  label: _t('ui.suggestions'),
                  icon: LucideIcons.sparkles,
                  onTap: () => _selectContactTab(0),
                ),
              ],
            ),
          ),
          _section(_t('ui.friendRequests'), [
            if (requests.where((r) => r['direction'] == 'incoming').isEmpty)
              Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  _t('ui.youHaveNoNewRequests'),
                  style: TextStyle(color: context.sovo.text2),
                ),
              ),
            for (final person
                in requests.where((r) => r['direction'] == 'incoming').take(3))
              _PersonRow(
                person: person,
                onProfile: () => _openPersonProfile(person),
                fetchProfileImage: !widget.api.isDemo,
                label: _t('noti.accept'),
                busy: busyId == person['id'],
                onTap: () => _act(person),
                secondaryLabel: _t('noti.decline'),
                onSecondary: () => _act(person, decline: true),
              ),
            ListTile(
              key: const ValueKey('discover-open-invitations'),
              title: Text(_t('ui.seeAllRequests')),
              trailing: const AppIcon(LucideIcons.chevronRight),
              onTap: () => _selectContactTab(2),
            ),
          ]),
          _section(_t('ui.findMoreFriends'), [
            ListTile(
              dense: true,
              leading: AppIcon(LucideIcons.compass, color: context.sovo.accent),
              title: Text(_t('explore.title')),
              subtitle: Text(_t('ui.findFriendsInYourContacts')),
              trailing: const AppIcon(LucideIcons.arrowRight, size: 17),
              onTap: () => _selectContactTab(0),
            ),
          ]),
          _connectionQrPanel(),
          _section(_t('settings.privacy'), [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                _t('ui.youControlWhoCanConnectWith'),
                style: TextStyle(color: context.sovo.text2, fontSize: 12),
              ),
            ),
            if (widget.onOpenSettings != null)
              ListTile(
                dense: true,
                key: const ValueKey('discover-privacy-settings'),
                leading: AppIcon(
                  LucideIcons.shield,
                  color: context.sovo.accent,
                ),
                title: Text(_t('ui.privacyControls')),
                trailing: const AppIcon(LucideIcons.chevronRight),
                onTap: widget.onOpenSettings,
              ),
            ListTile(
              dense: true,
              leading: AppIcon(
                LucideIcons.userPlus,
                color: context.sovo.accent,
              ),
              title: Text(_t('ui.manageRequests')),
              trailing: const AppIcon(LucideIcons.chevronRight),
              onTap: () => _selectContactTab(2),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _buildFriends(BuildContext context) {
    final filtered = filterFriends(
      friends,
      query: widget.query,
      filter: friendFilter,
    );

    if (MediaQuery.sizeOf(context).width <= 760) {
      return MobileReverseScrollRegion(
        onReverseScroll: widget.onMobileReverseScroll,
        child: _buildCompactFriends(filtered),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? SocoDarkColors.canvas : socoCanvas,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('contacts-friends-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('friends-add-button'),
                onPressed: () => _selectContactTab(2),
                style: FilledButton.styleFrom(
                  backgroundColor: context.sovo.accent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const AppIcon(LucideIcons.userPlus, size: 14),
                label: Text(
                  _t('ui.addFriend'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: context.sovo.line),
                borderRadius: BorderRadius.circular(17),
                boxShadow: const [
                  BoxShadow(
                    color: SovoHues.shadowSoftA08,
                    blurRadius: 25,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(9, 1, 9, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _t('ui.allFriends'),
                                style: TextStyle(
                                  fontSize: 18,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700,
                                  color: context.sovo.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _t(
                            'explore.personCount',
                          ).replaceFirst('{n}', '${friends.length}'),
                          style: TextStyle(
                            color: context.sovo.text2,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: _t('ui.refreshContacts'),
                          onPressed: loading ? null : _load,
                          constraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 44,
                          ),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            backgroundColor: context.sovo.primarySoft,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          icon: loading
                              ? const SizedBox.square(
                                  dimension: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : AppIcon(
                                  LucideIcons.refreshCw,
                                  color: context.sovo.accent,
                                  size: 17,
                                ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(7, 2, 7, 6),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final entry in [
                          (FriendListFilter.all, 'A – Z'),
                          (FriendListFilter.online, _t('ui.online')),
                          (FriendListFilter.favorites, _t('ui.favorite')),
                        ])
                          TextButton(
                            onPressed: () {
                              if (friendFilter == entry.$1) return;
                              widget.onSearchScopeChanged?.call();
                              _rebuild(() => friendFilter = entry.$1);
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: friendFilter == entry.$1
                                  ? context.sovo.accent
                                  : context.sovo.text2,
                              minimumSize: const Size(44, 44),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.standard,
                              backgroundColor: friendFilter == entry.$1
                                  ? context.sovo.primarySoft
                                  : Colors.transparent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              entry.$2,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: friendFilter == entry.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (error.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.fromLTRB(7, 5, 7, 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.errorContainer,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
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
                  if (filtered.isEmpty && error.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 23,
                        horizontal: 15,
                      ),
                      child: Center(
                        child: Text(
                          loading
                              ? _t('ui.loadingFriends')
                              : friends.isEmpty
                              ? _t('ui.noFriendsYetTapAddFriend')
                              : _t('ui.noMatchingFriends'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.sovo.text2,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    )
                  else
                    for (final person in filtered)
                      InkWell(
                        key: ValueKey('friend-row-${person['id']}'),
                        onTap: () => _showFriendProfile(person),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Row(
                            children: [
                              UserAvatar(
                                name:
                                    person['displayName']?.toString() ??
                                    person['username']?.toString() ??
                                    '',
                                username: person['username']?.toString(),
                                size: 42,
                                online: person['online'] == true,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (person['nickname']
                                                      ?.toString()
                                                      .isNotEmpty ==
                                                  true
                                              ? person['nickname'].toString()
                                              : person['displayName']
                                                    ?.toString()) ??
                                          person['username']?.toString() ??
                                          '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: context.sovo.text,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        friendPresenceLabel(
                                          person,
                                          DateTime.now(),
                                          (key) => tr(context, key),
                                        ),
                                        if (person['favorite'] == true)
                                          _t('ui.favorite'),
                                        if (person['blockedByOther'] == true)
                                          _t('friend.blockedByOther')
                                        else if (person['blockedByMe'] == true)
                                          _t('ui.blocked'),
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: context.sovo.text2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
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

  String _friendName(Json person) =>
      (person['nickname']?.toString().isNotEmpty == true
          ? person['nickname'].toString()
          : person['displayName']?.toString()) ??
      person['username']?.toString() ??
      '';
}
