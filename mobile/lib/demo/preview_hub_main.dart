import 'dart:async';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart';

import '../api.dart';
import '../auth_screen.dart';
import '../chat_screen.dart';
import '../demo.dart';
import '../feed_screen.dart';
import '../feed_story_create_sheet.dart';
import '../localization.dart';
import '../state/app_providers.dart';
import '../theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Demo data only: never let a release or profile build start from here.
  if (!kDebugMode) {
    throw StateError('Preview hub requires a debug build.');
  }
  final api = _PreviewApi();
  api.session = null;
  runApp(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(
        title: 'ChatNet Mobile Preview',
        debugShowCheckedModeBanner: false,
        theme: buildSocoTheme(),
        home: _PreviewHub(api: api),
      ),
    ),
  );
}

/// Fake login and in-memory social data. No cloud account is used.
class _PreviewApi extends DemoApi {
  _PreviewApi() {
    demoSession = Map<String, dynamic>.from(session!);
  }
  late final Json demoSession;

  @override
  Future<void> authenticate(Json value) async {
    session = value;
    generation++;
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/auth/login') {
      if (body?['email'] != 'demo@soco.local' ||
          body?['password'] != 'soco-demo') {
        throw const ApiError(
          'Dùng demo@soco.local / soco-demo để xem trước.',
          401,
        );
      }
      return demoSession;
    }
    if (method == 'POST' &&
        (path == '/api/auth/email/start' ||
            path == '/api/auth/register/start' ||
            path == '/api/auth/email/resend')) {
      return {
        'verificationToken': 'preview-otp',
        'emailMasked': 'd***@soco.local',
        'expiresInSeconds': 300,
        'resendAfterSeconds': 30,
      };
    }
    if (method == 'POST' && path == '/api/auth/email/verify') {
      if (body?['code'] != '123456') {
        throw const ApiError('Mã demo hợp lệ là 123456.', 400);
      }
      return demoSession;
    }
    return super.request(method, path, body);
  }
}

enum _Scene { login, feed, chat, call }

class _PreviewHub extends StatefulWidget {
  const _PreviewHub({required this.api});
  final _PreviewApi api;
  @override
  State<_PreviewHub> createState() => _PreviewHubState();
}

class _PreviewHubState extends State<_PreviewHub> {
  _Scene scene = _Scene.login;
  String selected = 'login';
  int createPostRequest = 0;
  BuildContext? phonePageContext;
  String callName = 'Linh Nguyễn';

  void enterDemo() {
    widget.api.session = Map<String, dynamic>.from(widget.api.demoSession);
    setState(() {
      scene = _Scene.feed;
      selected = 'feed';
      createPostRequest = 0;
    });
  }

  void showLogin() {
    widget.api.session = null;
    setState(() {
      scene = _Scene.login;
      selected = 'login';
    });
  }

  void showChat() {
    enterDemo();
    setState(() {
      scene = _Scene.chat;
      selected = 'chat';
    });
  }

  void showCall([String? name]) {
    widget.api.session = Map<String, dynamic>.from(widget.api.demoSession);
    setState(() {
      scene = _Scene.call;
      selected = 'call';
      callName = name?.trim().isNotEmpty == true ? name! : 'Linh Nguyễn';
    });
  }

  void showPostComposer() {
    widget.api.session = Map<String, dynamic>.from(widget.api.demoSession);
    setState(() {
      scene = _Scene.feed;
      selected = 'post';
      createPostRequest = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => createPostRequest++);
    });
  }

  void showStoryComposer() {
    widget.api.session = Map<String, dynamic>.from(widget.api.demoSession);
    setState(() {
      scene = _Scene.feed;
      selected = 'story';
      createPostRequest = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: phonePageContext ?? context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => FeedStoryCreateSheet(
          onCreateMedia: publishStoryMedia,
          onCreateText: publishStoryText,
        ),
      );
    });
  }

  Future<bool> publishStoryMedia(PlatformFile file) async {
    try {
      final bytes = await file.readAsBytes();
      final media = await widget.api.upload(
        'story',
        file.name,
        lookupMimeType(file.name) ?? 'application/octet-stream',
        bytes,
      );
      await widget.api.request('POST', '/api/stories', {'attachment': media});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> publishStoryText(String text, String background) async {
    try {
      await widget.api.request('POST', '/api/stories', {
        'text': text,
        'background': background,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFEFF2F8),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 5),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: socoGradient,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.smartphone_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ChatNet · Mobile Preview',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '390 × 844 · Dữ liệu demo',
                          style: TextStyle(fontSize: 11, color: socoMuted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.circle, color: Color(0xFF16A34A), size: 8),
                  const SizedBox(width: 5),
                  const Text(
                    'Local',
                    style: TextStyle(fontSize: 11, color: socoMuted),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                scrollDirection: Axis.horizontal,
                children: [
                  _shortcut(
                    'login',
                    'Đăng nhập',
                    Icons.login_rounded,
                    showLogin,
                  ),
                  _shortcut(
                    'feed',
                    'Feed',
                    Icons.dynamic_feed_rounded,
                    enterDemo,
                  ),
                  _shortcut('chat', 'Tin nhắn', Icons.forum_outlined, showChat),
                  _shortcut(
                    'post',
                    'Tạo bài',
                    Icons.edit_note_rounded,
                    showPostComposer,
                  ),
                  _shortcut(
                    'story',
                    'Tạo Story',
                    Icons.auto_awesome_rounded,
                    showStoryComposer,
                  ),
                  _shortcut(
                    'call',
                    'Video call',
                    Icons.videocam_outlined,
                    showCall,
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final h = (constraints.maxHeight - 16)
                      .clamp(420.0, 886.0)
                      .toDouble();
                  return Center(
                    child: SizedBox(
                      width: h * 406 / 886,
                      height: h,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF161B25),
                          borderRadius: BorderRadius.circular(42),
                          border: Border.all(
                            color: const Color(0xFF202634),
                            width: 7,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x24111B31),
                              blurRadius: 32,
                              offset: Offset(0, 14),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(34),
                          child: Column(
                            children: [
                              if (scene != _Scene.login) _statusBar(),
                              Expanded(child: _phoneScene()),
                              Container(
                                height: 8,
                                color: scene == _Scene.call
                                    ? const Color(0xFF101827)
                                    : Colors.white,
                                alignment: Alignment.center,
                                child: Container(
                                  width: 92,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: scene == _Scene.call
                                        ? Colors.white70
                                        : const Color(0xFF111827),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(14, 3, 14, 8),
              child: Text(
                'DemoApi: demo@soco.local / soco-demo · OTP: 123456 · Video call dùng camera cục bộ, chưa kết nối LiveKit.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: socoMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _shortcut(
    String id,
    String title,
    IconData icon,
    VoidCallback action,
  ) {
    final active = selected == id;
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: ChoiceChip(
        selected: active,
        onSelected: (_) => action(),
        avatar: Icon(icon, size: 16),
        label: Text(title),
        labelStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : socoText,
        ),
        selectedColor: socoBlue,
        backgroundColor: Colors.white,
        side: BorderSide(color: active ? socoBlue : socoLine),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        showCheckmark: false,
      ),
    );
  }

  Widget _statusBar() {
    final dark = scene == _Scene.call;
    return Container(
      height: 25,
      color: dark ? const Color(0xFF101827) : Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 17),
      child: Row(
        children: [
          Text(
            '9:41',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: dark ? Colors.white : socoNavy,
            ),
          ),
          const Spacer(),
          Icon(
            Icons.signal_cellular_alt_rounded,
            size: 13,
            color: dark ? Colors.white : socoNavy,
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.wifi_rounded,
            size: 13,
            color: dark ? Colors.white : socoNavy,
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.battery_full_rounded,
            size: 14,
            color: dark ? Colors.white : socoNavy,
          ),
        ],
      ),
    );
  }

  Widget _phoneScene() {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildSocoTheme(),
      home: Builder(
        builder: (phoneContext) {
          phonePageContext = phoneContext;
          return _phoneScenePage();
        },
      ),
    );
  }

  Widget _phoneScenePage() {
    switch (scene) {
      case _Scene.login:
        return UiTranslations(
          messages: uiSourceMessages,
          locale: 'vi',
          child: AuthScreen(
            api: widget.api,
            onAuthenticated: enterDemo,
            onDemo: enterDemo,
          ),
        );
      case _Scene.feed:
        return UiTranslations(
          messages: uiSourceMessages,
          locale: 'vi',
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: 48,
              title: const Text('Bảng tin'),
              actions: [
                IconButton(
                  tooltip: 'Tạo Story',
                  onPressed: showStoryComposer,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
                IconButton(
                  tooltip: 'Tạo bài viết',
                  onPressed: showPostComposer,
                  icon: const Icon(Icons.edit_square),
                ),
              ],
            ),
            body: FeedScreen(
              api: widget.api,
              query: '',
              createRequest: createPostRequest,
            ),
          ),
        );
      case _Scene.chat:
        return UiTranslations(
          messages: uiSourceMessages,
          locale: 'vi',
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: 48,
              title: const Text('Tin nhắn'),
              actions: [
                IconButton(
                  tooltip: 'Gọi video',
                  onPressed: () => showCall('Linh Nguyễn'),
                  icon: const Icon(Icons.videocam_outlined),
                ),
              ],
            ),
            body: ChatScreen(
              api: widget.api,
              query: '',
              onConversationChanged: (_) {},
            ),
          ),
        );
      case _Scene.call:
        return _VideoCallPreview(name: callName, onEnd: showChat);
    }
  }
}

class _VideoCallPreview extends StatefulWidget {
  const _VideoCallPreview({required this.name, required this.onEnd});
  final String name;
  final VoidCallback onEnd;
  @override
  State<_VideoCallPreview> createState() => _VideoCallPreviewState();
}

class _VideoCallPreviewState extends State<_VideoCallPreview> {
  bool micOn = true;
  bool cameraOn = true;
  bool speakerOn = true;
  int seconds = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => seconds++);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  String get duration =>
      '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final initials = widget.name
        .trim()
        .split(RegExp(r'\s+'))
        .take(2)
        .map((p) => p.isEmpty ? '' : p.substring(0, 1))
        .join();
    return Scaffold(
      backgroundColor: const Color(0xFF101827),
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-.65, -.8),
                    radius: 1.2,
                    colors: [Color(0xFF284B83), Color(0xFF101827)],
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 49,
                        backgroundColor: const Color(0xFF344A6C),
                        child: Text(
                          initials,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        widget.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Đang chờ người tham gia · Preview',
                        style: TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 73,
              right: 13,
              child: _CameraTile(active: cameraOn),
            ),
            Positioned(
              left: 16,
              top: 12,
              right: 16,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Kết thúc preview',
                    onPressed: widget.onEnd,
                    style: IconButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white12,
                    ),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 7),
                  const Icon(
                    Icons.lock_outline_rounded,
                    color: Color(0xFF63E6BE),
                    size: 17,
                  ),
                  const SizedBox(width: 7),
                  const Text(
                    'SOVO VIDEO CALL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    duration,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: Column(
                children: [
                  const Text(
                    'Camera và micro chỉ chạy trong bản preview này.',
                    style: TextStyle(color: Colors.white60, fontSize: 10),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xE20D1728),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _CallControl(
                          icon: micOn
                              ? Icons.mic_rounded
                              : Icons.mic_off_rounded,
                          label: micOn ? 'Mic' : 'Mic tắt',
                          active: micOn,
                          onTap: () => setState(() => micOn = !micOn),
                        ),
                        _CallControl(
                          icon: cameraOn
                              ? Icons.videocam_rounded
                              : Icons.videocam_off_rounded,
                          label: cameraOn ? 'Camera' : 'Cam tắt',
                          active: cameraOn,
                          onTap: () => setState(() => cameraOn = !cameraOn),
                        ),
                        _CallControl(
                          icon: speakerOn
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          label: speakerOn ? 'Loa' : 'Im lặng',
                          active: speakerOn,
                          onTap: () => setState(() => speakerOn = !speakerOn),
                        ),
                        _CallControl(
                          icon: Icons.call_end_rounded,
                          label: 'Kết thúc',
                          danger: true,
                          onTap: widget.onEnd,
                        ),
                      ],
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

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger
        ? const Color(0xFFDA3455)
        : active
        ? const Color(0xFF2563EB)
        : Colors.white12;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: SizedBox(
        width: 68,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: color,
              child: Icon(icon, color: Colors.white, size: 19),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraTile extends StatefulWidget {
  const _CameraTile({required this.active});
  final bool active;
  @override
  State<_CameraTile> createState() => _CameraTileState();
}

class _CameraTileState extends State<_CameraTile> {
  static int nextId = 0;
  late final String viewType = 'chatnet-local-camera-${nextId++}';
  html.VideoElement? video;
  html.MediaStream? stream;
  String? error;
  bool requesting = false;

  @override
  void initState() {
    super.initState();
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int id) {
      final element = html.VideoElement()
        ..autoplay = true
        ..muted = true
        ..setAttribute('playsinline', 'true')
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'cover'
        ..style.backgroundColor = '#172235';
      video = element;
      return element;
    });
  }

  @override
  void didUpdateWidget(covariant _CameraTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      unawaited(startCamera());
    } else if (!widget.active && oldWidget.active) {
      stopCamera();
    }
  }

  Future<void> startCamera() async {
    if (!widget.active || requesting || stream != null) return;
    requesting = true;
    if (mounted) setState(() => error = null);
    try {
      final devices = html.window.navigator.mediaDevices;
      if (devices == null) {
        throw StateError('Browser không hỗ trợ camera.');
      }
      final media = await devices.getUserMedia({
        'audio': false,
        'video': {'facingMode': 'user'},
      });
      if (!mounted || !widget.active) {
        for (final track in media.getTracks()) {
          track.stop();
        }
        return;
      }
      stream = media;
      final element = video;
      if (element == null) throw StateError('Camera view chưa sẵn sàng.');
      element.srcObject = media;
      await element.play();
    } catch (e) {
      if (mounted) setState(() => error = cameraError(e));
    } finally {
      requesting = false;
    }
  }

  void stopCamera() {
    final current = stream;
    stream = null;
    if (current != null) {
      for (final track in current.getTracks()) {
        track.stop();
      }
    }
    if (video != null) video!.srcObject = null;
  }

  @override
  void dispose() {
    stopCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: 112,
    height: 166,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: const Color(0xFF24334A),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white38, width: 1.2),
      boxShadow: const [
        BoxShadow(color: Colors.black26, blurRadius: 15, offset: Offset(0, 6)),
      ],
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (widget.active)
          HtmlElementView(
            viewType: viewType,
            onPlatformViewCreated: (_) => unawaited(startCamera()),
          )
        else
          const Center(
            child: Icon(
              Icons.videocam_off_rounded,
              color: Colors.white70,
              size: 30,
            ),
          ),
        if (error != null && widget.active)
          ColoredBox(
            color: const Color(0xDD142137),
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.no_photography_outlined,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(height: 7),
                  Text(
                    error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      height: 1.3,
                    ),
                  ),
                  TextButton(
                    onPressed: startCamera,
                    child: const Text(
                      'Thử lại',
                      style: TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const Positioned(
          left: 7,
          bottom: 6,
          child: Text(
            'Bạn',
            style: TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              shadows: [Shadow(blurRadius: 5, color: Colors.black)],
            ),
          ),
        ),
      ],
    ),
  );
}

String cameraError(Object error) {
  final message = error.toString().toLowerCase();
  if (message.contains('notallowed') || message.contains('permission')) {
    return 'Chưa được cấp quyền camera.';
  }
  if (message.contains('notfound')) return 'Không tìm thấy camera.';
  if (message.contains('notreadable')) {
    return 'Camera đang được ứng dụng khác sử dụng.';
  }
  return 'Không mở được camera. Kiểm tra thiết bị và quyền trình duyệt.';
}
