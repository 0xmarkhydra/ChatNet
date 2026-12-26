import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// A sticker or meme entry served by `/api/stickers/packs` or the built-in
/// offline Sovi pack.
class CatalogSticker {
  const CatalogSticker({
    required this.slug,
    required this.packSlug,
    required this.kind,
    required this.group,
    required this.imageUrl,
    this.memeViUrl,
    required this.labels,
    this.keywords = '',
    this.sortOrder = 0,
    this.favorite = false,
  });

  final String slug;
  final String packSlug;
  final String kind; // 'sticker' | 'meme'
  final String group;
  final String imageUrl;
  final String? memeViUrl;
  final Map<String, String> labels;
  final String keywords;
  final int sortOrder;
  final bool favorite;

  bool get isMeme => kind == 'meme';

  String labelFor(String localeCode) {
    final short = localeCode.split(RegExp('[-_]')).first;
    return labels[short] ?? labels['vi'] ?? labels['en'] ?? slug;
  }

  String imageFor({required bool memeCaptionVi}) {
    if (memeCaptionVi && memeViUrl != null && isSafeStickerUrl(memeViUrl)) {
      return memeViUrl!;
    }
    return isSafeStickerUrl(imageUrl)
        ? imageUrl
        : '/stickers/sovi/clean/$slug.webp';
  }

  bool matches(String query) {
    final needle = _normalizeSearch(query);
    if (needle.isEmpty) return true;
    final haystack = [slug, keywords, ...labels.values].join(' ');
    return _normalizeSearch(haystack).contains(needle);
  }

  static CatalogSticker? fromJson(Map<String, dynamic> json) {
    final slug = json['slug'];
    final imageUrl = json['imageUrl'];
    if (slug is! String ||
        imageUrl is! String ||
        !isSafeStickerUrl(imageUrl)) {
      return null;
    }
    final rawLabels = json['labels'];
    final labels = <String, String>{};
    if (rawLabels is Map) {
      for (final entry in rawLabels.entries) {
        if (entry.key is String && entry.value is String) {
          labels[entry.key as String] = entry.value as String;
        }
      }
    }
    final memeVi = json['memeViUrl'];
    return CatalogSticker(
      slug: slug,
      packSlug: json['packSlug'] is String ? json['packSlug'] as String : 'sovi',
      kind: json['kind'] == 'meme' ? 'meme' : 'sticker',
      group: json['group'] is String ? json['group'] as String : 'general',
      imageUrl: imageUrl,
      memeViUrl:
          memeVi is String && isSafeStickerUrl(memeVi) ? memeVi : null,
      labels: labels,
      keywords: json['keywords'] is String ? json['keywords'] as String : '',
      sortOrder: json['sortOrder'] is num ? (json['sortOrder'] as num).toInt() : 0,
      favorite: json['favorite'] == true,
    );
  }
}

class StickerPack {
  const StickerPack({
    required this.slug,
    required this.name,
    required this.coverUrl,
    required this.stickers,
  });

  final String slug;
  final Map<String, String> name;
  final String coverUrl;
  final List<CatalogSticker> stickers;

  static StickerPack? fromJson(Map<String, dynamic> json) {
    final slug = json['slug'];
    final rawStickers = json['stickers'];
    if (slug is! String || rawStickers is! List) return null;
    final nameMap = <String, String>{};
    final rawName = json['name'];
    if (rawName is Map) {
      for (final entry in rawName.entries) {
        if (entry.key is String && entry.value is String) {
          nameMap[entry.key as String] = entry.value as String;
        }
      }
    }
    final items = <CatalogSticker>[];
    for (final entry in rawStickers) {
      if (entry is Map) {
        final parsed = CatalogSticker.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (parsed != null) items.add(parsed);
      }
    }
    return StickerPack(
      slug: slug,
      name: nameMap,
      coverUrl: json['coverUrl'] is String ? json['coverUrl'] as String : '',
      stickers: items,
    );
  }
}

bool isSafeStickerUrl(String? url) {
  if (url == null || url.isEmpty) return false;
  if (url.startsWith('/stickers/') && !url.contains('..')) return true;
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      uri.host.isNotEmpty;
}

/// Maps bundled `/stickers/...` paths to Flutter asset paths.
String? stickerAssetPath(String url) {
  if (url.startsWith('/stickers/') && !url.contains('..')) {
    return 'assets$url';
  }
  return null;
}

/// Loads bytes for a selected catalog sticker (`asset:` or `url:`).
Future<Uint8List> loadCatalogStickerBytes(String selection) async {
  if (selection.startsWith('asset:')) {
    final asset = selection.substring('asset:'.length);
    if (!asset.startsWith('assets/stickers/') || asset.contains('..')) {
      throw StateError('Invalid sticker asset');
    }
    final data = await rootBundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
  if (selection.startsWith('url:')) {
    final raw = selection.substring('url:'.length);
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw StateError('Invalid sticker URL');
    }
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 || response.bodyBytes.length > 4 << 20) {
      throw StateError('Could not download sticker');
    }
    return response.bodyBytes;
  }
  throw StateError('Unsupported sticker selection');
}

/// Parses a `/api/stickers/packs` response, falling back to [soviFallbackPack].
List<StickerPack> parseStickerPacksResponse(dynamic body) {
  final map = body is String ? jsonDecode(body) : body;
  if (map is! Map || map['packs'] is! List) return const [soviFallbackPack];
  final packs = <StickerPack>[];
  for (final raw in map['packs'] as List) {
    if (raw is Map) {
      final parsed = StickerPack.fromJson(Map<String, dynamic>.from(raw));
      if (parsed != null && parsed.stickers.isNotEmpty) packs.add(parsed);
    }
  }
  return packs.isEmpty ? const [soviFallbackPack] : packs;
}

String _normalizeSearch(String input) {
  var value = input.trim().toLowerCase();
  const map = {
    'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
    'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
    'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
    'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
    'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
    'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
    'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
    'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
    'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
    'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
    'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
    'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
    'đ': 'd',
  };
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(map[ch] ?? ch);
  }
  return buffer.toString();
}

const StickerPack soviFallbackPack = StickerPack(
  slug: 'sovi',
  name: {
    'vi': 'Sovi — Sovo gốc',
    'en': 'Sovi — Sovo Originals',
    'zh': 'Sovi — Sovo 原创',
    'ja': 'Sovi — Sovo オリジナル',
    'ko': 'Sovi — Sovo 오리지널',
  },
  coverUrl: '/stickers/sovi/clean/sovi-hi.webp',
  stickers: [
    CatalogSticker(slug: 'sovi-hi', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-hi.webp', labels: {'vi': 'Chào nhé', 'en': 'Wave hello', 'zh': '你好', 'ja': 'やあ', 'ko': '안녕'}, keywords: 'chao hi hello wave xin chao', sortOrder: 1),
    CatalogSticker(slug: 'sovi-love', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-love.webp', labels: {'vi': 'Thương quá', 'en': 'Heart hug', 'zh': '比心', 'ja': 'だいすき', 'ko': '사랑해'}, keywords: 'thuong yeu love heart tim hug', sortOrder: 2),
    CatalogSticker(slug: 'sovi-laugh', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-laugh.webp', labels: {'vi': 'Cười xỉu', 'en': 'Laughing hard', 'zh': '笑哭', 'ja': '大爆笑', 'ko': '빵터짐'}, keywords: 'cuoi xiu haha laugh lol', sortOrder: 3),
    CatalogSticker(slug: 'sovi-ok', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-ok.webp', labels: {'vi': 'Ổn áp', 'en': 'Cool OK', 'zh': '没问题', 'ja': 'オッケー', 'ko': '오케이'}, keywords: 'ok on ap cool thumbs up duoc', sortOrder: 4),
    CatalogSticker(slug: 'sovi-shock', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-shock.webp', labels: {'vi': 'Hả? Sốc!', 'en': 'Shocked', 'zh': '震惊', 'ja': 'えっ！', 'ko': '헉!'}, keywords: 'ha soc shock wow omg bat ngo', sortOrder: 5),
    CatalogSticker(slug: 'sovi-cry', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-cry.webp', labels: {'vi': 'Buồn khóc', 'en': 'Waterfall cry', 'zh': '大哭', 'ja': '号泣', 'ko': '엉엉'}, keywords: 'buon khoc cry sad tear', sortOrder: 6),
    CatalogSticker(slug: 'sovi-sleepy', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-sleepy.webp', labels: {'vi': 'Buồn ngủ', 'en': 'Sleepy', 'zh': '困了', 'ja': 'おやすみ', 'ko': '졸려'}, keywords: 'buon ngu sleep zzz met', sortOrder: 7),
    CatalogSticker(slug: 'sovi-angry', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-angry.webp', labels: {'vi': 'Dỗi rồi', 'en': 'Grumpy puff', 'zh': '生气了', 'ja': 'プンプン', 'ko': '삐짐'}, keywords: 'doi gian angry grumpy mad', sortOrder: 8),
    CatalogSticker(slug: 'sovi-coffee', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-coffee.webp', labels: {'vi': 'Cà phê tỉnh ngủ', 'en': 'Iced phin coffee', 'zh': '越南冰咖啡', 'ja': 'ベトナムコーヒー', 'ko': '아이스커피'}, keywords: 'ca phe phin coffee sua da tinh ngu', sortOrder: 9),
    CatalogSticker(slug: 'sovi-translate', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-translate.webp', labels: {'vi': 'Đang dịch AI', 'en': 'AI translating', 'zh': 'AI翻译中', 'ja': 'AI翻訳中', 'ko': 'AI 번역 중'}, keywords: 'dich ai translate headphone sovo', sortOrder: 10),
    CatalogSticker(slug: 'sovi-travel', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-travel.webp', labels: {'vi': 'Đi du lịch thôi', 'en': 'Let us travel', 'zh': '去旅行吧', 'ja': '旅に出よう', 'ko': '여행 가자'}, keywords: 'du lich travel passport non la di choi', sortOrder: 11),
    CatalogSticker(slug: 'sovi-party', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-party.webp', labels: {'vi': 'Chúc mừng', 'en': 'Celebrate', 'zh': '庆祝', 'ja': 'おめでとう', 'ko': '축하해'}, keywords: 'chuc mung party confetti celebrate', sortOrder: 12),
    CatalogSticker(slug: 'sovi-typing', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-typing.webp', labels: {'vi': 'Đang gõ...', 'en': 'Typing fast', 'zh': '正在输入', 'ja': '入力中…', 'ko': '입력 중…'}, keywords: 'dang go typing phone rep nhan tin', sortOrder: 13),
    CatalogSticker(slug: 'sovi-clap', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-clap.webp', labels: {'vi': 'Quá đỉnh', 'en': 'Applause', 'zh': '太棒了', 'ja': '拍手', 'ko': '박수'}, keywords: 'qua dinh vo tay clap applause', sortOrder: 14),
    CatalogSticker(slug: 'sovi-shy', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-shy.webp', labels: {'vi': 'Ngại quá', 'en': 'Blushing shy', 'zh': '害羞', 'ja': '照れる', 'ko': '부끄러워'}, keywords: 'ngai qua shy blush xau ho', sortOrder: 15),
    CatalogSticker(slug: 'sovi-cheers', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-cheers.webp', labels: {'vi': 'Cạn ly', 'en': 'Boba cheers', 'zh': '干杯', 'ja': '乾杯', 'ko': '짠!'}, keywords: 'can ly tra sua boba cheers', sortOrder: 16),
    CatalogSticker(slug: 'meme-this-is-fine', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-this-is-fine.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-this-is-fine.webp', labels: {'vi': 'Mọi chuyện vẫn ổn', 'en': 'This is fine', 'zh': '一切都还好', 'ja': '大丈夫だよ', 'ko': '괜찮아'}, keywords: 'moi chuyen van on fine fire coffee meme', sortOrder: 17),
    CatalogSticker(slug: 'meme-brain-lag', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-brain-lag.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-brain-lag.webp', labels: {'vi': 'Não lag', 'en': 'Brain loading', 'zh': '大脑卡住了', 'ja': '脳がフリーズ', 'ko': '뇌 정지'}, keywords: 'nao lag loading lag brain dizzy meme', sortOrder: 18),
    CatalogSticker(slug: 'meme-dramatic-zoom', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-dramatic-zoom.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-dramatic-zoom.webp', labels: {'vi': 'Nghi ngờ', 'en': 'Suspicious', 'zh': '有点可疑', 'ja': '怪しいぞ', 'ko': '수상한데'}, keywords: 'nghi ngo ua sus detective kinh lup meme', sortOrder: 19),
    CatalogSticker(slug: 'meme-mind-blown', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-mind-blown.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-mind-blown.webp', labels: {'vi': 'Giác ngộ', 'en': 'Enlightened', 'zh': '悟了', 'ja': '悟りを開いた', 'ko': '깨달음'}, keywords: 'giac ngo galaxy brain cosmic mind blown meme', sortOrder: 20),
    CatalogSticker(slug: 'meme-waiting-forever', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-waiting-forever.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-waiting-forever.webp', labels: {'vi': 'Đợi mòn mỏi', 'en': 'Waiting forever', 'zh': '等得好苦', 'ja': '待ちくたびれた', 'ko': '하염없이 대기'}, keywords: 'doi mon moi chua thay rep waiting seen meme', sortOrder: 21),
    CatalogSticker(slug: 'meme-take-my-money', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-take-my-money.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-take-my-money.webp', labels: {'vi': 'Chốt đơn!', 'en': 'Take my coins', 'zh': '买它！', 'ja': '即買い！', 'ko': '당장 사!'}, keywords: 'chot don mua tien coins shopping money meme', sortOrder: 22),
    CatalogSticker(slug: 'meme-no-more-work', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-no-more-work.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-no-more-work.webp', labels: {'vi': 'Hết cứu', 'en': 'Melted done', 'zh': '没救了', 'ja': 'もう無理…', 'ko': '녹아내림'}, keywords: 'het cuu tan chay mochi tired surrender meme', sortOrder: 23),
    CatalogSticker(slug: 'meme-flex-rich', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-flex-rich.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-flex-rich.webp', labels: {'vi': 'Kính ngầu / Flex', 'en': 'Deal with it', 'zh': '稳得很', 'ja': '余裕だね', 'ko': '여유만만'}, keywords: 'kinh ngau flex cool sunglasses deal meme', sortOrder: 24),
  ],
);
