import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import '../core/widgets/app_icon.dart';
import '../features/chat/data/sovi_stickers.dart';
import '../features/chat/models/contact_card_link.dart';
import '../features/chat/presentation/widgets/soco_voice_recorder_controls.dart';
import '../localization.dart';
import '../core/theme/sovo_colors.dart';
import '../core/theme/soco_tokens.dart';

const giphyApiKey = String.fromEnvironment('GIPHY_API_KEY');
bool isGiphyMedia(String value) {
  final url = Uri.tryParse(value);
  return url != null &&
      url.scheme == 'https' &&
      url.userInfo.isEmpty &&
      !url.hasPort &&
      RegExp(r'^(?:media[0-9]*|i)\.giphy\.com$').hasMatch(url.host) &&
      url.path.endsWith('.gif');
}

String conversationMessagePreview(String text, {bool reply = false}) {
  final value = text.trim();
  if (contactCardUsername(value) != null) {
    return reply ? '[Danh thiếp]' : 'Đã gửi một danh thiếp';
  }
  if (RegExp(r'\s').hasMatch(value) || !isGiphyMedia(value)) return text;
  return reply ? '[Sticker]' : 'Đã gửi một sticker';
}

/// The latest message of a room in the app language. The server sends fixed
/// text for cards and for attachments without a caption.
String roomMessagePreview(BuildContext context, String text) {
  final value = text.trim();
  final key = switch (value) {
    '[Sticker]' => 'chat.composerMenu.sticker',
    '[Ảnh]' => 'chat.composerMenu.media',
    '[Video]' => 'chat.info.video',
    '[Âm thanh]' => 'chat.voiceRecord.title',
    '[Tệp]' => 'chat.composerMenu.file',
    'Trip card' => 'chatx.tripCard',
    'Location' => 'chatx.currentLocation',
    'Live location' => 'chatx.liveLocation',
    'Contact card' => 'chat.composerMenu.contact',
    _ when contactCardUsername(value) != null => 'chat.composerMenu.contact',
    _ when !RegExp(r'\s').hasMatch(value) && isGiphyMedia(value) =>
      'chat.composerMenu.sticker',
    _ => null,
  };
  return key == null ? text : tr(context, key);
}

// Matches frontend/src/features/chat/utils/chatEmojiCatalog.ts.
const chatStickerLabels = <String, String>{
  '😀': 'Cười',
  '😃': 'Cười tươi',
  '😄': 'Vui vẻ',
  '😁': 'Cười rạng rỡ',
  '😆': 'Cười lớn',
  '😅': 'Cười trừ',
  '🤣': 'Cười lăn',
  '😂': 'Haha',
  '🙂': 'Mỉm cười',
  '😊': 'Hạnh phúc',
  '😇': 'Thiên thần',
  '🥰': 'Yêu thương',
  '😍': 'Mắt trái tim',
  '😘': 'Hôn',
  '😋': 'Ngon miệng',
  '😜': 'Nháy mắt',
  '🤪': 'Tinh nghịch',
  '😎': 'Ngầu',
  '🤩': 'Thích thú',
  '🥳': 'Ăn mừng',
  '😏': 'Cười nhếch',
  '😒': 'Không hài lòng',
  '😔': 'Buồn',
  '😢': 'Khóc',
  '😭': 'Khóc lớn',
  '😤': 'Bực mình',
  '😡': 'Tức giận',
  '😱': 'Sợ hãi',
  '😮': 'Bất ngờ',
  '😲': 'Ngạc nhiên',
  '🥺': 'Năn nỉ',
  '🤔': 'Suy nghĩ',
  '🫢': 'Che miệng',
  '🤗': 'Ôm',
  '😴': 'Buồn ngủ',
  '🤯': 'Bùng nổ',
  '👍': 'Thích',
  '👎': 'Không thích',
  '👏': 'Vỗ tay',
  '🙌': 'Giơ tay vui mừng',
  '👋': 'Vẫy tay',
  '👌': 'OK',
  '✌️': 'Chiến thắng',
  '🤞': 'Chúc may mắn',
  '🤟': 'Yêu bạn',
  '🤘': 'Rock',
  '🤝': 'Bắt tay',
  '🙏': 'Cảm ơn',
  '💪': 'Mạnh mẽ',
  '👀': 'Đôi mắt',
  '💋': 'Dấu hôn',
  '🫶': 'Tạo hình trái tim',
  '❤️': 'Yêu thích',
  '🩷': 'Tim hồng',
  '🧡': 'Tim cam',
  '💛': 'Tim vàng',
  '💚': 'Tim xanh lá',
  '💙': 'Tim xanh dương',
  '💜': 'Tim tím',
  '🖤': 'Tim đen',
  '🤍': 'Tim trắng',
  '💔': 'Tan vỡ',
  '💕': 'Hai trái tim',
  '💖': 'Tim lấp lánh',
  '💘': 'Mũi tên tình yêu',
  '💯': 'Một trăm điểm',
  '🐶': 'Chó',
  '🐱': 'Mèo',
  '🐭': 'Chuột',
  '🐰': 'Thỏ',
  '🦊': 'Cáo',
  '🐻': 'Gấu',
  '🐼': 'Gấu trúc',
  '🐨': 'Gấu koala',
  '🐯': 'Hổ',
  '🦁': 'Sư tử',
  '🐸': 'Ếch',
  '🐷': 'Heo',
  '🐧': 'Chim cánh cụt',
  '🦄': 'Kỳ lân',
  '🐝': 'Ong',
  '🦋': 'Bướm',
  '🍎': 'Táo',
  '🍓': 'Dâu tây',
  '🍉': 'Dưa hấu',
  '🍌': 'Chuối',
  '🍔': 'Burger',
  '🍟': 'Khoai tây chiên',
  '🍕': 'Pizza',
  '🍣': 'Sushi',
  '🍜': 'Mì',
  '🍰': 'Bánh ngọt',
  '🎂': 'Bánh sinh nhật',
  '🍩': 'Bánh vòng',
  '☕': 'Cà phê',
  '🧋': 'Trà sữa',
  '🍺': 'Bia',
  '🥂': 'Cụng ly',
  '🎉': 'Chúc mừng',
  '🎊': 'Pháo giấy',
  '🎁': 'Quà tặng',
  '🎈': 'Bóng bay',
  '🏆': 'Cúp',
  '⚽': 'Bóng đá',
  '🏀': 'Bóng rổ',
  '🎮': 'Trò chơi',
  '🎵': 'Âm nhạc',
  '🎸': 'Đàn guitar',
  '🎨': 'Hội họa',
  '🚀': 'Tên lửa',
  '✨': 'Lấp lánh',
  '🔥': 'Bùng cháy',
  '⭐': 'Ngôi sao',
  '🌈': 'Cầu vồng',
  '✅': 'Đồng ý',
  '❌': 'Không',
  '❗': 'Chú ý',
  '❓': 'Câu hỏi',
  '💡': 'Ý tưởng',
  '💬': 'Trò chuyện',
  '🔔': 'Thông báo',
  '📌': 'Ghim',
  '📅': 'Lịch',
  '📷': 'Máy ảnh',
  '💻': 'Máy tính',
  '📱': 'Điện thoại',
  '🔒': 'Khóa',
  '💎': 'Kim cương',
  '☀️': 'Mặt trời',
  '🌙': 'Mặt trăng',
};
final chatStickers = chatStickerLabels.keys.toList(growable: false);
Future<Uint8List> createStickerPng(String emoji) async {
  if (!chatStickers.contains(emoji)) {
    throw ArgumentError('Sticker không hợp lệ');
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final painter = TextPainter(
    text: TextSpan(
      text: emoji,
      style: const TextStyle(
        fontSize: 180,
        fontFamilyFallback: [
          'Apple Color Emoji',
          'Noto Color Emoji',
          'Segoe UI Emoji',
        ],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(
    canvas,
    Offset((256 - painter.width) / 2, (256 - painter.height) / 2),
  );
  painter.dispose();
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(256, 256);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Không tạo được sticker');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Emoji / Sticker / GIF switcher shared by the composer panels. Picking
/// another tab pops the sheet with `@tab:<name>` so the caller can reopen it.
class ComposerPanelTabs extends StatelessWidget {
  const ComposerPanelTabs({super.key, required this.current});
  final String current;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final tab in const [
          ('emoji', 'Emoji'),
          ('sticker', 'Sticker'),
          ('gif', 'GIF'),
        ])
          ChoiceChip(
            label: Text(tab.$2),
            selected: tab.$1 == current,
            onSelected: tab.$1 == current
                ? null
                : (_) => Navigator.pop(context, '@tab:${tab.$1}'),
          ),
      ],
    ),
  );
}

Future<String?> showStickerPicker(
  BuildContext context, {
  Future<List<StickerPack>> Function()? loadPacks,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _StickerPicker(loadPacks: loadPacks),
);

class _StickerPicker extends StatefulWidget {
  const _StickerPicker({this.loadPacks});
  final Future<List<StickerPack>> Function()? loadPacks;
  @override
  State<_StickerPicker> createState() => _StickerPickerState();
}

class _StickerPickerState extends State<_StickerPicker> {
  String query = '';
  String selectedPack = 'all';
  String kindFilter = 'all';
  bool? memeCaptionVi;
  List<StickerPack> packs = defaultStickerPacks;

  @override
  void initState() {
    super.initState();
    final loader = widget.loadPacks;
    if (loader != null) {
      loader().then((loaded) {
        if (!mounted || loaded.isEmpty) return;
        setState(() => packs = loaded);
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final localeCode = Localizations.localeOf(context).languageCode;
    final useMemeVi = memeCaptionVi ?? localeCode == 'vi';
    final catalogItems = packs
        .where((pack) => selectedPack == 'all' || pack.slug == selectedPack)
        .expand((pack) => pack.stickers)
        .where(
          (item) =>
              (kindFilter == 'all' || item.kind == kindFilter) &&
              item.matches(query),
        )
        .toList();
    final hasMemes =
        kindFilter != 'sticker' && catalogItems.any((item) => item.memeViUrl != null);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .78,
          child: CustomScrollView(
            slivers: [
              SliverList.list(
                children: [
                  const ComposerPanelTabs(current: 'sticker'),
                  SizedBox(
                    height: SocoTokens.touch,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: SocoTokens.space3,
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: SocoTokens.space1),
                          child: ChoiceChip(
                            label: Text(tr(context, 'chat.sticker.allPacks')),
                            selected: selectedPack == 'all',
                            onSelected: (_) =>
                                setState(() => selectedPack = 'all'),
                          ),
                        ),
                        for (final pack in packs)
                          Padding(
                            padding:
                                const EdgeInsets.only(right: SocoTokens.space1),
                            child: ChoiceChip(
                              avatar: stickerAssetPath(pack.coverUrl) != null
                                  ? Image.asset(
                                      stickerAssetPath(pack.coverUrl)!,
                                      fit: BoxFit.contain,
                                    )
                                  : null,
                              label: Text(pack.nameFor(localeCode)),
                              selected: selectedPack == pack.slug,
                              onSelected: (_) =>
                                  setState(() => selectedPack = pack.slug),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SocoTokens.space3,
                      SocoTokens.space2,
                      SocoTokens.space3,
                      SocoTokens.space1,
                    ),
                    child: Wrap(
                      spacing: SocoTokens.space2,
                      runSpacing: SocoTokens.space1,
                      children: [
                        for (final option in [
                          ('all', tr(context, 'chat.sticker.all')),
                          ('sticker', tr(context, 'chat.sticker.stickers')),
                          ('meme', tr(context, 'chat.sticker.memes')),
                        ])
                          ChoiceChip(
                            label: Text(option.$2),
                            selected: kindFilter == option.$1,
                            onSelected: (_) =>
                                setState(() => kindFilter = option.$1),
                          ),
                        if (hasMemes)
                          ChoiceChip(
                            label: Text(
                              useMemeVi
                                  ? tr(context, 'chat.sticker.captionVi')
                                  : tr(context, 'chat.sticker.clean'),
                            ),
                            selected: useMemeVi,
                            onSelected: (_) =>
                                setState(() => memeCaptionVi = !useMemeVi),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(SocoTokens.space3),
                    child: TextField(
                      onChanged: (value) => setState(() => query = value.trim()),
                      decoration: InputDecoration(
                        prefixIcon: const AppIcon(LucideIcons.search),
                        hintText: tr(context, 'chat.sticker.search'),
                      ),
                    ),
                  ),
                  if (catalogItems.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(SocoTokens.space3),
                      child: Text(tr(context, 'chat.sticker.empty')),
                    ),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.all(SocoTokens.space3),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: SocoTokens.space2,
                    crossAxisSpacing: SocoTokens.space2,
                  ),
                  itemCount: catalogItems.length,
                  itemBuilder: (context, index) {
                    final item = catalogItems[index];
                    final label = item.labelFor(localeCode);
                    final url = item.imageFor(memeCaptionVi: useMemeVi);
                    final asset = stickerAssetPath(url);
                    final selection = asset != null ? 'asset:$asset' : 'url:$url';
                    return Semantics(
                      button: true,
                      label: label,
                      child: InkWell(
                        key: ValueKey('sticker-${item.slug}'),
                        borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                        onTap: () => Navigator.pop(context, selection),
                        child: Padding(
                          padding: const EdgeInsets.all(SocoTokens.space1),
                          child: asset != null
                              ? Image.asset(
                                  asset,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => const AppIcon(
                                    LucideIcons.imageOff,
                                  ),
                                )
                              : Image.network(
                                  url,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, _, _) => const AppIcon(
                                    LucideIcons.imageOff,
                                  ),
                                ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> showGiphyPicker(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _GiphyPicker(),
    );

class _GiphyPicker extends StatefulWidget {
  const _GiphyPicker();
  @override
  State<_GiphyPicker> createState() => _GiphyPickerState();
}

class _GiphyPickerState extends State<_GiphyPicker> {
  final query = TextEditingController();
  String kind = 'stickers', error = '';
  List<Map<String, String>> items = [];
  bool loading = false;
  Timer? debounce;
  int revision = 0;
  final client = http.Client();
  @override
  void initState() {
    super.initState();
    if (giphyApiKey.isNotEmpty) _load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    revision++;
    client.close();
    query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (giphyApiKey.isEmpty) return;
    final id = ++revision;
    setState(() {
      loading = true;
      error = '';
      items = [];
    });
    try {
      final q = query.text.trim();
      final uri = Uri.https(
        'api.giphy.com',
        '/v1/$kind/${q.isEmpty ? 'trending' : 'search'}',
        {
          'api_key': giphyApiKey,
          'limit': '24',
          'rating': 'g',
          'lang': 'vi',
          if (q.isNotEmpty) 'q': q,
        },
      );
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw StateError('Không tải được GIPHY. Thử lại sau.');
      }
      final data = jsonDecode(response.body);
      final results = <Map<String, String>>[];
      for (final item in (data['data'] as List? ?? [])) {
        final images = item['images'];
        final preview = images?['fixed_width_small']?['url']?.toString() ?? '';
        final url = images?['original']?['url']?.toString() ?? '';
        if (isGiphyMedia(preview) && isGiphyMedia(url)) {
          results.add({
            'preview': preview,
            'url': url,
            'title': item['title']?.toString() ?? 'GIPHY',
          });
        }
      }
      if (mounted && id == revision) setState(() => items = results);
    } catch (_) {
      if (mounted && id == revision) {
        setState(() => error = 'Không tải được GIPHY. Vui lòng thử lại.');
      }
    } finally {
      if (mounted && id == revision) setState(() => loading = false);
    }
  }

  void _search() {
    revision++;
    debounce?.cancel();
    setState(() {
      items = [];
      loading = true;
    });
    debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .78,
        child: Column(
          children: [
            const ComposerPanelTabs(current: 'gif'),
            if (giphyApiKey.isEmpty)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          LucideIcons.film,
                          size: 56,
                          color: context.sovo.text2,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          tr(context, 'chat.giphyMissing'),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final type in ['stickers', 'gifs'])
                    ChoiceChip(
                      label: Text(type == 'gifs' ? 'GIF' : 'Sticker động'),
                      selected: kind == type,
                      onSelected: (_) {
                        setState(() => kind = type);
                        _search();
                      },
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: query,
                  onChanged: (_) => _search(),
                  decoration: const InputDecoration(
                    prefixIcon: AppIcon(LucideIcons.search),
                    hintText: 'Tìm GIF hoặc sticker...',
                  ),
                ),
              ),
              if (loading) const LinearProgressIndicator(),
              if (error.isNotEmpty)
                TextButton(onPressed: _load, child: Text('$error · Thử lại')),
              if (!loading && error.isEmpty && items.isEmpty)
                const Text('Không tìm thấy kết quả.'),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: items.length,
                  itemBuilder: (ctx, i) => InkWell(
                    onTap: () => Navigator.pop(context, items[i]['url']),
                    child: Image.network(
                      items[i]['preview']!,
                      fit: BoxFit.contain,
                      semanticLabel: items[i]['title'],
                      errorBuilder: (_, _, _) =>
                          const AppIcon(LucideIcons.imageOff),
                    ),
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                'Powered by GIPHY',
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  color: context.sovo.text2,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Wrap PCM16 mono at 16 kHz into a portable WAV container.
Uint8List pcmVoiceWav(Uint8List pcm) {
  if (pcm.isEmpty || pcm.length.isOdd || pcm.length > 16000 * 2 * 120) {
    throw ArgumentError('Bản ghi không hợp lệ');
  }
  final bytes = Uint8List(44 + pcm.length);
  final data = ByteData.sublistView(bytes);
  void tag(int offset, String value) =>
      bytes.setRange(offset, offset + value.length, ascii.encode(value));
  tag(0, 'RIFF');
  data.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 16000, Endian.little);
  data.setUint32(28, 32000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, pcm.length, Endian.little);
  bytes.setRange(44, bytes.length, pcm);
  return bytes;
}

Future<Uint8List?> showVoiceRecorder(BuildContext context) =>
    showModalBottomSheet<Uint8List>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => const _VoiceRecorder(),
    );

class _VoiceRecorder extends StatefulWidget {
  const _VoiceRecorder();
  @override
  State<_VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<_VoiceRecorder>
    with WidgetsBindingObserver {
  final recorder = AudioRecorder();
  final player = AudioPlayer();
  final bytes = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? subscription;
  StreamSubscription<void>? previewComplete;
  Timer? clock;
  int seconds = 0;
  bool recording = false, busy = false, playing = false;
  Uint8List? wav;
  VoiceRecorderFailure? failure;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    previewComplete = player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => playing = false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && recording) unawaited(_stop());
  }

  Future<void> _start() async {
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      if (!await recorder.hasPermission()) {
        if (mounted) {
          setState(() => failure = VoiceRecorderFailure.permission);
        }
        return;
      }
      if (!mounted) return;
      if (!await recorder.isEncoderSupported(AudioEncoder.pcm16bits)) {
        if (mounted) {
          setState(() => failure = VoiceRecorderFailure.unsupported);
        }
        return;
      }
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      if (!mounted) {
        await recorder.stop();
        return;
      }
      bytes.clear();
      seconds = 0;
      subscription = stream.listen(
        (chunk) {
          if (bytes.length + chunk.length <= 16000 * 2 * 120) {
            bytes.add(chunk);
          } else {
            unawaited(_stop());
          }
        },
        onError: (Object e) {
          if (mounted) {
            setState(() => failure = VoiceRecorderFailure.interrupted);
          }
          unawaited(_stop());
        },
      );
      setState(() {
        recording = true;
        wav = null;
      });
      clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => seconds++);
        if (seconds >= 120) unawaited(_stop());
      });
    } catch (_) {
      if (mounted) {
        setState(() => failure = VoiceRecorderFailure.recording);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _stop() async {
    if (!recording || busy) return;
    setState(() => busy = true);
    clock?.cancel();
    try {
      await recorder.stop();
      await subscription?.cancel();
      subscription = null;
      final pcm = bytes.takeBytes();
      if (mounted) setState(() => wav = pcmVoiceWav(pcm));
    } catch (_) {
      if (mounted) {
        setState(() => failure = VoiceRecorderFailure.recording);
      }
    } finally {
      if (mounted) {
        setState(() {
          recording = false;
          busy = false;
        });
      }
    }
  }

  Future<void> _preview() async {
    try {
      if (playing) {
        await player.stop();
        if (mounted) setState(() => playing = false);
        return;
      }
      final data = wav;
      if (data == null) return;
      await player.play(BytesSource(data, mimeType: 'audio/wav'));
      if (mounted) setState(() => playing = true);
    } catch (_) {
      if (mounted) {
        setState(() => failure = VoiceRecorderFailure.playback);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(previewComplete?.cancel() ?? Future<void>.value());
    clock?.cancel();
    unawaited(subscription?.cancel() ?? Future<void>.value());
    unawaited(recorder.dispose());
    unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !recording && !busy,
    child: SocoVoiceRecorderControls(
      recording: recording,
      busy: busy,
      playing: playing,
      hasRecording: wav != null,
      seconds: seconds,
      failure: failure,
      statusIcon: AppIcon(
        recording ? LucideIcons.mic : LucideIcons.audioLines,
        size: 48,
        color: recording ? Colors.red : context.sovo.accent,
      ),
      startIcon: const AppIcon(LucideIcons.mic),
      stopIcon: const AppIcon(LucideIcons.circleStop),
      onStart: _start,
      onStop: _stop,
      onPreview: _preview,
      onAttach: () => Navigator.pop(context, wav),
      onRetake: () async {
        await player.stop();
        if (mounted) {
          setState(() {
            wav = null;
            playing = false;
            seconds = 0;
          });
        }
      },
      onCancel: () => Navigator.pop(context),
    ),
  );
}

class ChatAudioAttachment extends StatefulWidget {
  const ChatAudioAttachment({super.key, required this.url, this.name});
  final String url;
  final String? name;
  @override
  State<ChatAudioAttachment> createState() => _ChatAudioAttachmentState();
}

/// MSG-006: playback speeds offered for voice messages, in tap order.
const voicePlaybackRates = <double>[1, 1.5, 2];

double nextVoicePlaybackRate(double current) {
  final index = voicePlaybackRates.indexOf(current);
  return voicePlaybackRates[(index + 1) % voicePlaybackRates.length];
}

String voicePlaybackRateLabel(double rate) =>
    '${rate == rate.roundToDouble() ? rate.toInt() : rate}×';

class _ChatAudioAttachmentState extends State<ChatAudioAttachment> {
  AudioPlayer? player;
  StreamSubscription<void>? completion;
  StreamSubscription<Duration>? positionSub, durationSub;
  Duration position = Duration.zero, duration = Duration.zero;
  double? dragProgress;
  double rate = 1;

  Future<void> _seek(double value) async {
    try {
      await player?.seek(duration * value);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'chat.voicePlaybackUnavailable'))),
        );
      }
    } finally {
      if (mounted) setState(() => dragProgress = null);
    }
  }

  String _clock(Duration time) =>
      '${time.inMinutes}:${time.inSeconds.remainder(60).toString().padLeft(2, '0')}';
  bool playing = false, busy = false;

  void _listen(AudioPlayer p) {
    positionSub ??= p.onPositionChanged.listen((value) {
      if (mounted) setState(() => position = value);
    });
    durationSub ??= p.onDurationChanged.listen((value) {
      if (mounted) setState(() => duration = value);
    });
  }

  Future<void> _cycleRate() async {
    final next = nextVoicePlaybackRate(rate);
    setState(() => rate = next);
    try {
      await player?.setPlaybackRate(next);
    } catch (_) {
      /* Some platforms ignore playback rate; the label stays as chosen. */
    }
  }

  Future<void> _toggle() async {
    if (busy) return;
    final uri = Uri.tryParse(widget.url);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) return;
    setState(() => busy = true);
    try {
      final p = player ??= AudioPlayer();
      completion ??= p.onPlayerComplete.listen((_) {
        if (mounted) {
          setState(() {
            playing = false;
            position = Duration.zero;
          });
        }
      });
      _listen(p);
      if (playing) {
        await p.pause();
        if (mounted) setState(() => playing = false);
      } else {
        if (p.state == PlayerState.paused) {
          await p.resume();
        } else {
          await p.play(UrlSource(widget.url));
        }
        if (rate != 1) await p.setPlaybackRate(rate);
        if (mounted) setState(() => playing = true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr(context, 'chat.voicePlaybackUnavailable'))),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    unawaited(completion?.cancel() ?? Future<void>.value());
    unawaited(positionSub?.cancel() ?? Future<void>.value());
    unawaited(durationSub?.cancel() ?? Future<void>.value());
    unawaited(player?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = tr(
      context,
      playing ? 'chat.voicePlaybackPause' : 'chat.voicePlaybackPlay',
    );
    final name = widget.name?.trim();
    final button = _playbackButton(context, colors, title, name);
    if (!playing &&
        player?.state != PlayerState.paused &&
        position == Duration.zero) {
      return button;
    }
    final progress = duration.inMilliseconds <= 0
        ? null
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final rateLabel = voicePlaybackRateLabel(rate);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        button,
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: tr(context, 'chat.voicePlaybackProgress'),
                child: SizedBox(
                  height: 48,
                  child: progress == null
                      ? const Center(
                          child: LinearProgressIndicator(minHeight: 4),
                        )
                      : SliderTheme(
                          data: SliderTheme.of(
                            context,
                          ).copyWith(trackHeight: 4),
                          child: Slider(
                            key: const ValueKey('chat-audio-progress'),
                            value: dragProgress ?? progress,
                            onChanged: (v) => setState(() => dragProgress = v),
                            onChangeEnd: _seek,
                            semanticFormatterCallback: (v) =>
                                _clock(duration * v),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Semantics(
              button: true,
              label: tr(
                context,
                'chat.voicePlaybackSpeed',
              ).replaceAll('{rate}', rateLabel),
              excludeSemantics: true,
              child: TextButton(
                key: const ValueKey('chat-audio-speed'),
                onPressed: _cycleRate,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(rateLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _playbackButton(
    BuildContext context,
    ColorScheme colors,
    String title,
    String? name,
  ) {
    return OutlinedButton(
      key: const ValueKey('chat-audio-playback'),
      onPressed: busy ? null : _toggle,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        backgroundColor: colors.surfaceContainerLow,
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(playing ? LucideIcons.pause : LucideIcons.play, size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      for (final height in const [
                        6,
                        12,
                        8,
                        16,
                        20,
                        10,
                        6,
                        14,
                        18,
                        8,
                        12,
                        6,
                        16,
                        10,
                        4,
                      ])
                        Container(
                          width: 3,
                          height: height.toDouble(),
                          margin: const EdgeInsets.only(right: 2),
                          color: colors.primary,
                        ),
                      if (duration > Duration.zero)
                        Text(
                          '${_clock(dragProgress == null ? position : duration * dragProgress!)} / ${_clock(duration)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (name != null && name.isNotEmpty)
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
