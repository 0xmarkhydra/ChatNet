part of '../../../../call_history_screen.dart';

/// Loading, labels and call details.
extension _CallHistoryDetails on _CallHistoryScreenState {
  Future<void> _refresh() async {
    try {
      // A room-list failure must not hide an otherwise available call history.
      ref.invalidate(callHistoryProvider);
      final history = await ref.read(callHistoryProvider.future);
      List<Json> rooms = conversations;
      try {
        rooms = objects(
          await widget.api.request('GET', '/api/conversations?limit=100'),
        );
      } catch (_) {
        // Entries remain available, even without matching room metadata.
      }
      if (!mounted) return;
      _rebuild(() {
        calls = history.map((call) => call.toJson()).toList();
        conversations = rooms;
        loading = false;
        error = '';
      });
    } catch (cause) {
      if (!mounted) return;
      _rebuild(() {
        loading = false;
        error = cause.toString();
      });
    }
  }

  Json? _room(Json call) {
    final id = call['conversationId'];
    for (final room in conversations) {
      if (room['id'] == id) return room;
    }
    return null;
  }

  bool _missed(Json call) =>
      call['createdBy'] != widget.api.user['id'] &&
      call['joined'] != true &&
      call['declined'] != true;

  bool _outgoing(Json call) => call['createdBy'] == widget.api.user['id'];

  String _status(Json call) {
    if (_missed(call)) return tr(context, 'callHistory.missed');
    if (call['declined'] == true) return tr(context, 'callHistory.declined');
    if (call['joined'] == true && call['startedAt'] != null) {
      return tr(
        context,
        _outgoing(call) ? 'callHistory.called' : 'callHistory.received',
      );
    }
    return tr(context, 'callHistory.notConnected');
  }

  String _duration(Json call) {
    if (call['joined'] != true || call['status'] != 'ended') return '00:00';
    final start = DateTime.tryParse(call['startedAt']?.toString() ?? '');
    final end = DateTime.tryParse(call['endedAt']?.toString() ?? '');
    if (start == null || end == null || end.isBefore(start)) return '00:00';
    final elapsed = end.difference(start);
    final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _callName(Json call) {
    final room = _room(call);
    if (room?['name'] case final name?) return name.toString();
    return tr(
      context,
      call['isGroup'] == true ? 'calls.detail.group' : 'callHistory.unknown',
    );
  }

  String _formatDate(Object? date) {
    final value = DateTime.tryParse(date?.toString() ?? '')?.toLocal();
    if (value == null) return date?.toString() ?? '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(value.day)}/${two(value.month)} '
        '${two(value.hour)}:${two(value.minute)}';
  }

  Future<void> _openDetails(Json call) async {
    final room = _room(call);
    final blocked =
        room?['blockedByMe'] == true || room?['blockedByOther'] == true;
    final missed = _missed(call);
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: const Color(0x8A0D1A36),
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final dark = theme.brightness == Brightness.dark;
        final colors = theme.colorScheme;
        final ink = dark ? colors.onSurface : socoNavy;
        final muted = dark ? colors.onSurfaceVariant : socoMuted;
        String t(String key) => tr(dialogContext, 'calls.detail.$key');
        Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: SocoTokens.caption, color: muted),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
        );
        Widget action(
          String key,
          String tooltip,
          IconData icon,
          VoidCallback? onPressed, {
          bool chat = false,
        }) => IconButton(
          key: ValueKey(key),
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: chat
                ? (dark ? colors.surfaceContainer : const Color(0xFFEDF1FF))
                : (dark ? colors.primary : const Color(0xFF2963F0)),
            foregroundColor: chat
                ? (dark ? colors.secondary : const Color(0xFF315FE8))
                : (dark ? colors.onPrimary : Colors.white),
            disabledBackgroundColor: dark
                ? colors.surfaceContainer
                : const Color(0xFFE7EBF3),
            disabledForegroundColor: dark ? colors.onSurfaceVariant : null,
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            maximumSize: const Size.square(44),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: AppIcon(icon, size: SocoTokens.iconSm),
        );
        void callAgain(bool video) {
          if (room == null || blocked) return;
          Navigator.pop(dialogContext);
          showCallSurface(
            context,
            api: widget.api,
            conversation: room,
            video: video,
          );
        }

        return Dialog(
          backgroundColor: dark ? colors.surface : Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            key: const ValueKey('call-details-dialog'),
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              key: const ValueKey('call-details-scroll'),
              padding: const EdgeInsets.fromLTRB(13, 12, 13, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('title'),
                          style: TextStyle(
                            fontSize: SocoTokens.subtitle,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('call-details-close'),
                        tooltip: t('close'),
                        onPressed: () => Navigator.pop(dialogContext),
                        style: IconButton.styleFrom(
                          backgroundColor: dark
                              ? colors.surfaceContainer
                              : const Color(0xFFF0F3FC),
                          foregroundColor: dark
                              ? colors.onSurfaceVariant
                              : const Color(0xFF455A7C),
                          fixedSize: const Size.square(44),
                          minimumSize: const Size.square(44),
                          maximumSize: const Size.square(44),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const AppIcon(LucideIcons.x, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  UserAvatar(
                    name: _callName(call),
                    username: room?['otherUsername']?.toString(),
                    group: call['isGroup'] == true,
                    size: 62,
                    fetchProfileImage: !widget.api.isDemo,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _callName(call),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: SocoTokens.subtitle,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${tr(context, call['mediaType'] == 'video' ? 'callHistory.video' : 'callHistory.voice')} · ${_status(call)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: missed
                          ? (dark ? colors.error : SovoTileColors.red)
                          : (dark ? colors.tertiary : SovoTileColors.teal),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('call-details-facts'),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: dark
                          ? colors.surfaceContainer
                          : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        detail(t('started'), _formatDate(call['createdAt'])),
                        detail(t('duration'), _duration(call)),
                        detail(
                          t('participants'),
                          t('joined').replaceFirst(
                            '{count}',
                            '${call['participantCount'] ?? 0}',
                          ),
                        ),
                        detail(
                          t('type'),
                          t(call['isGroup'] == true ? 'group' : 'direct'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 15),
                  if (room != null)
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        action(
                          'call-details-audio',
                          t('audio'),
                          LucideIcons.phone,
                          blocked ? null : () => callAgain(false),
                        ),
                        action(
                          'call-details-video',
                          t('video'),
                          LucideIcons.video,
                          blocked ? null : () => callAgain(true),
                        ),
                        action(
                          'call-details-chat',
                          t('chat'),
                          LucideIcons.messageCircle,
                          () {
                            Navigator.pop(dialogContext);
                            widget.onOpenConversation(room);
                          },
                          chat: true,
                        ),
                      ],
                    )
                  else
                    Text(
                      t('missingRoom'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: dark ? colors.onSurfaceVariant : socoMuted,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  ColorScheme get _scheme => Theme.of(context).colorScheme;

  Widget _stat(String count, String key, {Color? color}) => Expanded(
    child: SovoCard(
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space2,
        vertical: SocoTokens.space3,
      ),
      child: Column(
        children: [
          Text(
            count,
            maxLines: 1,
            style: TextStyle(
              fontSize: SocoTokens.page,
              fontWeight: FontWeight.w700,
              color: color ?? context.sovo.text,
            ),
          ),
          Text(
            tr(context, key),
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: context.sovo.text2,
            ),
          ),
        ],
      ),
    ),
  );
}
