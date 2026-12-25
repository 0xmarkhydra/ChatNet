part of '../../../../contacts_screen.dart';

/// Header, invitations, connection QR and contact stats.
extension _ContactsInvites on _ContactsScreenState {
  Widget _compactContactsHeader(List<String> tabs, int incomingCount) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvas = dark ? SocoDarkColors.canvas : socoCanvas;
    final panel = dark ? SocoDarkColors.surface : Colors.white;
    final primary = contactTab == 0 || contactTab == 2;
    final tall = MobilePageHeader.fitsTabScene(context);

    final collapsed = contactTab == 0 && widget.mobileChromeHidden;
    Widget slidingControls(Widget child) => ClipRect(
      clipper: SkySlotClipper(skyTopInset(context)),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: collapsed ? 0.0 : 1.0),
        builder: (context, value, child) => Align(
          alignment: Alignment.bottomCenter,
          heightFactor: value,
          child: Opacity(opacity: value, child: child),
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 540),
        curve: Curves.easeInOutCubic,
        child: IgnorePointer(
          ignoring: collapsed,
          child: ExcludeSemantics(excluding: collapsed, child: child),
        ),
      ),
    );

    final sections = PopupMenuButton<int>(
      tooltip: tr(context, 'ui.add'),
      offset: const Offset(0, 46),
      color: panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: _selectContactTab,
      itemBuilder: (_) => [
        for (final index in const [1, 3, 4, 5])
          PopupMenuItem<int>(value: index, child: Text(tabs[index])),
      ],
      child: SizedBox.square(
        dimension: SocoTokens.touch,
        child: Center(
          child: Container(
            width: SocoTokens.controlMd,
            height: SocoTokens.controlMd,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: SkyColors.glass,
              shape: BoxShape.circle,
              border: Border.all(color: SkyColors.glassLine),
            ),
            child: AppIcon(
              LucideIcons.layoutGrid,
              size: 22,
              color: SkyColors.ink,
            ),
          ),
        ),
      ),
    );
    if (!primary && widget.headerSearch == null) {
      return SkyAppBar(
        key: const ValueKey('contacts-compact-header'),
        title: tabs[contactTab],
        onBack: () => _selectContactTab(0),
        actions: [
          sections,
          IconButton(
            key: const ValueKey('contacts-add-friend'),
            tooltip: tr(context, 'contacts.addFriend'),
            onPressed: widget.onAddFriend,
            icon: const AppIcon(LucideIcons.userPlus, size: 22),
          ),
        ],
      );
    }
    return ColoredBox(
      key: const ValueKey('contacts-compact-header'),
      color: canvas,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            slidingControls(
              MobilePageHeader(
                scene: primary ? SkyScene.contacts : null,
                sceneHeight: tall ? MobilePageHeader.tabScene : 132,
                body: FriendsSky(
                  friends: friends,
                  showPeople: tall,
                  fetchProfileImage: !widget.api.isDemo,
                  onOpen: _showFriendProfile,
                ),
                expandedSearch: widget.headerSearch,
                title: primary
                    ? tr(context, 'nav.contactsTab')
                    : tabs[contactTab],
                leading: primary
                    ? null
                    : IconButton(
                        tooltip: tr(context, 'ui.back'),
                        onPressed: () => _selectContactTab(0),
                        icon: const AppIcon(LucideIcons.arrowLeft),
                      ),
                actions: [
                  if (primary)
                    IconButton(
                      tooltip: tr(context, 'contacts.scanQr'),
                      onPressed: widget.onScanQr,
                      icon: const AppIcon(LucideIcons.qrCode, size: 22),
                    ),
                  sections,
                  IconButton(
                    key: const ValueKey('contacts-add-friend'),
                    tooltip: tr(context, 'contacts.addFriend'),
                    style: primary
                        ? skyButtonStyle(solid: true)
                        : MobilePageHeader.actionStyle(context, primary: true),
                    onPressed: widget.onAddFriend,
                    icon: const AppIcon(LucideIcons.userPlus, size: 22),
                  ),
                ],
                search: primary
                    ? MobileHeaderSearchPrompt(
                        key: const ValueKey('contacts-search-open'),
                        label: tr(context, 'contacts.searchFriends'),
                        onTap: widget.onSearchRequested,
                      )
                    : null,
              ),
            ),
            if (primary)
              MobileSubtabBar(
                key: const ValueKey('contacts-fixed-tabs'),
                labels: [
                  friends.isEmpty ? tabs[0] : '${tabs[0]} ${friends.length}',
                  tabs[2],
                ],
                tabKeys: const [
                  ValueKey('contacts-tab-0'),
                  ValueKey('contacts-tab-2'),
                ],
                selectedIndex: contactTab == 0 ? 0 : 1,
                onSelected: (i) => _selectContactTab(i == 0 ? 0 : 2),
                badges: {
                  if (incomingCount > 0)
                    1: Badge(
                      key: const ValueKey('contacts-invitation-count'),
                      backgroundColor: context.sovo.badge,
                      textColor: Colors.white,
                      label: Text(
                        incomingCount > 99 ? '99+' : '$incomingCount',
                      ),
                    ),
                },
              ),
          ],
        ),
      ),
    );
  }

  bool get _invitesOled => Theme.of(context).brightness == Brightness.dark;

  Color _inviteTone(Color light, Color oled) => _invitesOled ? oled : light;

  Widget _buildInvites() {
    final incoming = requests
        .where(
          (item) => item['direction'] == 'incoming' && _matchesPerson(item),
        )
        .toList();
    final outgoing = requests
        .where(
          (item) => item['direction'] == 'outgoing' && _matchesPerson(item),
        )
        .toList();
    return RefreshIndicator(
      onRefresh: _loadInvitations,
      child: ListView(
        key: const ValueKey('friend-invitation-screen'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: _inviteTone(
                      context.sovo.surface2,
                      SocoDarkColors.surfaceSoft,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      for (final entry in [
                        ('incoming', _t('ui.received'), incoming.length),
                        ('sent', _t('ui.sent'), outgoing.length),
                        ('qr', _t('qr.title'), 0),
                      ])
                        Expanded(
                          child: InkWell(
                            key: ValueKey('invitation-${entry.$1}'),
                            onTap: () => _selectInvitationTab(entry.$1),
                            borderRadius: BorderRadius.circular(10),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: invitationTab == entry.$1
                                    ? _inviteTone(
                                        Colors.white,
                                        SocoDarkColors.surface,
                                      )
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: invitationTab == entry.$1
                                    ? const [
                                        BoxShadow(
                                          color: SovoHues.shadowNavyA16,
                                          blurRadius: 5,
                                          offset: Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Text(
                                entry.$3 > 0
                                    ? '${entry.$2} (${entry.$3})'
                                    : entry.$2,
                                maxLines: 1,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: invitationTab == entry.$1
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: invitationTab == entry.$1
                                      ? _inviteTone(
                                          context.sovo.accent,
                                          SocoDarkColors.accentText,
                                        )
                                      : _inviteTone(
                                          context.sovo.text2,
                                          SocoDarkColors.muted,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (invitationTab == 'qr') ...[
            const SizedBox(height: 12),
            _connectionQrPanel(),
          ] else if (_inviteStatus == _InviteStatus.failed)
            ContactInvitationLoadFailure(onRetry: _loadInvitations)
          else if (_inviteStatus != _InviteStatus.ready)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: CircularProgressIndicator(
                  key: ValueKey('invitations-loading'),
                ),
              ),
            )
          else
            _inviteList(
              hint: invitationTab == 'incoming'
                  ? _t('ui.requestsAreNeverAcceptedAutomatically')
                  : _t('ui.requestsWaitingForAReply'),
              emptyIcon: invitationTab == 'incoming'
                  ? LucideIcons.mail
                  : LucideIcons.hourglass,
              emptyText: invitationTab == 'incoming'
                  ? _t('ui.noFriendRequestsYet')
                  : _t('ui.youHaveNoPendingRequests'),
              rows: [
                for (final person
                    in invitationTab == 'incoming' ? incoming : outgoing)
                  _PersonRow(
                    person: person,
                    fetchProfileImage: !widget.api.isDemo,
                    busy: busyId == person['id'],
                    label: invitationTab == 'incoming'
                        ? _t('noti.accept')
                        : _t('explore.friendCancel'),
                    onTap: () => _act(person),
                    secondaryLabel: invitationTab == 'incoming'
                        ? _t('noti.decline')
                        : null,
                    onSecondary: invitationTab == 'incoming'
                        ? () => _act(person, decline: true)
                        : null,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _inviteList({
    required String hint,
    required IconData emptyIcon,
    required String emptyText,
    required List<Widget> rows,
  }) => Container(
    key: const ValueKey('contacts-invitation-panel'),
    margin: const EdgeInsets.fromLTRB(2, 6, 2, 0),
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: BoxDecoration(
      color: _inviteTone(Colors.white, SocoDarkColors.surface),
      border: Border.all(
        color: _inviteTone(context.sovo.line, SocoDarkColors.line),
      ),
      borderRadius: BorderRadius.circular(19),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Text(
            hint,
            style: TextStyle(
              color: _inviteTone(context.sovo.text2, SocoDarkColors.muted),
              fontSize: 12,
            ),
          ),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Column(
                children: [
                  AppIcon(emptyIcon, size: 44, color: context.sovo.text3),
                  const SizedBox(height: 10),
                  Text(
                    emptyText,
                    style: TextStyle(
                      color: _inviteTone(
                        context.sovo.text2,
                        SocoDarkColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          ...rows,
      ],
    ),
  );

  Widget _connectionQrPanel() {
    final mutedInk = _inviteTone(context.sovo.text2, SocoDarkColors.muted);
    final accent = _inviteTone(context.sovo.accent, SocoDarkColors.accentText);
    final username = widget.api.user['username']?.toString() ?? '';
    final url = username.isEmpty
        ? ''
        : '${Api.siteUrl}/?connect=${Uri.encodeQueryComponent(username)}';
    return _section(
      _t('ui.myQrCode'),
      [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            _t('ui.shareYourQrCodeSoFriends'),
            style: TextStyle(fontSize: 12, color: mutedInk),
          ),
        ),
        Center(
          child: Container(
            key: const ValueKey('contacts-own-qr-mat'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _inviteTone(
                context.sovo.surface2,
                url.isEmpty ? SocoDarkColors.surfaceSoft : Colors.white,
              ),
              borderRadius: BorderRadius.circular(15),
            ),
            child: url.isEmpty
                ? Text(_t('ui.noFriendLinkYet'))
                : QrImageView(
                    key: const ValueKey('contacts-own-qr'),
                    data: url,
                    size: 180,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    backgroundColor: Colors.white,
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Center(
            child: Text(
              _t('ui.yourFriendQrCode'),
              style: TextStyle(fontSize: 12, color: mutedInk),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('contacts-copy-qr-link'),
                  onPressed: url.isEmpty
                      ? null
                      : () async {
                          try {
                            await Clipboard.setData(ClipboardData(text: url));
                            _show(_t('ui.friendLinkCopied'));
                          } catch (_) {
                            _show(_t('ui.couldNotCopyTheLink'));
                          }
                        },
                  icon: const AppIcon(LucideIcons.copy, size: 16),
                  label: Text(
                    _t('qr.copyLink'),
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('invitations-scan-qr'),
                  onPressed: widget.onScanQr,
                  icon: const AppIcon(LucideIcons.scanLine, size: 17),
                  label: Text(
                    tr(context, 'contacts.scanQr'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Row(
            children: [
              AppIcon(LucideIcons.shield, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _t('ui.connectSafelyYouDecideWhoCan'),
                  style: TextStyle(fontSize: 12, color: mutedInk),
                ),
              ),
            ],
          ),
        ),
      ],
      surfaceKey: const ValueKey('contacts-own-qr-section'),
      oled: _invitesOled,
    );
  }

  void _openPersonProfile(Json person) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => FeedVisitorProfile(
        api: widget.api,
        username: person['username']?.toString() ?? '',
        onOpenConversation: widget.onOpenConversation,
      ),
    ),
  );

  Widget _contactStat({
    required String count,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) => Expanded(
    child: Card(
      color: Colors.white,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
          child: Column(
            children: [
              AppIcon(icon, color: context.sovo.accent, size: 22),
              const SizedBox(height: 5),
              Text(
                count,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.sovo.text,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(fontSize: 12, color: context.sovo.text2),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
