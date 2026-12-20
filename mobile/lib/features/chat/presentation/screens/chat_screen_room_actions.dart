part of '../../../../chat_screen.dart';

/// Long-press actions for one conversation in the inbox.
extension _ChatRoomActions on _ChatScreenState {
  Future<void> _roomActions(Json room) async {
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final hasUnread =
        room['manualUnread'] == true ||
        ((room['unreadCount'] as num?) ?? 0) > 0;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            ListTile(
              leading: ConversationAvatarView(
                room: room,
                size: 42,
                fetchProfileImage: !widget.api.isDemo,
              ),
              title: Text(
                room['name']?.toString() ??
                    tr(context, 'inbox.actions.fallbackName'),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const AppIcon(LucideIcons.messageCircle),
              title: Text(tr(context, 'inbox.actions.open')),
              onTap: () {
                Navigator.pop(sheetContext);
                _openRoom(room);
              },
            ),
            ListTile(
              enabled: !notificationBusy,
              leading: AppIcon(
                room['muted'] == true ? LucideIcons.bell : LucideIcons.bellOff,
              ),
              title: Text(
                tr(
                  context,
                  room['muted'] == true
                      ? 'inbox.actions.unmute'
                      : 'inbox.actions.mute',
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                if (room['muted'] == true) {
                  _toggleConversationNotifications(room);
                } else {
                  _chooseMuteDuration(room);
                }
              },
            ),
            ListTile(
              leading: AppIcon(
                hasUnread ? LucideIcons.mailOpen : LucideIcons.mail,
              ),
              title: Text(
                tr(
                  context,
                  hasUnread
                      ? 'inbox.actions.markRead'
                      : 'inbox.actions.markUnread',
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _setReadState(room, !hasUnread);
              },
            ),
            ListTile(
              enabled: !pinBusy,
              leading: AppIcon(pinned ? LucideIcons.pinOff : LucideIcons.pin),
              title: Text(
                tr(
                  context,
                  pinned ? 'inbox.actions.unpin' : 'inbox.actions.pin',
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _toggleConversationPin(room);
              },
            ),
            ListTile(
              leading: const AppIcon(LucideIcons.folderInput),
              title: Text(tr(context, 'inbox.actions.moveFolder')),
              onTap: () {
                Navigator.pop(sheetContext);
                _moveConversationToFolder(room);
              },
            ),
          ],
        ),
      ),
    );
  }
}
