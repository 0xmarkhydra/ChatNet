import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../../api.dart';

/// DS-009 / FigCraft DS-17b: local personal photo wallpaper settings.
/// Stored only on this device via [Api.storage] (never uploaded automatically).
class ChatPhotoWallpaper {
  const ChatPhotoWallpaper({
    required this.bytes,
    this.dim = defaultDim,
    this.blur = defaultBlur,
  });

  static const double defaultDim = 0.35;
  static const double defaultBlur = 2.0;
  static const int maxBytes = 10 * 1024 * 1024;

  final Uint8List bytes;
  final double dim;
  final double blur;

  String encode() => jsonEncode({
    'dim': dim.clamp(0.0, 0.8),
    'blur': blur.clamp(0.0, 10.0),
    'data': base64Encode(bytes),
  });

  static ChatPhotoWallpaper? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded['data'];
      if (data is! String || data.isEmpty) return null;
      final bytes = base64Decode(data);
      if (bytes.isEmpty) return null;
      final dim = ((decoded['dim'] as num?)?.toDouble() ?? defaultDim).clamp(
        0.0,
        0.8,
      );
      final blur = ((decoded['blur'] as num?)?.toDouble() ?? defaultBlur).clamp(
        0.0,
        10.0,
      );
      return ChatPhotoWallpaper(bytes: bytes, dim: dim, blur: blur);
    } catch (_) {
      return null;
    }
  }
}

/// Longest side of a photo that [shrinkPhotoWallpaper] re-encodes.
const int wallpaperMaxSide = 1600;

/// Scales a photo down to [wallpaperMaxSide] and re-encodes it as PNG.
/// Returns null when the bytes are not a readable image.
Future<Uint8List?> shrinkPhotoWallpaper(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) => width >= height
          ? ui.TargetImageSize(width: min(width, wallpaperMaxSide))
          : ui.TargetImageSize(height: min(height, wallpaperMaxSide)),
    );
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

final ValueNotifier<int> wallpaperPrefsVersion = ValueNotifier<int>(0);

const globalWallpaperStorageKey = 'soco.chat.wallpaper.global';
String roomWallpaperStorageKey(int conversationId) =>
    'soco.chat.wallpaper.room.$conversationId';

Future<ChatPhotoWallpaper?> loadPhotoWallpaper(
  Api api, {
  int? conversationId,
}) async {
  try {
    if (conversationId != null) {
      final roomRaw = await api.storage.read(
        key: roomWallpaperStorageKey(conversationId),
      );
      final room = ChatPhotoWallpaper.decode(roomRaw);
      if (room != null) return room;
    }
    return ChatPhotoWallpaper.decode(
      await api.storage.read(key: globalWallpaperStorageKey),
    );
  } catch (_) {
    return null;
  }
}

Future<void> savePhotoWallpaper(
  Api api,
  ChatPhotoWallpaper wallpaper, {
  int? conversationId,
}) async {
  final key = conversationId == null
      ? globalWallpaperStorageKey
      : roomWallpaperStorageKey(conversationId);
  await api.storage.write(key: key, value: wallpaper.encode());
  wallpaperPrefsVersion.value++;
}

Future<void> clearPhotoWallpaper(Api api, {int? conversationId}) async {
  final key = conversationId == null
      ? globalWallpaperStorageKey
      : roomWallpaperStorageKey(conversationId);
  await api.storage.delete(key: key);
  wallpaperPrefsVersion.value++;
}
