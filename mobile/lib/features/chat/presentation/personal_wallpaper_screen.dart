import 'dart:typed_data';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../data/chat_wallpaper_prefs.dart';

/// DS-009 / FigCraft DS-17b: personal photo wallpaper with live dim & blur
/// preview, stored locally on the device.
class PersonalWallpaperScreen extends StatefulWidget {
  const PersonalWallpaperScreen({
    super.key,
    required this.api,
    this.conversationId,
    this.pickImageBytes,
  });

  final Api api;
  final int? conversationId;
  final Future<Uint8List?> Function()? pickImageBytes;

  @override
  State<PersonalWallpaperScreen> createState() =>
      _PersonalWallpaperScreenState();
}

class _PersonalWallpaperScreenState extends State<PersonalWallpaperScreen> {
  Uint8List? _imageBytes;
  double _dim = ChatPhotoWallpaper.defaultDim;
  double _blur = ChatPhotoWallpaper.defaultBlur;
  bool _busy = false;
  String? _noticeKey;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final existing = await loadPhotoWallpaper(
      widget.api,
      conversationId: widget.conversationId,
    );
    if (!mounted || existing == null) return;
    setState(() {
      _imageBytes = existing.bytes;
      _dim = existing.dim;
      _blur = existing.blur;
    });
  }

  Future<void> _pickPhoto() async {
    setState(() {
      _busy = true;
      _noticeKey = null;
    });
    try {
      Uint8List? bytes;
      if (widget.pickImageBytes != null) {
        bytes = await widget.pickImageBytes!();
      } else {
        final file = await FilePicker.pickFile(type: FileType.image);
        bytes = await file?.readAsBytes();
      }
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      if (bytes.length > ChatPhotoWallpaper.maxBytes) {
        setState(() {
          _busy = false;
          _noticeKey = 'wallpaper.photo.tooLarge';
        });
        return;
      }
      setState(() {
        _imageBytes = bytes;
        _busy = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _noticeKey = 'wallpaper.photo.permissionDenied';
        });
      }
    }
  }

  Future<void> _apply({required bool allChats}) async {
    final bytes = _imageBytes;
    if (bytes == null || _busy) return;
    setState(() => _busy = true);
    try {
      await savePhotoWallpaper(
        widget.api,
        ChatPhotoWallpaper(bytes: bytes, dim: _dim, blur: _blur),
        conversationId: allChats ? null : widget.conversationId,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              allChats
                  ? 'wallpaper.photo.appliedAll'
                  : 'wallpaper.photo.appliedRoom',
            ),
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _noticeKey = 'chat.wallpaperChangeFailed';
        });
      }
    }
  }

  Future<void> _reset() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await clearPhotoWallpaper(
        widget.api,
        conversationId: widget.conversationId,
      );
      if (!mounted) return;
      setState(() {
        _imageBytes = null;
        _dim = ChatPhotoWallpaper.defaultDim;
        _blur = ChatPhotoWallpaper.defaultBlur;
        _busy = false;
        _noticeKey = null;
      });
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accentText = dark ? colors.secondary : colors.primary;
    final dimPct = (_dim * 100).round();
    final blurPx = _blur.round();
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _Header(title: tr(context, 'wallpaper.photo.title')),
            Expanded(
              child: ListView(
                key: const ValueKey('personal-wallpaper-list'),
                padding: const EdgeInsets.all(SocoTokens.space4),
                children: [
                  _PreviewBox(
                    bytes: _imageBytes,
                    dim: _dim,
                    blur: _blur,
                    badgeText: tr(context, 'wallpaper.photo.badge')
                        .replaceAll('{dim}', '$dimPct')
                        .replaceAll('{blur}', '$blurPx'),
                    accent: colors.primary,
                  ),
                  const SizedBox(height: SocoTokens.space3),
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: FilledButton.icon(
                          key: const ValueKey('wallpaper-pick-photo'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(
                              SocoTokens.touch,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusMd,
                              ),
                            ),
                          ),
                          onPressed: _busy ? null : _pickPhoto,
                          icon: const AppIcon(LucideIcons.image, size: 18),
                          label: Text(tr(context, 'wallpaper.photo.pick')),
                        ),
                      ),
                      const SizedBox(width: SocoTokens.space2),
                      Expanded(
                        flex: 2,
                        child: OutlinedButton(
                          key: const ValueKey('wallpaper-reset-photo'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(
                              SocoTokens.touch,
                            ),
                            foregroundColor: colors.onSurfaceVariant,
                            backgroundColor: colors.surface,
                            side: BorderSide(color: colors.outlineVariant),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusMd,
                              ),
                            ),
                          ),
                          onPressed: _busy ? null : _reset,
                          child: Text(tr(context, 'wallpaper.photo.default')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: SocoTokens.space3),
                  Container(
                    padding: const EdgeInsets.all(SocoTokens.space4),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SliderRow(
                          sliderKey: const ValueKey('wallpaper-dim-slider'),
                          label: tr(context, 'wallpaper.photo.dimLabel'),
                          valueLabel: '$dimPct%',
                          value: _dim,
                          min: 0,
                          max: 0.8,
                          divisions: 16,
                          accentText: accentText,
                          onChanged: (v) => setState(() => _dim = v),
                        ),
                        const SizedBox(height: SocoTokens.space2),
                        _SliderRow(
                          sliderKey: const ValueKey('wallpaper-blur-slider'),
                          label: tr(context, 'wallpaper.photo.blurLabel'),
                          valueLabel: '${blurPx}px',
                          value: _blur,
                          min: 0,
                          max: 10,
                          divisions: 10,
                          accentText: accentText,
                          onChanged: (v) => setState(() => _blur = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space3),
                  Container(
                    padding: const EdgeInsets.all(SocoTokens.space3),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.conversationId != null) ...[
                          FilledButton.tonal(
                            key: const ValueKey('wallpaper-apply-room'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(
                                SocoTokens.touch,
                              ),
                              backgroundColor: dark
                                  ? colors.surfaceContainer
                                  : SocoTokens.accentSoft,
                              foregroundColor: accentText,
                              side: BorderSide(color: accentText),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  SocoTokens.radiusMd,
                                ),
                              ),
                            ),
                            onPressed: _imageBytes == null || _busy
                                ? null
                                : () => _apply(allChats: false),
                            child: Text(
                              tr(context, 'wallpaper.photo.applyRoom'),
                            ),
                          ),
                          const SizedBox(height: SocoTokens.space2),
                        ],
                        OutlinedButton(
                          key: const ValueKey('wallpaper-apply-all'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(
                              SocoTokens.touch,
                            ),
                            foregroundColor: colors.onSurface,
                            backgroundColor: dark
                                ? colors.surfaceContainer
                                : SocoTokens.surfaceInput,
                            side: BorderSide(color: colors.outlineVariant),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusMd,
                              ),
                            ),
                          ),
                          onPressed: _imageBytes == null || _busy
                              ? null
                              : () => _apply(allChats: true),
                          child: Text(tr(context, 'wallpaper.photo.applyAll')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space3),
                  Container(
                    key: const ValueKey('wallpaper-fallback-note'),
                    padding: const EdgeInsets.all(SocoTokens.space3),
                    decoration: BoxDecoration(
                      color: dark
                          ? const Color(0xFF431407)
                          : const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                      border: Border.all(
                        color: dark
                            ? const Color(0xFF9A3412)
                            : const Color(0xFFFED7AA),
                      ),
                    ),
                    child: Text(
                      tr(context, _noticeKey ?? 'wallpaper.photo.note'),
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: dark
                            ? const Color(0xFFFDBA74)
                            : const Color(0xFF9A3412),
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
}

class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space2,
        vertical: SocoTokens.space1,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('personal-wallpaper-back'),
            tooltip: tr(context, 'common.back'),
            onPressed: () => Navigator.of(context).maybePop(),
            style: IconButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: colors.onSurface,
              minimumSize: const Size.square(SocoTokens.touch),
            ),
            icon: const AppIcon(LucideIcons.chevronLeft, size: 20),
          ),
          const SizedBox(width: SocoTokens.space1),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: SocoTokens.subtitle,
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewBox extends StatelessWidget {
  const _PreviewBox({
    required this.bytes,
    required this.dim,
    required this.blur,
    required this.badgeText,
    required this.accent,
  });

  final Uint8List? bytes;
  final double dim;
  final double blur;
  final String badgeText;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        key: const ValueKey('wallpaper-preview-box'),
        height: 212,
        decoration: BoxDecoration(
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: Image.memory(
                  bytes!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              )
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: 0.25),
                      colors.surfaceContainer,
                    ],
                  ),
                ),
              ),
            ColoredBox(color: const Color(0xFF0B1222).withValues(alpha: dim)),
            Padding(
              padding: const EdgeInsets.all(SocoTokens.space3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SocoTokens.space2,
                        vertical: SocoTokens.space1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xB30B1222),
                        borderRadius: BorderRadius.circular(
                          SocoTokens.radiusSm,
                        ),
                      ),
                      child: Text(
                        badgeText,
                        style: const TextStyle(
                          fontSize: SocoTokens.caption,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: SocoTokens.space3,
                            vertical: SocoTokens.space2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            tr(context, 'settings.accent.previewIncoming'),
                            style: const TextStyle(
                              fontSize: SocoTokens.label,
                              color: Color(0xFF111B33),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: SocoTokens.space2),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: SocoTokens.space3,
                            vertical: SocoTokens.space2,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            tr(context, 'settings.accent.previewOutgoing'),
                            style: const TextStyle(
                              fontSize: SocoTokens.label,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.sliderKey,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.accentText,
    required this.onChanged,
  });

  final Key sliderKey;
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final Color accentText;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: FontWeight.w700,
                color: accentText,
              ),
            ),
          ],
        ),
        Slider(
          key: sliderKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: accentText,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
