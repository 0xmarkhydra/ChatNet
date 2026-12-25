import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../presentation/chat_information_sheet.dart';
import '../../data/chat_wallpaper_prefs.dart';
import '../../../../core/theme/sovo_hues.dart';

typedef ChatWallpaperOption = ({String value, String label, Color color});

Future<String?> showChatWallpaperSheet(
  BuildContext context, {
  required List<ChatWallpaperOption> options,
  required String selected,
  VoidCallback? onOpenPhotoWallpaper,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .72,
    ),
    child: Column(
      key: const ValueKey('chat-wallpaper-sheet'),
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatSheetHeader(
          title: tr(context, 'chat.wallpaperTitle'),
          closeKey: const ValueKey('chat-wallpaper-close'),
          onClose: () => Navigator.pop(context),
        ),
        if (onOpenPhotoWallpaper != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: OutlinedButton.icon(
              key: const ValueKey('chat-wallpaper-open-photo'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              onPressed: () {
                Navigator.pop(context);
                onOpenPhotoWallpaper();
              },
              icon: const AppIcon(LucideIcons.image, size: 18),
              label: Text(tr(context, 'wallpaper.photo.title')),
            ),
          ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const gap = 8.0;
                final columns = constraints.maxWidth >= 224 ? 3 : 2;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final option in options)
                      SizedBox(
                        width: width,
                        child: _WallpaperTile(
                          option: option,
                          selected: selected == option.value,
                          onTap: () => Navigator.pop(context, option.value),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    ),
  ),
);

class ChatPhotoWallpaperBackground extends StatefulWidget {
  const ChatPhotoWallpaperBackground({
    super.key,
    required this.api,
    required this.conversationId,
    required this.fallbackColor,
    required this.child,
  });

  final Api api;
  final int? conversationId;
  final Color fallbackColor;
  final Widget child;

  @override
  State<ChatPhotoWallpaperBackground> createState() =>
      _ChatPhotoWallpaperBackgroundState();
}

class _ChatPhotoWallpaperBackgroundState
    extends State<ChatPhotoWallpaperBackground> {
  ChatPhotoWallpaper? _photo;

  @override
  void initState() {
    super.initState();
    wallpaperPrefsVersion.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(ChatPhotoWallpaperBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.conversationId != widget.conversationId) {
      _load();
    }
  }

  @override
  void dispose() {
    wallpaperPrefsVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final loaded = await loadPhotoWallpaper(
      widget.api,
      conversationId: widget.conversationId,
    );
    if (mounted) setState(() => _photo = loaded);
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    if (photo == null) {
      return ColoredBox(color: widget.fallbackColor, child: widget.child);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: widget.fallbackColor),
        ClipRect(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: photo.blur,
              sigmaY: photo.blur,
            ),
            child: Image.memory(
              photo.bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            ),
          ),
        ),
        IgnorePointer(
          child: ColoredBox(
            color: SovoHues.nightPhoto.withValues(alpha: photo.dim),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _WallpaperTile extends StatelessWidget {
  const _WallpaperTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ChatWallpaperOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    return Semantics(
      key: ValueKey('chat-wallpaper-${option.value}'),
      selected: selected,
      button: true,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    key: ValueKey('chat-wallpaper-swatch-${option.value}'),
                    decoration: BoxDecoration(
                      color: option.color,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 40,
                      child: selected
                          ? Align(
                              alignment: AlignmentDirectional.topEnd,
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: scheme.primary,
                                    shape: BoxShape.circle,
                                  ),
                                  child: AppIcon(
                                    LucideIcons.check,
                                    color: scheme.onPrimary,
                                    size: 18,
                                  ),
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    option.label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
