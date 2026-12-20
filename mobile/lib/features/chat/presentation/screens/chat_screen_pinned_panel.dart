part of '../../../../chat_screen.dart';

/// Pinned messages bar above the timeline.
extension _ChatPinnedPanel on _ChatScreenState {
  Widget _pinnedPanel(double availableHeight) {
    final pins = _channelPins;
    if (pins.isEmpty) return const SizedBox.shrink();
    final visible = pinnedExpanded ? pins : pins.take(1).toList();
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = (availableHeight * .36).clamp(0.0, 223.0).toDouble();
    return Material(
      color: scheme.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          key: const ValueKey('conversation-pinned-panel'),
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            children: [
              if (pins.length > 1)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const ValueKey('conversation-pins-toggle'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () =>
                        _update(() => pinnedExpanded = !pinnedExpanded),
                    child: Text(
                      pinnedExpanded
                          ? tr(context, 'chat.pins.collapse')
                          : tr(
                              context,
                              'chat.pins.expand',
                            ).replaceFirst('{count}', '${pins.length}'),
                    ),
                  ),
                ),
              for (final pin in visible)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: scheme.surface,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      key: ValueKey(
                        'pinned-message-${object(pin['message'])['id']}',
                      ),
                      dense: true,
                      minTileHeight: 60,
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 10,
                        end: 4,
                      ),
                      leading: AppIcon(
                        LucideIcons.pin,
                        color: scheme.primary,
                        size: 19,
                      ),
                      title: Text(
                        object(pin['message'])['text']?.toString().isNotEmpty ==
                                true
                            ? object(pin['message'])['text'].toString()
                            : tr(context, 'chat.pins.attachment'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // Tapping a pin still jumps to the original message.
                      onTap: _pinJumpLoading
                          ? null
                          : () => _jumpToPinnedMessage(object(pin['message'])),
                      trailing: IconButton(
                        tooltip: tr(context, 'chat.pins.unpin'),
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(44),
                        ),
                        onPressed: pinBusy
                            ? null
                            : () => _toggleMessagePin(object(pin['message'])),
                        icon: const AppIcon(LucideIcons.x, size: 19),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
