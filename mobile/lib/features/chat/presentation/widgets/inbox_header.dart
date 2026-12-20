part of '../../../../home_shell.dart';

// Chat inbox header: title, quick actions, folder menu and the search pill.
extension _InboxHeader on HomeShellState {
  Widget _inboxHeader({VoidCallback? onRestorePicker}) {
    final searching = tab == SocoTab.chat && _mobileSearchOpen;
    return ColoredBox(
      color: mobileHeaderSurface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MobilePageHeader(
            title: tr(context, 'nav.chat'),
            search: searching ? _expandedHeaderSearch() : null,
            actions: [
              IconButton(
                style: MobilePageHeader.actionStyle,
                key: const ValueKey('header-explore'),
                tooltip: tr(context, 'nav.discover'),
                onPressed: () => _select(SocoTab.discover.index),
                icon: const AppIcon(
                  LucideIcons.compass,
                  size: 20,
                  color: socoBlue,
                ),
              ),
              IconButton(
                style: MobilePageHeader.actionStyle,
                key: const ValueKey('header-notifications'),
                tooltip: tr(context, 'home.notifications'),
                onPressed: _showNotifications,
                icon: ListenableBuilder(
                  listenable: notificationStore,
                  builder: (context, _) => Badge(
                    key: const ValueKey('header-notification-badge'),
                    isLabelVisible: notificationStore.unread > 0,
                    label: Text(
                      notificationStore.unread > 99
                          ? '99+'
                          : '${notificationStore.unread}',
                    ),
                    backgroundColor: socoBlue,
                    child: const SocoIcon(SocoIconType.bell, size: 20),
                  ),
                ),
              ),

              IconButton(
                key: const ValueKey('quick-create'),
                style: MobilePageHeader.actionStyle,
                tooltip: tr(context, 'chat.message'),
                onPressed: _createChat,
                icon: const AppIcon(
                  LucideIcons.squarePen,
                  size: 20,
                  color: socoBlue,
                ),
              ),
              MobileHeaderMenu(
                key: const ValueKey('mobile-chat-menu'),
                tooltip: tr(context, 'ui.moreOptions'),
                title: tr(context, 'folders.title'),
                onSelected: (action) {
                  switch (action) {
                    case 'folder-create':
                      _requestFolders(create: true);
                    case 'folders':
                      _requestFolders();
                    case 'restore-picker':
                      onRestorePicker?.call();
                  }
                },
                items: [
                  MobileHeaderMenuItem(
                    'folder-create',
                    tr(context, 'folders.create'),
                    LucideIcons.folderPlus,
                  ),
                  MobileHeaderMenuItem(
                    'folders',
                    tr(context, 'folders.manage'),
                    LucideIcons.folder,
                  ),
                  if (onRestorePicker != null)
                    MobileHeaderMenuItem(
                      'restore-picker',
                      tr(context, 'home.collapseAvatarRail'),
                      LucideIcons.arrowLeftRight,
                    ),
                ],
                triggerIcon: const AppIcon(
                  LucideIcons.ellipsis,
                  size: 20,
                  color: socoBlue,
                ),
              ),
            ],
          ),
          if (!searching)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: InkWell(
                key: const ValueKey('header-search-open'),
                borderRadius: BorderRadius.circular(22),
                onTap: _openMobileSearch,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      SocoIcon(SocoIconType.search, size: 19),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr(context, 'home.searchChats'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
