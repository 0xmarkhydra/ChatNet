import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// A sticker or meme entry served by `/api/stickers/packs` or the built-in
/// offline Sovi catalog.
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
    this.suggestPhrases = '',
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
  final String suggestPhrases;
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
    final haystack = [slug, keywords, suggestPhrases, ...labels.values].join(' ');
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
      memeViUrl: memeVi is String && isSafeStickerUrl(memeVi) ? memeVi : null,
      labels: labels,
      keywords: json['keywords'] is String ? json['keywords'] as String : '',
      suggestPhrases:
          json['suggestPhrases'] is String ? json['suggestPhrases'] as String : '',
      sortOrder: json['sortOrder'] is num ? (json['sortOrder'] as num).toInt() : 0,
      favorite: json['favorite'] == true,
    );
  }
}

CatalogSticker? bundledSticker(String slug) {
  for (final pack in defaultStickerPacks) {
    for (final item in pack.stickers) {
      if (item.slug == slug) return item;
    }
  }
  return null;
}

CatalogSticker? bundledStickerForSelection(String selection) {
  if (!selection.startsWith('asset:assets/stickers/')) return null;
  final path = selection.substring('asset:assets'.length);
  for (final pack in defaultStickerPacks) {
    for (final item in pack.stickers) {
      if (item.imageUrl == path || item.memeViUrl == path) return item;
    }
  }
  return null;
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

  String nameFor(String localeCode) {
    final short = localeCode.split(RegExp('[-_]')).first;
    final raw = name[short] ?? name['vi'] ?? name['en'] ?? slug;
    return raw.split('—').first.trim();
  }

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

/// Parses a `/api/stickers/packs` response, falling back to [defaultStickerPacks].
List<StickerPack> parseStickerPacksResponse(dynamic body) {
  final map = body is String ? jsonDecode(body) : body;
  if (map is! Map || map['packs'] is! List) return defaultStickerPacks;
  final packs = <StickerPack>[];
  for (final raw in map['packs'] as List) {
    if (raw is Map) {
      final parsed = StickerPack.fromJson(Map<String, dynamic>.from(raw));
      if (parsed != null && parsed.stickers.isNotEmpty) packs.add(parsed);
    }
  }
  return packs.isEmpty ? defaultStickerPacks : packs;
}

const _ambiguousStickerWords = {
  'ha',
  'cho',
  'doi',
  'tim',
  'bay',
  'sang',
  'ai',
  'em',
  'anh',
  'ban',
  'qua',
  'roi',
  'day',
  'the',
  'is',
  'to',
  'an',
  'me',
  'no',
  'on',
  'do',
  'lu',
  'co',
  'di',
  'la',
  'lo',
  'ra',
  've',
  'nao',
  'meo',
};
final _kanaOrHan = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]', unicode: true);
final _letterOrNumber = RegExp(r'[\p{L}\p{N}/]', unicode: true);

bool _stickerPhraseMatches(String query, String phrase) {
  if (phrase.isEmpty || _ambiguousStickerWords.contains(phrase)) return false;
  if (_kanaOrHan.hasMatch(phrase)) {
    return phrase.runes.length == 1 ? query == phrase : query.contains(phrase);
  }
  if (phrase.length < 3 && phrase != 'hi' && phrase != 'ok') return false;
  return ' $query '.contains(' $phrase ');
}

final _stickerPhrases = Expando<List<String>>();

List<String> _suggestionPhrases(CatalogSticker item) =>
    _stickerPhrases[item] ??= [
      ...item.suggestPhrases.split(','),
      ...item.labels.values,
    ].map(_normalizeSearch).where((phrase) => phrase.isNotEmpty).toList();

/// Suggest only stickers with a complete matching phrase or label.
List<CatalogSticker> suggestCatalogStickers(
  List<StickerPack> packs,
  String rawText, {
  int limit = 6,
}) {
  final query = _normalizeSearch(rawText);
  if (query.isEmpty || rawText.trim().startsWith('/') || limit <= 0) {
    return const [];
  }
  final scored = <(CatalogSticker, int)>[];
  for (final pack in packs) {
    for (final item in pack.stickers) {
      var score = 0;
      for (final phrase in _suggestionPhrases(item)) {
        if (_stickerPhraseMatches(query, phrase)) {
          final matchScore = (phrase == query ? 100 : 50) + phrase.length;
          if (matchScore > score) score = matchScore;
        }
      }
      if (score > 0) scored.add((item, score + (item.favorite ? 1 : 0)));
    }
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return scored.take(limit).map((e) => e.$1).toList();
}

String _normalizeSearch(String input) {
  final value = input.trim().toLowerCase();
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
  var lastSpace = true;
  for (final rune in value.runes) {
    final ch = String.fromCharCode(rune);
    final mapped = map[ch] ?? ch;
    final isWord = _letterOrNumber.hasMatch(mapped);
    if (isWord) {
      buffer.write(mapped);
      lastSpace = false;
    } else if (!lastSpace) {
      buffer.write(' ');
      lastSpace = true;
    }
  }
  return buffer.toString().trim();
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
    CatalogSticker(slug: 'sovi-hi', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-hi.webp', labels: {'vi': 'Chào nhé', 'en': 'Wave hello', 'zh': '你好', 'ja': 'やあ', 'ko': '안녕'}, keywords: 'chao hi hello wave xin chao', suggestPhrases: 'chao,xin chao,hi,hello,helo,yo,hey', sortOrder: 1),
    CatalogSticker(slug: 'sovi-love', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-love.webp', labels: {'vi': 'Thương quá', 'en': 'Heart hug', 'zh': '比心', 'ja': 'だいすき', 'ko': '사랑해'}, keywords: 'thuong yeu love heart tim hug', suggestPhrases: 'thuong,yeu,love,tym,tim,iu,thich', sortOrder: 2),
    CatalogSticker(slug: 'sovi-laugh', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-laugh.webp', labels: {'vi': 'Cười xỉu', 'en': 'Laughing hard', 'zh': '笑哭', 'ja': '大爆笑', 'ko': '빵터짐'}, keywords: 'cuoi xiu haha laugh lol', suggestPhrases: 'cuoi,haha,hihi,lol,lmao,xiu,buon cuoi', sortOrder: 3),
    CatalogSticker(slug: 'sovi-ok', packSlug: 'sovi', kind: 'sticker', group: 'core', imageUrl: '/stickers/sovi/clean/sovi-ok.webp', labels: {'vi': 'Ổn áp', 'en': 'Cool OK', 'zh': '没问题', 'ja': 'オッケー', 'ko': '오케이'}, keywords: 'ok on ap cool thumbs up duoc', suggestPhrases: 'ok,oke,okay,on ap,duoc,nhat tri,chuan', sortOrder: 4),
    CatalogSticker(slug: 'sovi-shock', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-shock.webp', labels: {'vi': 'Hả? Sốc!', 'en': 'Shocked', 'zh': '震惊', 'ja': 'えっ！', 'ko': '헉!'}, keywords: 'ha soc shock wow omg bat ngo', suggestPhrases: 'ha,soc,wow,omg,bat ngo,troi oi,vai', sortOrder: 5),
    CatalogSticker(slug: 'sovi-cry', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-cry.webp', labels: {'vi': 'Buồn khóc', 'en': 'Waterfall cry', 'zh': '大哭', 'ja': '号泣', 'ko': '엉엉'}, keywords: 'buon khoc cry sad tear', suggestPhrases: 'buon,khoc,huhu,sad,cry,tui than', sortOrder: 6),
    CatalogSticker(slug: 'sovi-sleepy', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-sleepy.webp', labels: {'vi': 'Buồn ngủ', 'en': 'Sleepy', 'zh': '困了', 'ja': 'おやすみ', 'ko': '졸려'}, keywords: 'buon ngu sleep zzz met', suggestPhrases: 'buon ngu,ngu,sleep,zzz,ngap,met', sortOrder: 7),
    CatalogSticker(slug: 'sovi-angry', packSlug: 'sovi', kind: 'sticker', group: 'moods', imageUrl: '/stickers/sovi/clean/sovi-angry.webp', labels: {'vi': 'Dỗi rồi', 'en': 'Grumpy puff', 'zh': '生气了', 'ja': 'プンプン', 'ko': '삐짐'}, keywords: 'doi gian angry grumpy mad', suggestPhrases: 'doi,gian,buc,angry,tuc,met moi', sortOrder: 8),
    CatalogSticker(slug: 'sovi-coffee', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-coffee.webp', labels: {'vi': 'Cà phê tỉnh ngủ', 'en': 'Iced phin coffee', 'zh': '越南冰咖啡', 'ja': 'ベトナムコーヒー', 'ko': '아이스커피'}, keywords: 'ca phe phin coffee sua da tinh ngu', suggestPhrases: 'ca phe,coffee,cafe,cf,phin,tinh ngu,sang', sortOrder: 9),
    CatalogSticker(slug: 'sovi-translate', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-translate.webp', labels: {'vi': 'Đang dịch AI', 'en': 'AI translating', 'zh': 'AI翻译中', 'ja': 'AI翻訳中', 'ko': 'AI 번역 중'}, keywords: 'dich ai translate headphone sovo', suggestPhrases: 'dich,translate,ai,phien dich,ngon ngu', sortOrder: 10),
    CatalogSticker(slug: 'sovi-travel', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-travel.webp', labels: {'vi': 'Đi du lịch thôi', 'en': 'Let us travel', 'zh': '去旅行吧', 'ja': '旅に出よう', 'ko': '여행 가자'}, keywords: 'du lich travel passport non la di choi', suggestPhrases: 'du lich,travel,di choi,ho chieu,passport,bay', sortOrder: 11),
    CatalogSticker(slug: 'sovi-party', packSlug: 'sovi', kind: 'sticker', group: 'lifestyle', imageUrl: '/stickers/sovi/clean/sovi-party.webp', labels: {'vi': 'Chúc mừng', 'en': 'Celebrate', 'zh': '庆祝', 'ja': 'おめでとう', 'ko': '축하해'}, keywords: 'chuc mung party confetti celebrate', suggestPhrases: 'chuc mung,party,confetti,vui qua,mung,snvv', sortOrder: 12),
    CatalogSticker(slug: 'sovi-typing', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-typing.webp', labels: {'vi': 'Đang gõ...', 'en': 'Typing fast', 'zh': '正在输入', 'ja': '入力中…', 'ko': '입력 중…'}, keywords: 'dang go typing phone rep nhan tin', suggestPhrases: 'dang go,nhan tin,rep,typing,cho ti', sortOrder: 13),
    CatalogSticker(slug: 'sovi-clap', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-clap.webp', labels: {'vi': 'Quá đỉnh', 'en': 'Applause', 'zh': '太棒了', 'ja': '拍手', 'ko': '박수'}, keywords: 'qua dinh vo tay clap applause', suggestPhrases: 'qua dinh,vo tay,clap,gioi qua,xuat sac,hay', sortOrder: 14),
    CatalogSticker(slug: 'sovi-shy', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-shy.webp', labels: {'vi': 'Ngại quá', 'en': 'Blushing shy', 'zh': '害羞', 'ja': '照れる', 'ko': '부끄러워'}, keywords: 'ngai qua shy blush xau ho', suggestPhrases: 'ngai,xau ho,shy,do mat,khen', sortOrder: 15),
    CatalogSticker(slug: 'sovi-cheers', packSlug: 'sovi', kind: 'sticker', group: 'social', imageUrl: '/stickers/sovi/clean/sovi-cheers.webp', labels: {'vi': 'Cạn ly', 'en': 'Boba cheers', 'zh': '干杯', 'ja': '乾杯', 'ko': '짠!'}, keywords: 'can ly tra sua boba cheers', suggestPhrases: 'can ly,tra sua,boba,cheers,uong,dzo', sortOrder: 16),
    CatalogSticker(slug: 'meme-this-is-fine', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-this-is-fine.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-this-is-fine.webp', labels: {'vi': 'Mọi chuyện vẫn ổn', 'en': 'This is fine', 'zh': '一切都还好', 'ja': '大丈夫だよ', 'ko': '괜찮아'}, keywords: 'moi chuyen van on fine fire coffee meme', suggestPhrases: 'van on,on ma,khong sao,this is fine,chay', sortOrder: 17),
    CatalogSticker(slug: 'meme-brain-lag', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-brain-lag.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-brain-lag.webp', labels: {'vi': 'Não lag', 'en': 'Brain loading', 'zh': '大脑卡住了', 'ja': '脳がフリーズ', 'ko': '뇌 정지'}, keywords: 'nao lag loading lag brain dizzy meme', suggestPhrases: 'nao lag,lag,loading,do may,khong hieu,lu', sortOrder: 18),
    CatalogSticker(slug: 'meme-dramatic-zoom', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-dramatic-zoom.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-dramatic-zoom.webp', labels: {'vi': 'Nghi ngờ', 'en': 'Suspicious', 'zh': '有点可疑', 'ja': '怪しいぞ', 'ko': '수상한데'}, keywords: 'nghi ngo ua sus detective kinh lup meme', suggestPhrases: 'nghi ngo,sus,dang ngo,soi,check var', sortOrder: 19),
    CatalogSticker(slug: 'meme-mind-blown', packSlug: 'sovi', kind: 'meme', group: 'meme-classic', imageUrl: '/stickers/sovi/clean/meme-mind-blown.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-mind-blown.webp', labels: {'vi': 'Giác ngộ', 'en': 'Enlightened', 'zh': '悟了', 'ja': '悟りを開いた', 'ko': '깨달음'}, keywords: 'giac ngo galaxy brain cosmic mind blown meme', suggestPhrases: 'giac ngo,ngo ra,hieu roi,chan ly,mind blown', sortOrder: 20),
    CatalogSticker(slug: 'meme-waiting-forever', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-waiting-forever.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-waiting-forever.webp', labels: {'vi': 'Đợi mòn mỏi', 'en': 'Waiting forever', 'zh': '等得好苦', 'ja': '待ちくたびれた', 'ko': '하염없이 대기'}, keywords: 'doi mon moi chua thay rep waiting seen meme', suggestPhrases: 'doi,cho,seen,khong rep,mon moi,waiting', sortOrder: 21),
    CatalogSticker(slug: 'meme-take-my-money', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-take-my-money.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-take-my-money.webp', labels: {'vi': 'Chốt đơn!', 'en': 'Take my coins', 'zh': '买它！', 'ja': '即買い！', 'ko': '당장 사!'}, keywords: 'chot don mua tien coins shopping money meme', suggestPhrases: 'chot don,mua,tien,sale,shopping,order', sortOrder: 22),
    CatalogSticker(slug: 'meme-no-more-work', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-no-more-work.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-no-more-work.webp', labels: {'vi': 'Hết cứu', 'en': 'Melted done', 'zh': '没救了', 'ja': 'もう無理…', 'ko': '녹아내림'}, keywords: 'het cuu tan chay mochi tired surrender meme', suggestPhrases: 'het cuu,bo cuoc,tan chay,met qua,chiu', sortOrder: 23),
    CatalogSticker(slug: 'meme-flex-rich', packSlug: 'sovi', kind: 'meme', group: 'meme-viet', imageUrl: '/stickers/sovi/clean/meme-flex-rich.webp', memeViUrl: '/stickers/sovi/meme-vi/meme-flex-rich.webp', labels: {'vi': 'Kính ngầu / Flex', 'en': 'Deal with it', 'zh': '稳得很', 'ja': '余裕だね', 'ko': '여유만만'}, keywords: 'kinh ngau flex cool sunglasses deal meme', suggestPhrases: 'flex,ngau,chill,khong lo,cool,deal', sortOrder: 24),
  ],
);

const List<StickerPack> defaultStickerPacks = [
  soviFallbackPack,
  StickerPack(
    slug: 'sovi-work',
    name: {'vi': 'Đi làm & Deadline', 'en': 'Work & Deadlines', 'zh': '职场与赶工', 'ja': 'お仕事・締切', 'ko': '직장 & 마감'},
    coverUrl: '/stickers/sovi/clean/work-yes-boss.webp',
    stickers: [
      CatalogSticker(slug: 'work-yes-boss', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-yes-boss.webp', memeViUrl: '/stickers/sovi/meme-vi/work-yes-boss.webp', labels: {'vi': 'Dạ sếp!', 'en': 'Yes boss!', 'zh': '收到老板', 'ja': '了解です！', 'ko': '네 알겠습니다'}, keywords: 'da sep em nhan roger boss ok clipboard', suggestPhrases: 'da sep,sep,em nhan,ro roi,yes boss,nhan viec,da a', sortOrder: 1),
      CatalogSticker(slug: 'work-deadline', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-deadline.webp', memeViUrl: '/stickers/sovi/meme-vi/work-deadline.webp', labels: {'vi': 'Chạy deadline', 'en': 'Deadline rush', 'zh': '赶截止期', 'ja': '締切ダッシュ', 'ko': '마감 돌진'}, keywords: 'chay deadline laptop gap work rush', suggestPhrases: 'deadline,gap,chay deadline,lam viec,task,urgent', sortOrder: 2),
      CatalogSticker(slug: 'work-lunch', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-lunch.webp', labels: {'vi': 'Cơm trưa nào', 'en': 'Lunch time', 'zh': '吃午饭啦', 'ja': 'ランチだー', 'ko': '점심 먹자'}, keywords: 'com trua an com lunch rice chopsticks', suggestPhrases: 'com trua,an trua,an com,lunch,nghi trua', sortOrder: 3),
      CatalogSticker(slug: 'work-clock-out', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-clock-out.webp', memeViUrl: '/stickers/sovi/meme-vi/work-clock-out.webp', labels: {'vi': 'Tan làm thôi!', 'en': 'Clocking out!', 'zh': '下班啦！', 'ja': '退勤！', 'ko': '퇴근!'}, keywords: 'tan lam ve thoi di ve clock out sunset', suggestPhrases: 'tan lam,tan ca,ve thoi,di ve,clock out,ve nha', sortOrder: 4),
      CatalogSticker(slug: 'work-ot-night', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-ot-night.webp', labels: {'vi': 'OT xuyên đêm', 'en': 'Late-night OT', 'zh': '熬夜加班', 'ja': '深夜残業', 'ko': '야근 중'}, keywords: 'ot tang ca thuc khuya overtime night coffee', suggestPhrases: 'ot,tang ca,thuc khuya,xuyen dem,overtime,lam dem', sortOrder: 5),
      CatalogSticker(slug: 'work-meeting', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-meeting.webp', labels: {'vi': 'Họp nữa hả?', 'en': 'Another meeting?', 'zh': '又要开会？', 'ja': 'また会議？', 'ko': '또 회의야?'}, keywords: 'hop meeting lich calendar alarm clock', suggestPhrases: 'hop,meeting,hop nua,lich hop,alarm', sortOrder: 6),
      CatalogSticker(slug: 'work-payday', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-payday.webp', memeViUrl: '/stickers/sovi/meme-vi/work-payday.webp', labels: {'vi': 'Lương về rồi!', 'en': 'Payday!', 'zh': '发工资啦！', 'ja': '給料日！', 'ko': '월급날!'}, keywords: 'luong ve ting ting payday coins salary money', suggestPhrases: 'luong,luong ve,ting ting,payday,co tien,thuong', sortOrder: 7),
      CatalogSticker(slug: 'work-kpi-down', packSlug: 'sovi-work', kind: 'sticker', group: 'office', imageUrl: '/stickers/sovi/clean/work-kpi-down.webp', labels: {'vi': 'Xỉu vì KPI', 'en': 'KPI knockout', 'zh': 'KPI 崩溃', 'ja': 'KPIで気絶', 'ko': 'KPI 멘붕'}, keywords: 'kpi xiu down chart dizzy exhausted work', suggestPhrases: 'kpi,ap luc,doanh so,xuong,xiu,bao cao', sortOrder: 8),
    ],
  ),
  StickerPack(
    slug: 'sovi-slang',
    name: {'vi': 'Trend TikTok', 'en': 'TikTok Trends', 'zh': '热梗潮流', 'ja': 'トレンド反応', 'ko': '트렌드 반응'},
    coverUrl: '/stickers/sovi/clean/slang-alo.webp',
    stickers: [
      CatalogSticker(slug: 'slang-alo', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-alo.webp', memeViUrl: '/stickers/sovi/meme-vi/slang-alo.webp', labels: {'vi': 'Ủa alo?', 'en': 'Wait what?', 'zh': '啥情况？', 'ja': 'え、なに？', 'ko': '어라 뭐지?'}, keywords: 'ua alo gi vay what phone question', suggestPhrases: 'ua alo,alo,ua,gi vay,chuyen gi,wait what,la sao', sortOrder: 9),
      CatalogSticker(slug: 'slang-slay', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-slay.webp', memeViUrl: '/stickers/sovi/meme-vi/slang-slay.webp', labels: {'vi': 'Đỉnh nóc!', 'en': 'Total slay', 'zh': '太绝了！', 'ja': '神ってる！', 'ko': '완전 최고!'}, keywords: 'dinh noc slay crown queen king tiktok trend', suggestPhrases: 'dinh noc,slay,kich tran,qua dinh,xinh qua,dep qua,peak', sortOrder: 10),
      CatalogSticker(slug: 'slang-cringe', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-cringe.webp', labels: {'vi': 'Rợn da gà', 'en': 'Big cringe', 'zh': '尴尬了', 'ja': 'うわぁ…', 'ko': '오글거려'}, keywords: 'cringe ron da ga ngai giong awkward', suggestPhrases: 'cringe,ron,so qua,que,ngai gium,ky cuc', sortOrder: 11),
      CatalogSticker(slug: 'slang-sip-tea', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-sip-tea.webp', memeViUrl: '/stickers/sovi/meme-vi/slang-sip-tea.webp', labels: {'vi': 'Hóng biến', 'en': 'Sipping tea', 'zh': '吃瓜看戏', 'ja': 'お茶して見学', 'ko': '팝콘각'}, keywords: 'hong bien uong tra drama tea gossip', suggestPhrases: 'hong,hong bien,drama,uong tra,ke nghe,co bien,tea', sortOrder: 12),
      CatalogSticker(slug: 'slang-facepalm', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-facepalm.webp', labels: {'vi': 'Bó tay luôn', 'en': 'Facepalm', 'zh': '无语了', 'ja': 'お手上げ', 'ko': '할 말이 없다'}, keywords: 'bo tay facepalm chiu thua thua roi', suggestPhrases: 'bo tay,can loi,chiu,facepalm,thua', sortOrder: 13),
      CatalogSticker(slug: 'slang-tease', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-tease.webp', labels: {'vi': 'Cà khịa', 'en': 'Cheeky wink', 'zh': '调皮一下', 'ja': 'ニヤリ', 'ko': '장난기'}, keywords: 'ca khia wink cheeky tease smirk playful', suggestPhrases: 'ca khia,khia,troll,gheu,dua thoi,hehe', sortOrder: 14),
      CatalogSticker(slug: 'slang-rofl', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-rofl.webp', labels: {'vi': 'Cười lăn lộn', 'en': 'ROFL', 'zh': '笑到打滚', 'ja': '腹筋崩壊', 'ko': '데굴데굴'}, keywords: 'cuoi lan lon rofl haha belly laugh stars', suggestPhrases: 'cuoi lan,rofl,hahaha,dau bung,mac cuoi,hai qua', sortOrder: 15),
      CatalogSticker(slug: 'slang-ten-points', packSlug: 'sovi-slang', kind: 'sticker', group: 'tiktok', imageUrl: '/stickers/sovi/clean/slang-ten-points.webp', memeViUrl: '/stickers/sovi/meme-vi/slang-ten-points.webp', labels: {'vi': '10 điểm!', 'en': '10/10 stars', 'zh': '满分！', 'ja': '10点満点！', 'ko': '10점 만점!'}, keywords: '10 diem tuyet voi star medal perfect', suggestPhrases: '10 diem,muoi diem,10/10,khong co nhung,tuyet voi,perfect', sortOrder: 16),
    ],
  ),
  StickerPack(
    slug: 'sovi-love',
    name: {'vi': 'Đôi lứa & Cưng', 'en': 'Sweet & Love', 'zh': '甜蜜恋爱', 'ja': 'ラブ・きゅん', 'ko': '달콤한 사랑'},
    coverUrl: '/stickers/sovi/clean/love-kiss.webp',
    stickers: [
      CatalogSticker(slug: 'love-miss-you', packSlug: 'sovi-love', kind: 'sticker', group: 'love', imageUrl: '/stickers/sovi/clean/love-miss-you.webp', labels: {'vi': 'Nhớ quá đi', 'en': 'Miss you', 'zh': '好想你', 'ja': '会いたいな', 'ko': '보고 싶어'}, keywords: 'nho qua miss you cloud heart dream', suggestPhrases: 'nho,nho qua,nho em,nho anh,miss you,miss u', sortOrder: 17),
      CatalogSticker(slug: 'love-kiss', packSlug: 'sovi-love', kind: 'sticker', group: 'love', imageUrl: '/stickers/sovi/clean/love-kiss.webp', labels: {'vi': 'Hôn gió nè', 'en': 'Blowing kiss', 'zh': '飞吻给你', 'ja': '投げキッス', 'ko': '손키스'}, keywords: 'hon gio kiss love heart moah', suggestPhrases: 'hon,hun,kiss,moah,chut,yeu qua', sortOrder: 18),
      CatalogSticker(slug: 'love-hug', packSlug: 'sovi-love', kind: 'sticker', group: 'love', imageUrl: '/stickers/sovi/clean/love-hug.webp', labels: {'vi': 'Ôm cái nào', 'en': 'Big hug', 'zh': '抱抱你', 'ja': 'ぎゅっ', 'ko': '안아줘'}, keywords: 'om cai hug arms open warm cozy', suggestPhrases: 'om,om cai,hug,an ui,thuong nha', sortOrder: 19),
      CatalogSticker(slug: 'love-flower', packSlug: 'sovi-love', kind: 'sticker', group: 'love', imageUrl: '/stickers/sovi/clean/love-flower.webp', labels: {'vi': 'Làm lành nha', 'en': 'Peace flowers', 'zh': '和好吧', 'ja': '仲直りしよう', 'ko': '화해하자'}, keywords: 'lam lanh hoa bouquet flower sorry cute', suggestPhrases: 'lam lanh,tang hoa,hoa ne,het gian,sorry babe', sortOrder: 20),
    ],
  ),
  StickerPack(
    slug: 'sovi-daily',
    name: {'vi': 'Hằng ngày', 'en': 'Everyday Chat', 'zh': '日常问候', 'ja': '毎日スタンプ', 'ko': '일상 인사'},
    coverUrl: '/stickers/sovi/clean/daily-hungry.webp',
    stickers: [
      CatalogSticker(slug: 'daily-hungry', packSlug: 'sovi-daily', kind: 'sticker', group: 'daily', imageUrl: '/stickers/sovi/clean/daily-hungry.webp', labels: {'vi': 'Đói bụng quá', 'en': 'So hungry', 'zh': '好饿啊', 'ja': 'お腹すいた', 'ko': '배고파'}, keywords: 'doi bung an gi mi pho noodle hungry', suggestPhrases: 'doi,doi bung,an gi,them an,mi,pho,bun,hungry', sortOrder: 21),
      CatalogSticker(slug: 'daily-thanks', packSlug: 'sovi-daily', kind: 'sticker', group: 'daily', imageUrl: '/stickers/sovi/clean/daily-thanks.webp', labels: {'vi': 'Cảm ơn nhiều', 'en': 'Thank you', 'zh': '非常感谢', 'ja': 'ありがとう', 'ko': '고마워'}, keywords: 'cam on thank you tks thanks grateful', suggestPhrases: 'cam on,thanks,tks,thank you,ty,biet on', sortOrder: 22),
      CatalogSticker(slug: 'daily-sorry', packSlug: 'sovi-daily', kind: 'sticker', group: 'daily', imageUrl: '/stickers/sovi/clean/daily-sorry.webp', labels: {'vi': 'Xin lỗi nha', 'en': 'So sorry', 'zh': '不好意思', 'ja': 'ごめんね', 'ko': '미안해'}, keywords: 'xin loi sorry sr my bad apologize', suggestPhrases: 'xin loi,sorry,sr,loi minh,minh sai', sortOrder: 23),
      CatalogSticker(slug: 'daily-goodnight', packSlug: 'sovi-daily', kind: 'sticker', group: 'daily', imageUrl: '/stickers/sovi/clean/daily-goodnight.webp', labels: {'vi': 'Chúc ngủ ngon', 'en': 'Good night', 'zh': '晚安啦', 'ja': 'おやすみ', 'ko': '잘 자요'}, keywords: 'chuc ngu ngon goodnight g9 sleep moon', suggestPhrases: 'ngu ngon,goodnight,good night,g9,gn,chuc ngu ngon', sortOrder: 24),
    ],
  ),
  StickerPack(
    slug: 'real-cats',
    name: {'vi': 'Meme Mèo Thực', 'en': 'Real Cat Memes', 'zh': '真猫表情包', 'ja': 'リアル猫ミーム', 'ko': '리얼 고양이 밈'},
    coverUrl: '/stickers/cats/meme-vi/cat-01-curious.webp',
    stickers: [
      CatalogSticker(slug: 'cat-01-curious', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-01-curious.webp', memeViUrl: '/stickers/cats/meme-vi/cat-01-curious.webp', labels: {'vi': 'Hả? Gì cơ?', 'en': 'Curious tilt', 'zh': '嗯？什么？', 'ja': 'ん？なあに？', 'ko': '응? 뭐라고?'}, keywords: 'meo hoi cham hoi ha gi co curious tilt question', suggestPhrases: 'meo hoi,ha gi co,gi co,cham hoi,meo ngac nhien', sortOrder: 1),
      CatalogSticker(slug: 'cat-02-shock', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-02-shock.webp', memeViUrl: '/stickers/cats/meme-vi/cat-02-shock.webp', labels: {'vi': 'Sốc tận nóc', 'en': 'Shocked', 'zh': '震惊', 'ja': 'びっくり！', 'ko': '깜짝!'}, keywords: 'meo soc bang hoang shock omg surprised lightning', suggestPhrases: 'meo soc,soc tan noc,bang hoang,gi vay troi,omg', sortOrder: 2),
      CatalogSticker(slug: 'cat-03-side-eye', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-03-side-eye.webp', memeViUrl: '/stickers/cats/meme-vi/cat-03-side-eye.webp', labels: {'vi': 'Liếc xéo', 'en': 'Side-eye', 'zh': '斜眼看', 'ja': 'ジト目', 'ko': '눈치'}, keywords: 'meo liec xeo hmm side eye nghi ngo', suggestPhrases: 'liec xeo,meo liec,hmm,de xem,nghi qua', sortOrder: 3),
      CatalogSticker(slug: 'cat-04-blank', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-04-blank.webp', memeViUrl: '/stickers/cats/meme-vi/cat-04-blank.webp', labels: {'vi': 'Não trống rỗng', 'en': 'Blank stare', 'zh': '放空呆滞', 'ja': '真顔', 'ko': '멍때림'}, keywords: 'meo nao trong rong blank disconnected loading ngo', suggestPhrases: 'nao trong rong,mat ket noi,disconnected,meo ngo,mat hon,trang tinh', sortOrder: 4),
      CatalogSticker(slug: 'cat-05-smirk', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-05-smirk.webp', memeViUrl: '/stickers/cats/meme-vi/cat-05-smirk.webp', labels: {'vi': 'Cười nhếch mép', 'en': 'Cheeky smirk', 'zh': '坏笑', 'ja': 'ニヤリ', 'ko': '씨익'}, keywords: 'meo nhech mep cool kinh ram smirk sunglasses', suggestPhrases: 'meo ngau,kinh ram,nhech mep,meo cool,oach', sortOrder: 5),
      CatalogSticker(slug: 'cat-06-laugh', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-06-laugh.webp', memeViUrl: '/stickers/cats/meme-vi/cat-06-laugh.webp', labels: {'vi': 'Cười tít mắt', 'en': 'Happy laugh', 'zh': '眯眼笑', 'ja': '満面の笑み', 'ko': '빵긋'}, keywords: 'meo cuoi tit mat haha laugh tear vui', suggestPhrases: 'meo cuoi,cuoi ra nuoc mat,ha ha,cuoi tit mat', sortOrder: 6),
      CatalogSticker(slug: 'cat-07-blep', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-07-blep.webp', memeViUrl: '/stickers/cats/meme-vi/cat-07-blep.webp', labels: {'vi': 'Lè lưỡi ngố', 'en': 'Tiny blep', 'zh': '吐舌卖萌', 'ja': 'てへぺろ', 'ko': '메롱'}, keywords: 'meo le luoi ngo hi hi blep cute blossom blush', suggestPhrases: 'meo le luoi,hi hi,le luoi,ngo nghech,blep', sortOrder: 7),
      CatalogSticker(slug: 'cat-08-judging', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-08-judging.webp', memeViUrl: '/stickers/cats/meme-vi/cat-08-judging.webp', labels: {'vi': 'Nheo mắt phán xét', 'en': 'Squint judge', 'zh': '眯眼审视', 'ja': 'じっと見る', 'ko': '의심 눈초리'}, keywords: 'meo nheo mat phan xet sus mustache judge', suggestPhrases: 'phan xet,nheo mat,meo phan xet,sus,kha nghi', sortOrder: 8),
      CatalogSticker(slug: 'cat-09-sad-eyes', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-09-sad-eyes.webp', memeViUrl: '/stickers/cats/meme-vi/cat-09-sad-eyes.webp', labels: {'vi': 'Mắt rưng rưng', 'en': 'Sad pleading', 'zh': '委屈巴巴', 'ja': 'うるうる', 'ko': '글썽글썽'}, keywords: 'meo mat rung rung buon khoc sad pleading shy', suggestPhrases: 'rung rung,meo buon,toi nghiep,tui than,pleading', sortOrder: 9),
      CatalogSticker(slug: 'cat-10-pout', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-10-pout.webp', memeViUrl: '/stickers/cats/meme-vi/cat-10-pout.webp', labels: {'vi': 'Dỗi nặng', 'en': 'Grumpy pout', 'zh': '不开心', 'ja': 'むすっ', 'ko': '뾰루퉁'}, keywords: 'meo doi nang rain cloud pout grumpy', suggestPhrases: 'doi nang,meo doi,kho chiu,rain cloud,gian doi', sortOrder: 10),
      CatalogSticker(slug: 'cat-11-panic', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-11-panic.webp', memeViUrl: '/stickers/cats/meme-vi/cat-11-panic.webp', labels: {'vi': 'Ôm đầu hoảng hốt', 'en': 'Paws on head', 'zh': '抱头崩溃', 'ja': '頭を抱える', 'ko': '멘붕'}, keywords: 'meo om dau hoang hot panic stress sweat', suggestPhrases: 'hoang hot,om dau,meo hoang,toang roi,stress,vo dau', sortOrder: 11),
      CatalogSticker(slug: 'cat-12-tired', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-12-tired.webp', memeViUrl: '/stickers/cats/meme-vi/cat-12-tired.webp', labels: {'vi': 'Bẹp dí hết pin', 'en': 'Exhausted flat', 'zh': '累瘫了', 'ja': 'ぐったり', 'ko': '지침'}, keywords: 'meo bep di het pin 0% tired flat exhausted', suggestPhrases: 'het pin,0%,bep di,can pin,kiet suc,meo met', sortOrder: 12),
      CatalogSticker(slug: 'cat-13-grumpy', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-13-grumpy.webp', memeViUrl: '/stickers/cats/meme-vi/cat-13-grumpy.webp', labels: {'vi': 'Mặt quạu', 'en': 'Grumpy ears', 'zh': '炸毛生气', 'ja': 'イライラ', 'ko': '심기 불편'}, keywords: 'meo mat quau tuc a grumpy angry ears', suggestPhrases: 'mat quau,tuc a,meo quau,meo gian,cau co,buc minh', sortOrder: 13),
      CatalogSticker(slug: 'cat-14-scream', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-14-scream.webp', memeViUrl: '/stickers/cats/meme-vi/cat-14-scream.webp', labels: {'vi': 'Gào hết cỡ', 'en': 'Dramatic meow', 'zh': '大声尖叫', 'ja': '絶叫', 'ko': '절규'}, keywords: 'meo gao het co aaaaa scream dramatic meow', suggestPhrases: 'gao het co,aaaaa,la het,cuu voi,meo gao', sortOrder: 14),
      CatalogSticker(slug: 'cat-15-wave', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-15-wave.webp', memeViUrl: '/stickers/cats/meme-vi/cat-15-wave.webp', labels: {'vi': 'Giơ tay xin chào', 'en': 'Raised paw', 'zh': '举爪打招呼', 'ja': 'はーい', 'ko': '손!'}, keywords: 'meo gio tay xin chao hi wave paw hello', suggestPhrases: 'meo chao,gio tay,hi ne,chao ca nha,xin chao', sortOrder: 15),
      CatalogSticker(slug: 'cat-16-glare', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-16-glare.webp', memeViUrl: '/stickers/cats/meme-vi/cat-16-glare.webp', labels: {'vi': 'Nhìn đầy sát khí', 'en': 'Intense glare', 'zh': '死亡凝视', 'ja': '睨み', 'ko': '노려보기'}, keywords: 'meo nhin day sat khi gi do glare angry stare', suggestPhrases: 'sat khi,gi do,nhin gi,cay cu,liec gian', sortOrder: 16),
      CatalogSticker(slug: 'cat-17-polite', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-17-polite.webp', memeViUrl: '/stickers/cats/meme-vi/cat-17-polite.webp', labels: {'vi': 'Cười lịch sự', 'en': 'Polite smile', 'zh': '礼貌微笑', 'ja': 'おすまし笑顔', 'ko': '예의 바른 미소'}, keywords: 'meo cuoi lich su halo polite smile cute', suggestPhrases: 'lich su,cuoi guong,meo ngoan,hien lanh,thien than', sortOrder: 17),
      CatalogSticker(slug: 'cat-18-beg', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-18-beg.webp', memeViUrl: '/stickers/cats/meme-vi/cat-18-beg.webp', labels: {'vi': 'Chắp tay năn nỉ', 'en': 'Begging please', 'zh': '双手合十求求', 'ja': 'お願い', 'ko': '제발'}, keywords: 'meo chap tay nan ni please beg kitten', suggestPhrases: 'nan ni,lam on,xin day,meo nan ni,please', sortOrder: 18),
      CatalogSticker(slug: 'cat-19-bliss', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-19-bliss.webp', memeViUrl: '/stickers/cats/meme-vi/cat-19-bliss.webp', labels: {'vi': 'Phê pha mãn nguyện', 'en': 'Pure bliss', 'zh': '一脸享受', 'ja': 'うっとり', 'ko': '황홀'}, keywords: 'meo phe pha man nguyen bliss heart pray', suggestPhrases: 'phe pha,man nguyen,suong qua,da qua,bliss', sortOrder: 19),
      CatalogSticker(slug: 'cat-20-peek', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-20-peek.webp', memeViUrl: '/stickers/cats/meme-vi/cat-20-peek.webp', labels: {'vi': 'Ló mặt hóng', 'en': 'Sneaky peek', 'zh': '探头偷看', 'ja': 'ちらっ', 'ko': '빼꼼'}, keywords: 'meo lo mat hong sneak peek black cat', suggestPhrases: 'lo mat,hong chuyen,meo hong,ngo nghieng,peek', sortOrder: 20),
      CatalogSticker(slug: 'cat-21-yawn', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-21-yawn.webp', memeViUrl: '/stickers/cats/meme-vi/cat-21-yawn.webp', labels: {'vi': 'Ngáp rách miệng', 'en': 'Huge yawn', 'zh': '打大哈欠', 'ja': '大あくび', 'ko': '하품'}, keywords: 'meo ngap rach mieng huge yawn zzz tired', suggestPhrases: 'ngap,ngap ngu,meo ngap,chan qua,buon ngu qua', sortOrder: 21),
      CatalogSticker(slug: 'cat-22-sleepy', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-22-sleepy.webp', memeViUrl: '/stickers/cats/meme-vi/cat-22-sleepy.webp', labels: {'vi': 'Díp mắt buồn ngủ', 'en': 'Drowsy sleepy', 'zh': '困得睁不开', 'ja': 'ねむい', 'ko': '꾸벅꾸벅'}, keywords: 'meo dip mat buon ngu drowsy sleepy moon zz', suggestPhrases: 'dip mat,ngu gat,di ngu,meo ngu,ngu day', sortOrder: 22),
      CatalogSticker(slug: 'cat-23-loaf', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-23-loaf.webp', memeViUrl: '/stickers/cats/meme-vi/cat-23-loaf.webp', labels: {'vi': 'Ổ bánh mì bình thản', 'en': 'Calm loaf', 'zh': '镇定揣手手', 'ja': '香箱座り', 'ko': '식빵 굽기'}, keywords: 'meo o banh mi binh than loaf calm bread', suggestPhrases: 'banh mi,o banh mi,binh than,ngoi yen,loaf', sortOrder: 23),
      CatalogSticker(slug: 'cat-24-bedhead', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-24-bedhead.webp', memeViUrl: '/stickers/cats/meme-vi/cat-24-bedhead.webp', labels: {'vi': 'Mới ngủ dậy', 'en': 'Messy bedhead', 'zh': '刚睡醒懵圈', 'ja': '寝起き', 'ko': '자다 깸'}, keywords: 'meo moi ngu day 5% alarm messy bedhead', suggestPhrases: 'moi ngu day,5%,dau bu,bao thuc,thuc day,sang som', sortOrder: 24),
      CatalogSticker(slug: 'cat-25-shout', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-25-shout.webp', memeViUrl: '/stickers/cats/meme-vi/cat-25-shout.webp', labels: {'vi': 'Kêu gào trời ơi', 'en': 'Shouting meow', 'zh': '仰天长啸', 'ja': 'にゃー！', 'ko': '야옹!'}, keywords: 'meo keu gao troi oi meomeo shout meow', suggestPhrases: 'meomeo,keu gao,meo keu,troi oi la troi,meow', sortOrder: 25),
      CatalogSticker(slug: 'cat-26-stretch', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-26-stretch.webp', memeViUrl: '/stickers/cats/meme-vi/cat-26-stretch.webp', labels: {'vi': 'Vươn vai sảng khoái', 'en': 'Big stretch', 'zh': '伸懒腰', 'ja': 'のびー', 'ko': '기지개'}, keywords: 'meo vuon vai sang khoai duoi stretch yoga', suggestPhrases: 'vuon vai,duoi,sang khoai,giai lao,stretch', sortOrder: 26),
      CatalogSticker(slug: 'cat-27-sniff', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-27-sniff.webp', memeViUrl: '/stickers/cats/meme-vi/cat-27-sniff.webp', labels: {'vi': 'Dí sát mũi soi', 'en': 'Close-up sniff', 'zh': '凑近闻闻', 'ja': 'くんくん', 'ko': '킁킁'}, keywords: 'meo di sat mui soi crosshair sniff zoom', suggestPhrases: 'di sat,soi ky,meo soi,ngui,sniff,zoom', sortOrder: 27),
      CatalogSticker(slug: 'cat-28-turnback', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-28-turnback.webp', memeViUrl: '/stickers/cats/meme-vi/cat-28-turnback.webp', labels: {'vi': 'Ngoảnh lại hết hồn', 'en': 'Startled turn', 'zh': '回头吓一跳', 'ja': '振り返り驚き', 'ko': '화들짝'}, keywords: 'meo ngoanh lai het hon ha startled turn', suggestPhrases: 'het hon,ngoanh lai,giat minh,ha?!,bat thinh linh', sortOrder: 28),
      CatalogSticker(slug: 'cat-29-sweet', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-29-sweet.webp', memeViUrl: '/stickers/cats/meme-vi/cat-29-sweet.webp', labels: {'vi': 'Ngọt lịm tim', 'en': 'Sweet smile', 'zh': '甜甜微笑', 'ja': 'にっこり', 'ko': '방긋 미소'}, keywords: 'meo ngot lim tim hoa hong rose hearts sweet', suggestPhrases: 'ngot lim,tang hoa hong,de thuong,iu qua,sweet', sortOrder: 29),
      CatalogSticker(slug: 'cat-30-fold', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-30-fold.webp', memeViUrl: '/stickers/cats/meme-vi/cat-30-fold.webp', labels: {'vi': 'Ngơ ngác tai cụp', 'en': 'Puzzled fold', 'zh': '懵懵折耳', 'ja': 'きょとん', 'ko': '어리둥절'}, keywords: 'meo ngo ngac tai cup fold puzzled question', suggestPhrases: 'ngo ngac,tai cup,khong hieu gi,bo ngo,fold', sortOrder: 30),
    ],
  ),
];
