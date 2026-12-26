import 'package:flutter/material.dart';

import 'api.dart';
import 'localization.dart';
import 'core/utils/locale_number.dart';
import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/widgets/sovo_card.dart';
import 'features/chat/data/chat_records.dart';
import 'media_viewer.dart';
import 'widgets.dart';
import 'core/theme/sovo_hues.dart';

Future<void> showSharedContent(
  BuildContext context,
  Api api,
  Json conversation, {
  int channelId = 0,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => _SharedContentScreen(
        api: api,
        conversation: conversation,
        channelId: channelId,
      ),
    ),
  );
}

class _SharedContentScreen extends StatefulWidget {
  const _SharedContentScreen({
    required this.api,
    required this.conversation,
    required this.channelId,
  });

  final Api api;
  final Json conversation;
  final int channelId;

  @override
  State<_SharedContentScreen> createState() => _SharedContentScreenState();
}

class _SharedContentScreenState extends State<_SharedContentScreen>
    with SingleTickerProviderStateMixin {
  static const _tabs = ['media', 'files', 'links', 'audio'];
  late final controller = TabController(length: _tabs.length, vsync: this);

  String _requestKind(String tab) => tab == 'audio' ? 'files' : tab;
  final values = <String, List<Json>>{};
  final nextBefore = <String, int>{};
  final loading = <String>{};
  final errors = <String, String>{};
  bool _searchOpen = false;
  String _query = '';

  bool _matches(Iterable<Object?> fields) =>
      _query.isEmpty ||
      fields.any(
        (field) => field?.toString().toLowerCase().contains(_query) == true,
      );

  Widget _searchEmpty({Widget? footer}) => KeyedSubtree(
    key: const ValueKey('chat-shared-search-no-matches'),
    child: _scrollableState(
      icon: LucideIcons.search,
      title: tr(context, 'chat.sharedSearch.empty'),
      description: '',
      footer: footer,
    ),
  );

  @override
  void initState() {
    super.initState();
    _load('media');
    _loadStats();
    controller.addListener(() {
      if (!controller.indexIsChanging) {
        _load(_requestKind(_tabs[controller.index]));
      }
    });
  }

  Json? _stats;

  Future<void> _loadStats() async {
    try {
      final data = await ChatRecords(
        widget.api,
      ).sharedStats(widget.conversation['id'], widget.channelId);
      if (mounted) setState(() => _stats = data);
    } catch (_) {
      // The totals are extra; the lists below load on their own.
    }
  }

  /// Totals of the open tab, or null while they are unknown or zero.
  String? _statsLine(String tab) {
    final row = _stats?['byKind'];
    final value = row is Map ? row[tab] : null;
    if (value is! Map || value['count'] is! num || value['count'] == 0) {
      return null;
    }
    final bytes = (value['bytes'] as num? ?? 0).toDouble();
    final size = bytes >= 1 << 30
        ? '${localeDecimal(context, bytes / (1 << 30))} GB'
        : bytes >= 1 << 20
        ? '${localeDecimal(context, bytes / (1 << 20))} MB'
        : '${(bytes / 1024).ceil()} KB';
    final count = tr(
      context,
      'chatx.itemCount',
    ).replaceAll('{n}', '${value['count']}');
    return bytes > 0 ? '$count · $size' : count;
  }

  Future<void> _load(String kind, {bool append = false}) async {
    final before = append ? nextBefore[kind] : null;
    if (loading.contains(kind) ||
        (append ? before == null : values.containsKey(kind))) {
      return;
    }
    setState(() {
      loading.add(kind);
      errors.remove(kind);
    });
    try {
      final cursor = before == null ? '' : '&before=$before';
      final result = object(
        await widget.api.request(
          'GET',
          '/api/conversations/${widget.conversation['id']}/shared?kind=$kind&limit=48&channelId=${widget.channelId}$cursor',
        ),
      );
      if (!mounted) return;
      final page = objects(result['items']);
      final previous = append ? values[kind] ?? const <Json>[] : const <Json>[];
      final seen = previous.map((item) => item['id']).whereType<int>().toSet();
      final next = result['nextBefore'];
      setState(() {
        values[kind] = <Json>[
          ...previous,
          for (final item in page)
            if (item['id'] is! int || seen.add(item['id'] as int)) item,
        ];
        if (page.isNotEmpty &&
            next is int &&
            next > 0 &&
            (before == null || next < before)) {
          nextBefore[kind] = next;
        } else {
          nextBefore.remove(kind);
        }
      });
    } catch (value) {
      if (mounted) setState(() => errors[kind] = value.toString());
    } finally {
      if (mounted) setState(() => loading.remove(kind));
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(SocoTokens.label) > 15;
    return Scaffold(
      backgroundColor: context.sovo.bg,
      body: SafeArea(
        child: Column(
          children: [
            // PL-01b: the search field replaces the title inside the same
            // header, so opening search never moves the list.
            SkyBar(
              key: const ValueKey('chat-shared-header'),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('chat-shared-back'),
                    tooltip: tr(context, 'common.back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const AppIcon(LucideIcons.chevronLeft),
                  ),
                  Expanded(
                    child: _searchOpen
                        ? TextField(
                            key: const ValueKey('chat-shared-search-field'),
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              isDense: true,
                              fillColor: context.sovo.surface,
                              hintText: tr(context, 'chat.sharedSearch.hint'),
                            ),
                            onChanged: (value) => setState(
                              () => _query = value.trim().toLowerCase(),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  tr(context, 'chat.options.shared'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: SkyColors.ink,
                                    fontSize: SocoTokens.section,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (widget.conversation['name'] case final name?)
                                Text(
                                  '$name',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: SkyColors.inkSoft,
                                    fontSize: SocoTokens.caption,
                                  ),
                                ),
                            ],
                          ),
                  ),
                  IconButton(
                    key: const ValueKey('chat-shared-search-toggle'),
                    tooltip: tr(
                      context,
                      _searchOpen
                          ? 'common.clearSearch'
                          : 'chat.sharedSearch.hint',
                    ),
                    isSelected: _searchOpen,
                    onPressed: () => setState(() {
                      _searchOpen = !_searchOpen;
                      if (!_searchOpen) _query = '';
                    }),
                    icon: const AppIcon(LucideIcons.search),
                    selectedIcon: const AppIcon(LucideIcons.x),
                  ),
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: context.sovo.surface2,
                borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              ),
              child: TabBar(
                controller: controller,
                isScrollable: compact,
                tabAlignment: compact ? TabAlignment.start : TabAlignment.fill,
                labelPadding: EdgeInsets.symmetric(
                  horizontal: compact ? 14 : 2,
                ),
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: context.sovo.surface,
                  border: Border.all(color: context.sovo.line),
                  borderRadius: BorderRadius.circular(SocoTokens.radiusMd - 2),
                ),
                labelColor: context.sovo.accent,
                unselectedLabelColor: context.sovo.text2,
                labelStyle: const TextStyle(
                  fontFamily: 'Be Vietnam Pro',
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                ),
                tabs: [
                  for (final tab in _tabs)
                    Tab(
                      key: ValueKey('chat-shared-tab-$tab'),
                      height: SocoTokens.touch,
                      text: tr(context, 'chat.sharedTab.$tab'),
                    ),
                ],
              ),
            ),
            AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final line = _statsLine(_tabs[controller.index]);
                return line == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: SocoTokens.space2),
                        child: Text(
                          line,
                          key: const ValueKey('chat-shared-stats'),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: context.sovo.text2,
                          ),
                        ),
                      );
              },
            ),
            Expanded(
              child: TabBarView(
                controller: controller,
                children: [
                  for (final kind in _tabs)
                    KeyedSubtree(
                      key: ValueKey('chat-shared-page-$kind'),
                      child: _items(kind),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scrollableState({
    required IconData icon,
    required String title,
    required String description,
    Widget? footer,
  }) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: constraints.maxHeight >= 200 && footer == null
            ? EmptyState(icon: icon, title: title, description: description)
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    ?footer,
                  ],
                ),
              ),
      ),
    ),
  );

  Widget _emptyState({Widget? footer}) => _scrollableState(
    icon: LucideIcons.images,
    title: tr(context, 'shared.empty'),
    description: tr(context, 'shared.emptyHint'),
    footer: footer,
  );

  Widget? _pageFooter(String kind) {
    final requestKind = _requestKind(kind);
    if (!nextBefore.containsKey(requestKind)) return null;
    return Align(
      alignment: Alignment.center,
      child: OutlinedButton(
        key: ValueKey('chat-shared-load-more-$kind'),
        onPressed: loading.contains(requestKind)
            ? null
            : () => _load(requestKind, append: true),
        child: Text(
          tr(
            context,
            errors.containsKey(requestKind)
                ? 'reactions.sheet.retry'
                : 'chat.find.loadMore',
          ),
        ),
      ),
    );
  }

  Widget _items(String kind) {
    final requestKind = _requestKind(kind);
    final items = values[requestKind];
    final footer = _pageFooter(kind);
    if (loading.contains(requestKind) && items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = errors[requestKind];
    if (error != null && error.isNotEmpty && items == null) {
      return _scrollableState(
        icon: LucideIcons.cloudOff,
        title: tr(context, 'shared.loadFailed'),
        description: error,
      );
    }
    if (items == null || items.isEmpty) {
      return _query.isEmpty
          ? _emptyState(footer: footer)
          : _searchEmpty(footer: footer);
    }
    if (kind == 'links') {
      final links = items
          .expand(
            (message) => RegExp(r'https?://[^\s<>"]+', caseSensitive: false)
                .allMatches(message['text']?.toString() ?? '')
                .map(
                  (match) => (
                    url: match
                        .group(0)!
                        .replaceFirst(RegExp(r'[),.!?;:]+$'), ''),
                    sender: message['sender']?.toString().trim() ?? '',
                  ),
                ),
          )
          .where((item) => _matches([item.url, item.sender]))
          .toList();
      if (links.isEmpty) {
        return _query.isEmpty
            ? _emptyState(footer: footer)
            : _searchEmpty(footer: footer);
      }
      return ListView.separated(
        key: const ValueKey('chat-shared-links'),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        itemCount: links.length + (footer == null ? 0 : 1),
        separatorBuilder: (_, _) => const SizedBox(height: 6),
        itemBuilder: (context, index) {
          if (index == links.length) return footer!;
          final item = links[index];
          return _SharedContentRow(
            key: ValueKey('chat-shared-link-$index'),
            glyph: LucideIcons.link,
            color: SovoHues.blue600,
            title: item.url,
            subtitle: item.sender.isEmpty ? '' : '@${item.sender}',
            onOpen: () =>
                openAttachment(context, {'kind': 'file', 'url': item.url}),
          );
        },
      );
    }
    final attachments = items
        .expand(
          (message) => objects(message['attachments']).where(
            (item) => _matches([
              item['name'],
              if (kind == 'media') message['text'],
              Uri.tryParse(item['url']?.toString() ?? '')?.host,
            ]),
          ),
        )
        .where((attachment) {
          final attachmentKind = attachment['kind'];
          return switch (kind) {
            'media' => attachmentKind == 'image' || attachmentKind == 'video',
            'audio' => attachmentKind == 'audio',
            _ => attachmentKind == 'file',
          };
        })
        .toList();
    if (attachments.isEmpty) {
      return _query.isEmpty
          ? _emptyState(footer: footer)
          : _searchEmpty(footer: footer);
    }
    if (kind == 'media') {
      return CustomScrollView(
        key: const ValueKey('chat-shared-media-grid'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(14),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 136,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 115 / 102,
              ),
              itemCount: attachments.length,
              itemBuilder: (context, index) {
                final item = attachments[index];
                final radius = BorderRadius.circular(12);
                return InkWell(
                  key: ValueKey('chat-shared-media-$index'),
                  borderRadius: radius,
                  onTap: () => openAttachment(context, item),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: item['kind'] == 'image'
                        ? Image.network(
                            item['url']?.toString() ?? '',
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                ColoredBox(color: context.sovo.primarySoft),
                          )
                        : const ColoredBox(
                            color: SovoHues.navy,
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: Padding(
                                padding: EdgeInsets.all(6),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.all(
                                      Radius.circular(10),
                                    ),
                                  ),
                                  child: SizedBox(
                                    width: 28,
                                    height: 20,
                                    child: Center(
                                      child: AppIcon(
                                        LucideIcons.play,
                                        size: 12,
                                        color: Colors.white,
                                      ),
                                    ),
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
          if (footer != null) SliverToBoxAdapter(child: footer),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: attachments.length + (footer == null ? 0 : 1),
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        if (index == attachments.length) return footer!;
        final item = attachments[index];
        return _SharedFileRow(
          key: ValueKey(
            'chat-shared-${kind == 'audio' ? 'audio' : 'file'}-$index',
          ),
          title:
              item['name']?.toString() ?? tr(context, 'chat.sharedTab.files'),
          sizeBytes: item['sizeBytes'],
          host: Uri.tryParse(item['url']?.toString() ?? '')?.host ?? '',
          onOpen: () => openAttachment(context, item),
        );
      },
    );
  }
}

class _SharedFileRow extends StatelessWidget {
  const _SharedFileRow({
    super.key,
    required this.title,
    required this.sizeBytes,
    required this.host,
    required this.onOpen,
  });

  final String title;
  final Object? sizeBytes;
  final String host;
  final VoidCallback onOpen;

  String? _formattedSize(BuildContext context) {
    final bytes = switch (sizeBytes) {
      int value => value,
      num value
          when value.isFinite &&
              value > 0 &&
              value < 9223372036854775808.0 &&
              value % 1 == 0 =>
        value.toInt(),
      String value => int.tryParse(value.trim(), radix: 10),
      _ => null,
    };
    if (bytes == null || bytes <= 0) return null;
    if (bytes < 1000) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = bytes / 1000;
    var unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
      value /= 1000;
      unit++;
    }
    return '${localeDecimal(context, value, digits: value < 10 ? 1 : 0)} ${units[unit]}';
  }

  @override
  Widget build(BuildContext context) {
    final size = _formattedSize(context);
    return _SharedContentRow(
      glyph: LucideIcons.fileText,
      color: const Color(0xFFBE123C),
      title: title,
      subtitle: [?size, if (host.isNotEmpty) host].join(' · '),
      onOpen: onOpen,
    );
  }
}

class _SharedContentRow extends StatelessWidget {
  const _SharedContentRow({
    super.key,
    required this.glyph,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onOpen,
  });

  final IconData glyph;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SovoCard(
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                SovoIconTile(glyph, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: context.sovo.text2,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppIcon(
                  LucideIcons.externalLink,
                  size: 16,
                  color: context.sovo.accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
