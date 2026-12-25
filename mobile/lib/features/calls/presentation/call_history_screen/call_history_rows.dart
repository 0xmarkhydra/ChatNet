part of '../../../../call_history_screen.dart';

/// Scoped views and rows.
extension _CallHistoryRows on _CallHistoryScreenState {
  Widget _scopedView() {
    final scoped = calls
        .where(
          (call) =>
              (call['conversationId'] as num?)?.toInt() ==
              widget.conversationId,
        )
        .toList();
    final missed = scoped.where(_missed).length;
    final visible = filter == 'missed'
        ? scoped.where(_missed).toList()
        : scoped;
    visible.sort(
      (a, b) => (b['createdAt']?.toString() ?? '').compareTo(
        a['createdAt']?.toString() ?? '',
      ),
    );
    final name = widget.conversationTitle?.trim() ?? '';
    final start = widget.onStartCall;
    final video = widget.onStartVideoCall;
    return ColoredBox(
      key: const ValueKey('call-history-canvas'),
      color: context.sovo.bg,
      child: Column(
        children: [
          SkyAppBar(
            key: const ValueKey('call-history-scope-header'),
            title: tr(context, 'chat.callHistory'),
            subtitle: name.isEmpty
                ? ''
                : tr(
                    context,
                    'calls.history.inConversation',
                  ).replaceAll('{name}', name),
            backKey: const ValueKey('call-history-scope-back'),
            onBack: widget.onBack,
          ),
          if (scoped.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space4,
              ),
              child: SovoSegmented<String>(
                items: {
                  'all': tr(context, 'calls.history.filterAll'),
                  'missed': tr(
                    context,
                    'calls.history.filterMissed',
                  ).replaceAll('{count}', '$missed'),
                },
                value: filter,
                onChanged: (value) => _rebuild(() => filter = value),
                itemKey: (value) =>
                    ValueKey('call-history-scope-filter-$value'),
              ),
            ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(SocoTokens.space4),
                      children: [
                        if (error.isNotEmpty)
                          EmptyState(
                            icon: LucideIcons.phoneOff,
                            title: tr(context, 'callHistory.loadFailed'),
                            description: error,
                            action: FilledButton(
                              onPressed: _refresh,
                              child: Text(tr(context, 'common.retry')),
                            ),
                          )
                        else if (scoped.isEmpty)
                          _scopedEmpty(name)
                        else if (visible.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(SocoTokens.space6),
                            child: Text(
                              tr(context, 'callHistory.noMissed'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: context.sovo.text2),
                            ),
                          )
                        else
                          SovoCard(
                            child: Column(
                              children: [
                                for (final call in visible) _scopedRow(call),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          if (scoped.isNotEmpty && start != null)
            SovoBottomBar(
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('call-history-scope-voice'),
                      onPressed: start,
                      icon: const AppIcon(
                        LucideIcons.phone,
                        size: SocoTokens.iconSm,
                      ),
                      label: Text(tr(context, 'callHistory.voice')),
                    ),
                  ),
                  if (video != null) ...[
                    const SizedBox(width: SocoTokens.space2),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('call-history-scope-video'),
                        style: FilledButton.styleFrom(
                          backgroundColor: context.sovo.primarySoft,
                          foregroundColor: context.sovo.onPrimarySoft,
                        ),
                        onPressed: video,
                        icon: const AppIcon(
                          LucideIcons.video,
                          size: SocoTokens.iconSm,
                        ),
                        label: Text(tr(context, 'callHistory.video')),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _scopedRow(Json call) {
    final missed = _missed(call);
    final video = call['mediaType'] == 'video';
    final duration = _duration(call);
    return ListTile(
      key: ValueKey('call-history-row-${call['id']}'),
      minTileHeight: 64,
      onTap: () => _openDetails(call),
      leading: SovoIconTile(
        missed
            ? LucideIcons.phoneMissed
            : video
            ? LucideIcons.video
            : _outgoing(call)
            ? LucideIcons.phoneOutgoing
            : LucideIcons.phoneIncoming,
        color: missed
            ? const Color(0xFFBE123C)
            : video
            ? const Color(0xFF2563EB)
            : SovoHues.teal700,
      ),
      title: Text(
        tr(
          context,
          missed
              ? 'callHistory.missed'
              : video
              ? 'callHistory.video'
              : 'callHistory.voice',
        ),
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: missed ? _scheme.error : context.sovo.text,
        ),
      ),
      subtitle: missed || duration == '00:00' ? null : Text(duration),
      trailing: Text(
        displayTime(call['createdAt']),
        style: TextStyle(
          fontSize: SocoTokens.caption,
          color: context.sovo.text2,
        ),
      ),
    );
  }

  Widget _scopedEmpty(String name) => Column(
    key: const ValueKey('call-history-scope-empty'),
    children: [
      const SizedBox(height: SocoTokens.space8),
      Container(
        width: 72,
        height: 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.sovo.primarySoft,
          shape: BoxShape.circle,
        ),
        child: AppIcon(
          LucideIcons.phone,
          size: SocoTokens.iconLg,
          color: context.sovo.accent,
        ),
      ),
      const SizedBox(height: SocoTokens.space4),
      Text(
        tr(context, 'callHistory.empty'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: SocoTokens.page,
          fontWeight: FontWeight.w700,
          color: context.sovo.text,
        ),
      ),
      const SizedBox(height: SocoTokens.space2),
      Text(
        name.isEmpty
            ? tr(context, 'calls.history.emptyConversation')
            : tr(context, 'calls.history.emptyWith').replaceAll('{name}', name),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: SocoTokens.label, color: context.sovo.text2),
      ),
      if (widget.onStartCall case final start?) ...[
        const SizedBox(height: SocoTokens.space4),
        FilledButton.icon(
          key: const ValueKey('call-history-scope-call'),
          onPressed: start,
          icon: const AppIcon(LucideIcons.phone, size: SocoTokens.iconSm),
          label: Text(tr(context, 'calls.history.callNow')),
        ),
      ],
    ],
  );

  Widget _row(Json call) {
    final missed = _missed(call);
    final video = call['mediaType'] == 'video';
    final duration = _duration(call);
    return ListTile(
      key: ValueKey('call-history-row-${call['id']}'),
      minTileHeight: 68,
      contentPadding: const EdgeInsets.symmetric(horizontal: SocoTokens.space3),
      onTap: () => _openDetails(call),
      leading: UserAvatar(
        name: _callName(call),
        username: _room(call)?['otherUsername']?.toString(),
        group: call['isGroup'] == true,
        size: 44,
        circular: true,
        fetchProfileImage: !widget.api.isDemo,
      ),
      title: Text(
        _callName(call),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: missed ? _scheme.error : context.sovo.text,
        ),
      ),
      subtitle: Text(
        [
          tr(context, video ? 'callHistory.video' : 'callHistory.voice'),
          _status(call),
          if (duration != '00:00') duration,
          displayTime(call['createdAt']),
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: SocoTokens.caption,
          color: context.sovo.text2,
        ),
      ),
      trailing: AppIcon(
        video ? LucideIcons.video : LucideIcons.phone,
        size: SocoTokens.iconMd,
        color: context.sovo.accent,
      ),
    );
  }
}
