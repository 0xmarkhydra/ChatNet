import 'dart:convert';

/// Shared appearance model for a user's digital travel passport, matching
/// `/api/feed/travel/passports/{username}` -> `appearance` and
/// `PUT /api/feed/travel/me/appearance`.
enum PassportFoil { sky, gold, rose, emerald }

const int kMaxPassportStickers = 8;
const int kMaxPassportTagline = 40;

class PassportStickerPlacement {
  const PassportStickerPlacement({
    required this.id,
    required this.url,
    required this.target,
    required this.x,
    required this.y,
    this.scale = 1.0,
    this.rotate = 0.0,
  });

  final String id;
  final String url;
  final String target; // 'cover' | 'identity'
  final double x;
  final double y;
  final double scale;
  final double rotate;

  bool get isCover => target == 'cover';

  String? get assetPath =>
      isSafePassportStickerUrl(url) ? 'assets$url' : null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'target': target,
    'x': x,
    'y': y,
    'scale': scale,
    'rotate': rotate,
  };

  static PassportStickerPlacement? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final url = json['url']?.toString().trim() ?? '';
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(id)) return null;
    if (!isSafePassportStickerUrl(url)) return null;
    final target = json['target'] == 'identity' ? 'identity' : 'cover';
    double numOr(dynamic raw, double fallback, double min, double max) {
      final value = raw is num && raw.isFinite ? raw.toDouble() : fallback;
      return value.clamp(min, max);
    }

    final rawScale = json['scale'];
    final scaleVal = rawScale is num && rawScale.isFinite && rawScale != 0
        ? rawScale.toDouble().clamp(0.6, 1.6)
        : 1.0;

    return PassportStickerPlacement(
      id: id,
      url: url,
      target: target,
      x: numOr(json['x'], 50, 8, 92),
      y: numOr(json['y'], 50, 8, 92),
      scale: scaleVal,
      rotate: numOr(json['rotate'], 0, -45, 45),
    );
  }
}

class PassportAppearance {
  const PassportAppearance({
    this.designId,
    this.material = 'leather',
    this.foil = PassportFoil.sky,
    this.tagline = '',
    this.stickers = const [],
  });

  final String? designId;
  final String material; // 'leather' | 'fabric' | 'plastic'
  final PassportFoil foil;
  final String tagline;
  final List<PassportStickerPlacement> stickers;

  List<PassportStickerPlacement> get coverStickers =>
      stickers.where((s) => s.target == 'cover').toList(growable: false);

  List<PassportStickerPlacement> get identityStickers =>
      stickers.where((s) => s.target == 'identity').toList(growable: false);

  Map<String, dynamic> toJson() => {
    'designId': designId,
    'material': material,
    'foil': foil.name,
    'tagline': tagline,
    'stickers': stickers.map((s) => s.toJson()).toList(growable: false),
  };

  static PassportAppearance? fromJson(dynamic raw) {
    final map = raw is String ? jsonDecode(raw) : raw;
    if (map is! Map) return null;
    final designRaw = map['designId']?.toString().trim();
    final designId =
        designRaw != null && RegExp(r'^[0-9]{2}$').hasMatch(designRaw)
            ? designRaw
            : null;
    final matRaw = map['material']?.toString() ?? 'leather';
    final material = const {'leather', 'fabric', 'plastic'}.contains(matRaw)
        ? matRaw
        : 'leather';
    final foilRaw = map['foil']?.toString() ?? 'sky';
    final foil = PassportFoil.values.firstWhere(
      (value) => value.name == foilRaw,
      orElse: () => PassportFoil.sky,
    );
    final rawTag = (map['tagline']?.toString() ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final tagline = rawTag.length > kMaxPassportTagline
        ? rawTag.substring(0, kMaxPassportTagline)
        : rawTag;

    final seen = <String>{};
    final stickers = <PassportStickerPlacement>[];
    final rawList = map['stickers'];
    if (rawList is List) {
      for (final entry in rawList) {
        if (stickers.length >= kMaxPassportStickers) break;
        if (entry is Map) {
          final parsed = PassportStickerPlacement.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (parsed != null && seen.add(parsed.id)) {
            stickers.add(parsed);
          }
        }
      }
    }
    return PassportAppearance(
      designId: designId,
      material: material,
      foil: foil,
      tagline: tagline,
      stickers: List.unmodifiable(stickers),
    );
  }
}

bool isSafePassportStickerUrl(String url) {
  if (!url.startsWith('/stickers/') ||
      url.contains('..') ||
      url.length > 160) {
    return false;
  }
  return url.endsWith('.webp') || url.endsWith('.png');
}
