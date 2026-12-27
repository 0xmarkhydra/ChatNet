import 'dart:convert';

/// Shared appearance model for a user's digital travel passport, matching
/// `/api/feed/travel/passports/{username}` -> `appearance` and
/// `PUT /api/feed/travel/me/appearance`.
enum PassportFoil { sky, gold, rose, emerald }

const int kMaxPassportStickers = 4;
const int kMaxPassportTagline = 140;
const int kMaxPassportPhotos = 4;
const int kMaxPassportPhotoCaption = 40;

class PassportPhoto {
  const PassportPhoto({
    required this.slot,
    required this.url,
    this.caption = '',
  });

  final int slot; // 1..4
  final String url;
  final String caption;

  Map<String, dynamic> toJson() => {
    'slot': slot,
    'url': url,
    'caption': caption,
  };

  static PassportPhoto? fromJson(Map<String, dynamic> json) {
    final slot = json['slot'];
    final url = json['url']?.toString().trim() ?? '';
    if (slot is! int || slot < 1 || slot > kMaxPassportPhotos || url.isEmpty) {
      return null;
    }
    final rawCaption = (json['caption']?.toString() ?? '').trim();
    final caption = rawCaption.length > kMaxPassportPhotoCaption
        ? rawCaption.substring(0, kMaxPassportPhotoCaption)
        : rawCaption;
    return PassportPhoto(slot: slot, url: url, caption: caption);
  }

  static List<PassportPhoto> listFromJson(dynamic raw) {
    if (raw is! List) return const [];
    final seen = <int>{};
    final out = <PassportPhoto>[];
    for (final entry in raw) {
      if (out.length >= kMaxPassportPhotos) break;
      if (entry is Map) {
        final parsed = fromJson(Map<String, dynamic>.from(entry));
        if (parsed != null && seen.add(parsed.slot)) {
          out.add(parsed);
        }
      }
    }
    out.sort((a, b) => a.slot.compareTo(b.slot));
    return List.unmodifiable(out);
  }
}

class PassportSlotSpec {
  const PassportSlotSpec({
    required this.id,
    required this.target,
    required this.x,
    required this.y,
    required this.scale,
    required this.rotate,
  });

  final String id;
  final String target; // 'identity' | 'provinces' | 'countries'
  final double x;
  final double y;
  final double scale;
  final double rotate;
}

/// Canonical fixed slots on inside pages only (the cover stays clean and
/// sticker-free).
const List<PassportSlotSpec> kPassportSlots = [
  PassportSlotSpec(id: 'id-tr', target: 'identity', x: 84, y: 22, scale: 0.85, rotate: 8),
  PassportSlotSpec(id: 'id-br', target: 'identity', x: 84, y: 74, scale: 0.85, rotate: -7),
  PassportSlotSpec(id: 'prov-br', target: 'provinces', x: 76, y: 76, scale: 0.9, rotate: 8),
  PassportSlotSpec(id: 'ctry-br', target: 'countries', x: 76, y: 76, scale: 0.9, rotate: -9),
];

final Map<String, PassportSlotSpec> _kPassportSlotMap = {
  for (final slot in kPassportSlots) slot.id: slot,
};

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
  final String target;
  final double x;
  final double y;
  final double scale;
  final double rotate;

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
    final slotId = json['id']?.toString().trim() ?? '';
    final spec = _kPassportSlotMap[slotId];
    final url = json['url']?.toString().trim() ?? '';
    if (spec == null || !isSafePassportStickerUrl(url)) return null;
    return PassportStickerPlacement(
      id: spec.id,
      url: url,
      target: spec.target,
      x: spec.x,
      y: spec.y,
      scale: spec.scale,
      rotate: spec.rotate,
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

  List<PassportStickerPlacement> stickersFor(String target) =>
      stickers.where((s) => s.target == target).toList(growable: false);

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
