import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'localization.dart';
import 'features/media/media.dart';

Future<void> openAttachment(
  BuildContext context,
  Json attachment, {
  Widget Function(ValueChanged<String>)? buildActions,
  Future<void> Function(String)? onAction,
}) async {
  final kind = attachment['kind']?.toString();
  if (kind != 'image' && kind != 'video') {
    final uri = Uri.tryParse(attachment['url']?.toString() ?? '');
    if (uri != null && const {'http', 'https'}.contains(uri.scheme)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return;
  }
  if (!context.mounted) return;
  final isVideo = kind == 'video';
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final translations = context
      .dependOnInheritedWidgetOfExactType<UiTranslations>();

  Widget viewer(BuildContext context) {
    final content = Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: AttachmentView(
                attachment: attachment,
                buildActions: buildActions,
                fullscreenVideo: isVideo,
              ),
            ),
            if (!isVideo)
              Positioned(top: 10, right: 10, child: _CloseAttachmentButton()),
          ],
        ),
      ),
    );
    return translations == null
        ? content
        : UiTranslations(
            messages: translations.messages,
            locale: translations.locale,
            child: content,
          );
  }

  if (isVideo) {
    final action = await showGeneralDialog<String>(
      context: context,
      barrierColor: Colors.black,
      transitionDuration: reduceMotion ? Duration.zero : SocoTokens.motionSlow,
      pageBuilder: (context, _, _) => viewer(context),
      transitionBuilder: (context, animation, _, child) {
        if (reduceMotion) return child;
        final curved = animation.drive(CurveTween(curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: curved.drive(Tween<double>(begin: .96, end: 1)),
            child: child,
          ),
        );
      },
    );
    if (action != null && context.mounted) await onAction?.call(action);
  } else {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .92),
      builder: viewer,
    );
  }
}

class _CloseAttachmentButton extends StatelessWidget {
  const _CloseAttachmentButton({this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tr(context, 'media.close'),
      onPressed: onPressed ?? () => Navigator.pop(context),
      icon: const DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black54,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: EdgeInsets.all(SocoTokens.space1),
          child: AppIcon(LucideIcons.x, size: SocoTokens.iconSm),
        ),
      ),
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: Colors.transparent,
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
      ),
    );
  }
}

class AttachmentView extends StatefulWidget {
  const AttachmentView({
    super.key,
    required this.attachment,
    this.buildActions,
    this.createVideoController,
    this.fullscreenVideo = false,
  });

  final Json attachment;
  final Widget Function(ValueChanged<String>)? buildActions;
  final VideoPlayerController Function(Uri)? createVideoController;
  final bool fullscreenVideo;

  @override
  State<AttachmentView> createState() => _AttachmentViewState();
}

class _AttachmentViewState extends State<AttachmentView> {
  late bool controlsVisible = !widget.fullscreenVideo;
  static const _controlsTimeout = Duration(seconds: 3);
  Timer? _hideTimer;
  final _activePointers = <int>{};
  VideoPlayerController? controller;
  Future<void>? initializing;
  bool _closing = false;
  bool _completionScheduled = false;

  void _closeViewer([String? action]) {
    if (!mounted || _closing || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _closing = true;
    _hideTimer?.cancel();
    Navigator.of(context).pop(action);
  }

  void _onVideoChanged() {
    final value = controller?.value;
    if (!widget.fullscreenVideo ||
        _closing ||
        _completionScheduled ||
        value == null ||
        !value.isInitialized ||
        value.hasError ||
        !value.isCompleted ||
        _activePointers.isNotEmpty) {
      return;
    }
    _completionScheduled = true;
    scheduleMicrotask(() {
      _completionScheduled = false;
      if (!mounted ||
          _closing ||
          controller?.value.isCompleted != true ||
          _activePointers.isNotEmpty) {
        return;
      }
      _closeViewer();
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_closing ||
        !widget.fullscreenVideo ||
        !controlsVisible ||
        _activePointers.isNotEmpty) {
      return;
    }
    _hideTimer = Timer(_controlsTimeout, () {
      if (mounted) setState(() => controlsVisible = false);
    });
  }

  void _toggleControls() {
    setState(() => controlsVisible = !controlsVisible);
    _scheduleHide();
  }

  void _endControlInteraction(PointerEvent event) {
    _activePointers.remove(event.pointer);
    _scheduleHide();
    _onVideoChanged();
  }

  @override
  void initState() {
    super.initState();
    if (widget.attachment['kind'] == 'video') {
      final uri = Uri.tryParse(widget.attachment['url']?.toString() ?? '');
      if (uri != null) {
        final video =
            widget.createVideoController?.call(uri) ??
            VideoPlayerController.networkUrl(uri);
        controller = video;
        if (widget.fullscreenVideo) {
          video.addListener(_onVideoChanged);
        }
        initializing = video.initialize().then((_) async {
          if (!mounted || !widget.fullscreenVideo) return;
          try {
            await video.play();
          } catch (_) {
            if (mounted && !_closing) {
              setState(() => controlsVisible = true);
              _scheduleHide();
            }
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    controller?.removeListener(_onVideoChanged);
    controller?.dispose();
    super.dispose();
  }

  Widget _status(Widget child, {bool failed = false}) {
    return Stack(
      children: [
        Center(child: child),
        if (widget.fullscreenVideo) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
            ),
          ),
          Positioned(
            top: 10,
            right: 10,
            child: failed
                ? _CloseAttachmentButton(onPressed: _closeViewer)
                : _chrome(_CloseAttachmentButton(onPressed: _closeViewer)),
          ),
        ],
      ],
    );
  }

  Widget _chrome(Widget child) {
    return IgnorePointer(
      ignoring: !controlsVisible,
      child: Listener(
        onPointerDown: (event) {
          _activePointers.add(event.pointer);
          _hideTimer?.cancel();
        },
        onPointerUp: _endControlInteraction,
        onPointerCancel: _endControlInteraction,
        child: ExcludeFocus(
          excluding: !controlsVisible,
          child: ExcludeSemantics(
            excluding: !controlsVisible,
            child: AnimatedOpacity(
              opacity: controlsVisible ? 1 : 0,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : SocoTokens.motionNormal,
              curve: Curves.easeOut,
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.attachment['kind'] == 'image') {
      return InteractiveViewer(
        minScale: .8,
        maxScale: 5,
        child: Center(
          child: Image.network(
            widget.attachment['url']?.toString() ?? '',
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const AppIcon(
              LucideIcons.imageOff,
              color: Colors.white70,
              size: 64,
            ),
          ),
        ),
      );
    }
    final video = controller;
    const unavailable = AppIcon(
      LucideIcons.videoOff,
      color: Colors.white,
      size: 64,
    );
    if (video == null) return _status(unavailable, failed: true);
    return FutureBuilder<void>(
      future: initializing,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _status(const CircularProgressIndicator());
        }
        if (snapshot.hasError || !video.value.isInitialized) {
          return _status(unavailable, failed: true);
        }
        return Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: AspectRatio(
                  aspectRatio: video.value.aspectRatio,
                  child: VideoPlayer(video),
                ),
              ),
            ),
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('video-viewer-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
              ),
            ),
            if (widget.fullscreenVideo)
              Positioned(
                top: 10,
                right: 10,
                child: _chrome(_CloseAttachmentButton(onPressed: _closeViewer)),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: _chrome(
                Container(
                  key: const ValueKey('video-viewer-controls'),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87],
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(8, 22, 8, 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VideoControls(video: video, onInteraction: _scheduleHide),
                      if (widget.buildActions != null)
                        widget.buildActions!(_closeViewer),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
