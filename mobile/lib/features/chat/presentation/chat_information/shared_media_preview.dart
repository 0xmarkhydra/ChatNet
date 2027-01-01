part of '../../../../presentation/chat_information_sheet.dart';

class _SharedMediaPreview extends StatefulWidget {
  const _SharedMediaPreview({
    required this.api,
    required this.room,
    required this.channelId,
    required this.onOpen,
  });
  final Api api;
  final Json room;
  final int channelId;
  final VoidCallback onOpen;

  @override
  State<_SharedMediaPreview> createState() => _SharedMediaPreviewState();
}

class _SharedMediaPreviewState extends State<_SharedMediaPreview> {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  late Future<List<Json>> _items = _load();

  Future<List<Json>> _load() async {
    final result = object(
      await widget.api.request(
        'GET',
        '/api/conversations/${widget.room['id']}/shared?kind=media&limit=24&channelId=${widget.channelId}',
      ),
    );
    return objects(result['items'])
        .expand((message) => objects(message['attachments']))
        .where(
          (item) =>
              (item['kind'] == 'image' || item['kind'] == 'video') &&
              (item['url']?.toString().isNotEmpty ?? false),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      key: const ValueKey('chat-info-shared-preview'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: dark ? scheme.surface : context.sovo.surface,
        border: Border.all(
          color: dark ? scheme.outlineVariant : context.sovo.line,
        ),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<List<Json>>(
            future: _items,
            builder: (context, snapshot) {
              final items = snapshot.data ?? const <Json>[];
              if (items.isEmpty) {
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: snapshot.hasError
                      ? () {
                          final next = _load();
                          setState(() {
                            _items = next;
                          });
                        }
                      : widget.onOpen,
                  child: Container(
                    key: const ValueKey('chat-info-shared-preview-status'),
                    constraints: const BoxConstraints(minHeight: 70),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: dark
                          ? scheme.surfaceContainerHigh
                          : context.sovo.surface2,
                      border: Border.all(
                        color: dark ? scheme.outlineVariant : context.sovo.line,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      snapshot.connectionState != ConnectionState.done
                          ? _t('ui.loadingMedia')
                          : snapshot.hasError
                          ? _t('ui.couldNotLoadThePreviewsTap')
                          : _t('ui.noSharedPhotosOrVideosYet'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: dark
                            ? scheme.onSurfaceVariant
                            : context.sovo.text2,
                      ),
                    ),
                  ),
                );
              }
              final count = items.length.clamp(0, 4);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 1.45,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: count,
                itemBuilder: (context, i) {
                  final item = items[i];
                  return InkWell(
                    onTap: () => openAttachment(context, item),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: dark
                                ? scheme.surfaceContainerHigh
                                : context.sovo.surface2,
                          ),
                          if (item['kind'] == 'image')
                            Image.network(
                              item['url'].toString(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => AppIcon(
                                LucideIcons.imageOff,
                                color: dark
                                    ? scheme.onSurfaceVariant
                                    : context.sovo.text2,
                              ),
                            )
                          else
                            Center(
                              child: AppIcon(
                                LucideIcons.film,
                                color: dark
                                    ? scheme.onSurfaceVariant
                                    : context.sovo.text2,
                                size: 24,
                              ),
                            ),
                          if (i == 3 && items.length > 4)
                            ColoredBox(
                              color: const Color(0x9913233D),
                              child: Center(
                                child: Text(
                                  '+${items.length - 4}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 9),
          InkWell(
            onTap: widget.onOpen,
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: dark
                        ? scheme.surfaceContainerHigh
                        : context.sovo.primarySoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: AppIcon(
                    LucideIcons.images,
                    size: 18,
                    color: dark ? scheme.secondary : context.sovo.accent,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _infoText(context, 'chat.sharedMedia', 'File phương tiện'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: dark ? scheme.onSurface : context.sovo.text,
                    ),
                  ),
                ),
                AppIcon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: dark ? scheme.onSurfaceVariant : context.sovo.text2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
