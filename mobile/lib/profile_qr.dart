import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'localization.dart';
import 'core/theme/sovo_colors.dart';
import 'widgets.dart';
import 'core/theme/sovo_hues.dart';

Future<void> showProfileQr(
  BuildContext context, {
  required String username,
  required String displayName,
  required ValueChanged<String> onConnect,
  bool initialScan = false,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) => _ProfileQrPage(
        username: username,
        displayName: displayName,
        onConnect: onConnect,
        initialScan: initialScan,
      ),
    ),
  );
}

/// Reads the username of a profile link. The exception message is a copy key.
String profileFromQr(String value, String ownUsername) {
  final url = Uri.tryParse(value.trim());
  final origin = Uri.parse(Api.siteUrl);
  if (url == null ||
      !url.hasAuthority ||
      !const {'http', 'https'}.contains(url.scheme) ||
      url.userInfo.isNotEmpty ||
      url.scheme != origin.scheme ||
      url.host != origin.host ||
      url.port != origin.port ||
      url.queryParametersAll['connect']?.length != 1) {
    throw const FormatException('qr.invalidLink');
  }
  final username = url.queryParameters['connect'] ?? '';
  if (!RegExp(
    r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,30}[a-zA-Z0-9]$',
  ).hasMatch(username)) {
    throw const FormatException('qr.invalidUser');
  }
  if (username.toLowerCase() == ownUsername.toLowerCase()) {
    throw const FormatException('qr.ownCode');
  }
  return username;
}

class _ProfileQrPage extends StatefulWidget {
  const _ProfileQrPage({
    required this.username,
    required this.displayName,
    required this.onConnect,
    required this.initialScan,
  });

  final String username;
  final String displayName;
  final ValueChanged<String> onConnect;
  final bool initialScan;

  @override
  State<_ProfileQrPage> createState() => _ProfileQrPageState();
}

class _ProfileQrPageState extends State<_ProfileQrPage> {
  late String mode = widget.initialScan ? 'scan' : 'mine';
  late bool camera = widget.initialScan;
  final controller = TextEditingController();
  final scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  String match = '';
  String messageKey = '';
  final cardKey = GlobalKey();
  bool reading = false;

  bool _leaving = false;

  String get url => '${Api.siteUrl}/?connect=${widget.username}';

  @override
  void initState() {
    super.initState();
    scanner.addListener(_releaseUnusedCamera);
  }

  /// `scanner.stop()` does nothing while the camera is still starting, so this
  /// also runs on every scanner change and catches a camera that opens late.
  void _releaseUnusedCamera() {
    if ((_leaving || !camera) && scanner.value.isRunning) {
      unawaited(scanner.stop());
    }
  }

  void _leave() {
    _leaving = true;
    _releaseUnusedCamera();
  }

  /// Disposing the scanner while it starts would leave the camera on with
  /// nobody to stop it, so wait for the start to finish first.
  Future<void> _disposeScanner() async {
    if (scanner.value.isStarting) {
      final started = Completer<void>();
      void check() {
        if (!scanner.value.isStarting && !started.isCompleted) {
          started.complete();
        }
      }

      scanner.addListener(check);
      await started.future;
      scanner.removeListener(check);
    }
    scanner.removeListener(_releaseUnusedCamera);
    await scanner.dispose();
  }

  Widget _cameraError(BuildContext context, MobileScannerException error) {
    final title = tr(
      context,
      error.errorCode == MobileScannerErrorCode.permissionDenied
          ? 'qr.cameraDenied'
          : 'qr.cameraUnavailable',
    );
    final alternative = tr(
      context,
      kIsWeb ? 'qr.cameraAlternativeWeb' : 'qr.cameraAlternativeNative',
    );
    return ColoredBox(
      color: SovoHues.navy,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
          child: Semantics(
            liveRegion: true,
            child: Text(
              '$title\n$alternative',
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }

  void _read() {
    _readValue(controller.text);
  }

  void _readValue(String value) {
    try {
      final username = profileFromQr(value, widget.username);
      setState(() {
        controller.text = value;
        match = username;
        messageKey = '';
        camera = false;
      });
      scanner.stop();
    } on FormatException catch (error) {
      setState(() {
        match = '';
        messageKey = error.message;
      });
    }
  }

  Future<void> _paste() async {
    final value = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    controller.text = value?.text ?? '';
    _read();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) setState(() => messageKey = 'qr.copied');
  }

  /// The share sheet also offers to save the picture.
  Future<void> _shareImage(BuildContext button) async {
    final box = button.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    try {
      final card =
          cardKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await card.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes!.buffer.asUint8List(),
              mimeType: 'image/png',
              name: 'sovo-${widget.username}.png',
            ),
          ],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (mounted) setState(() => messageKey = 'qr.shareFailed');
    }
  }

  void _detect(BarcodeCapture capture) {
    if (capture.barcodes.isEmpty) return;
    final value = capture.barcodes.first.rawValue;
    if (value != null && value.isNotEmpty) _readValue(value);
  }

  Future<void> _pickQr() async {
    if (kIsWeb) {
      setState(() => messageKey = 'qr.webImage');
      return;
    }
    final file = await FilePicker.pickFile(type: FileType.image);
    final path = file?.path;
    if (path == null || !mounted) return;
    setState(() => reading = true);
    try {
      final capture = await scanner.analyzeImage(path);
      final value = capture?.barcodes.firstOrNull?.rawValue;
      if (value == null || value.isEmpty) {
        throw const FormatException('qr.notFound');
      }
      _readValue(value);
    } on FormatException catch (error) {
      if (mounted) setState(() => messageKey = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => messageKey = 'qr.unreadable');
      }
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  @override
  void dispose() {
    _leave();
    unawaited(_disposeScanner());
    controller.dispose();
    super.dispose();
  }

  // The card stays white in both themes, so every camera can read the code.
  Widget _mineCard() => RepaintBoundary(
    key: cardKey,
    child: Container(
      key: const ValueKey('profile-qr-mine-card'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
      ),
      padding: const EdgeInsets.all(SocoTokens.space5),
      child: Column(
        children: [
          UserAvatar(
            name: widget.displayName,
            username: widget.username,
            size: 64,
            circular: true,
            fetchProfileImage: false,
          ),
          const SizedBox(height: SocoTokens.space3),
          Text(
            widget.displayName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SovoHues.navy,
              fontSize: SocoTokens.page,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '@${widget.username}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SovoHues.inkMuted,
              fontSize: SocoTokens.label,
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: QrImageView(
              data: url,
              size: 220,
              padding: const EdgeInsets.all(12),
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.square,
                color: SovoHues.navy,
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.square,
                color: SovoHues.navy,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  ButtonStyle _action(BuildContext context, {bool primary = false}) =>
      FilledButton.styleFrom(
        backgroundColor: primary ? context.sovo.primary : context.sovo.surface,
        foregroundColor: primary ? Colors.white : context.sovo.text,
        padding: const EdgeInsets.symmetric(
          horizontal: SocoTokens.space2,
          vertical: SocoTokens.space3,
        ),
      );

  Widget _mode(String value, String label) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: SocoTokens.touch),
    child: Semantics(
      selected: mode == value,
      child: FilledButton(
        key: ValueKey('profile-qr-mode-$value'),
        style: _action(context, primary: mode == value).merge(
          FilledButton.styleFrom(
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
          ),
        ),
        onPressed: () {
          setState(() {
            mode = value;
            camera = value == 'scan';
            match = '';
            messageKey = '';
          });
          _releaseUnusedCamera();
        },
        child: Text(label),
      ),
    ),
  );

  List<Widget> _mine(BuildContext context) => [
    _mineCard(),
    const SizedBox(height: SocoTokens.space4),
    Text(
      tr(context, 'qr.mineHint'),
      textAlign: TextAlign.center,
      style: const TextStyle(color: SkyColors.inkSoft),
    ),
    const SizedBox(height: SocoTokens.space4),
    Row(
      children: [
        Expanded(
          child: Builder(
            builder: (button) => FilledButton.icon(
              key: const ValueKey('profile-qr-share'),
              style: _action(context),
              onPressed: () => _shareImage(button),
              icon: const AppIcon(LucideIcons.download, size: 18),
              label: Text(tr(context, 'qr.shareImage')),
            ),
          ),
        ),
        const SizedBox(width: SocoTokens.space2),
        Expanded(
          child: FilledButton.icon(
            key: const ValueKey('profile-qr-copy'),
            style: _action(context, primary: true),
            onPressed: _copy,
            icon: const AppIcon(LucideIcons.link, size: 18),
            label: Text(tr(context, 'qr.copyLink')),
          ),
        ),
      ],
    ),
  ];

  List<Widget> _scan(BuildContext context) => [
    if (camera)
      AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
          child: Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: scanner,
                onDetect: _detect,
                errorBuilder: _cameraError,
                overlayBuilder: (_, _) => Center(
                  child: Container(
                    width: 200,
                    height: 200,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 3),
                      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: SocoTokens.space2,
                top: SocoTokens.space2,
                child: IconButton(
                  tooltip: tr(context, 'qr.closeCamera'),
                  onPressed: () {
                    scanner.stop();
                    setState(() => camera = false);
                  },
                  icon: const AppIcon(LucideIcons.x),
                  style: IconButton.styleFrom(
                    foregroundColor: SkyColors.ink,
                    backgroundColor: SkyColors.glassStrong,
                    shape: const CircleBorder(),
                  ),
                ),
              ),
            ],
          ),
        ),
      )
    else
      FilledButton.icon(
        style: _action(context),
        onPressed: () => setState(() => camera = true),
        icon: const AppIcon(LucideIcons.camera, size: 18),
        label: Text(tr(context, 'qr.openCamera')),
      ),
    const SizedBox(height: SocoTokens.space3),
    Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: _action(context),
            onPressed: reading ? null : _pickQr,
            icon: const AppIcon(LucideIcons.image, size: 18),
            label: Text(tr(context, reading ? 'qr.reading' : 'qr.pickImage')),
          ),
        ),
        const SizedBox(width: SocoTokens.space2),
        Expanded(
          child: FilledButton.icon(
            style: _action(context),
            onPressed: _paste,
            icon: const AppIcon(LucideIcons.clipboardPaste, size: 18),
            label: Text(tr(context, 'qr.pasteLink')),
          ),
        ),
      ],
    ),
    const SizedBox(height: SocoTokens.space3),
    TextField(
      controller: controller,
      keyboardType: TextInputType.url,
      onSubmitted: (_) => _read(),
      decoration: InputDecoration(
        filled: true,
        fillColor: context.sovo.surface,
        hintText: tr(context, 'qr.profileLink'),
      ),
    ),
    const SizedBox(height: SocoTokens.space3),
    if (match.isEmpty)
      FilledButton.icon(
        style: _action(context, primary: true),
        onPressed: _read,
        icon: const AppIcon(LucideIcons.search, size: 18),
        label: Text(tr(context, 'qr.checkLink')),
      )
    else
      FilledButton.icon(
        style: _action(context, primary: true),
        onPressed: () {
          Navigator.pop(context);
          widget.onConnect(match);
        },
        icon: const AppIcon(LucideIcons.userPlus, size: 18),
        label: Text(tr(context, 'qr.connect').replaceAll('{name}', match)),
      ),
  ];

  @override
  Widget build(BuildContext context) => PopScope(
    // Turn the camera off as soon as the user leaves by any route (back button,
    // system back, swipe), not after the page transition ends.
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _leave();
    },
    child: Scaffold(
      key: const ValueKey('profile-qr-page'),
      backgroundColor: SovoHues.skyDusk,
      body: Stack(
        children: [
          const Positioned.fill(
            child: SkyBackdrop(scene: SkyScene.chat, waveHeight: 0),
          ),
          SafeArea(
            child: Column(
              children: [
                IconButtonTheme(
                  data: IconButtonThemeData(style: skyBarButtonStyle),
                  child: Padding(
                    padding: const EdgeInsets.all(SocoTokens.space1),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: tr(context, 'common.back'),
                          onPressed: () => Navigator.pop(context),
                          icon: const AppIcon(LucideIcons.chevronLeft),
                        ),
                        Expanded(
                          child: Text(
                            tr(context, 'qr.title'),
                            style: const TextStyle(
                              color: SkyColors.ink,
                              fontSize: SocoTokens.section,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      SocoTokens.space6,
                      SocoTokens.space2,
                      SocoTokens.space6,
                      SocoTokens.space6,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: SocoTokens.space2,
                          children: [
                            _mode('mine', tr(context, 'qr.mine')),
                            _mode('scan', tr(context, 'qr.scan')),
                          ],
                        ),
                        const SizedBox(height: SocoTokens.space4),
                        ...mode == 'mine' ? _mine(context) : _scan(context),
                        if (messageKey.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(
                              top: SocoTokens.space3,
                            ),
                            padding: const EdgeInsets.all(SocoTokens.space3),
                            decoration: BoxDecoration(
                              color: SkyColors.glassStrong,
                              borderRadius: BorderRadius.circular(
                                SocoTokens.radiusMd,
                              ),
                            ),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                tr(context, messageKey),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: SkyColors.ink),
                              ),
                            ),
                          ),
                      ],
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
