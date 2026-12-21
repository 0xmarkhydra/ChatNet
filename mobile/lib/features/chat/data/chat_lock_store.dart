import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../api.dart';

/// CH-01h / CH-01i / CH-01j: local device Chat Lock state & PIN store.
///
/// NOTE: Server-side filtering (`/api/chat-lock/*` and `423 Locked`) is not
/// wired on the backend yet. This store provides local device UI protection
/// persisted in [Api.storage] so locked conversations stay hidden behind a
/// 6-digit PIN and temporary lockout after repeated failures.
class ChatLockState {
  const ChatLockState({
    this.hasPin = false,
    this.unlocked = false,
    this.lockedRoomIds = const {},
    this.failedAttempts = 0,
    this.lockedUntil,
  });

  final bool hasPin;
  final bool unlocked;
  final Set<int> lockedRoomIds;
  final int failedAttempts;
  final DateTime? lockedUntil;

  bool isTemporarilyLocked([DateTime? now]) {
    final until = lockedUntil;
    if (until == null) return false;
    return (now ?? DateTime.now()).isBefore(until);
  }

  int remainingLockSeconds([DateTime? now]) {
    final until = lockedUntil;
    if (until == null) return 0;
    final diff = until.difference(now ?? DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  bool isRoomHidden(int roomId) =>
      hasPin && !unlocked && lockedRoomIds.contains(roomId);
}

enum PinCheckResult { ok, wrong, lockedOut }

class ChatLockStore {
  ChatLockStore(this.api);

  static const storageKey = 'soco.chatlock.v1';
  static const pinLength = 6;
  static const maxAttemptsBeforeLockout = 5;

  final Api api;
  final ValueNotifier<ChatLockState> state = ValueNotifier<ChatLockState>(
    const ChatLockState(),
  );

  String? _salt;
  String? _digest;

  /// Salted iterative hash (client-side only; zero external dependencies).
  static String digestPin(String salt, String pin) {
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    final input = utf8.encode('$salt:$pin:soco-lock-v1');
    for (var round = 0; round < 2048; round++) {
      for (final b in input) {
        h1 = ((h1 ^ b) * 0x01000193) & 0xffffffff;
        h2 = ((h2 ^ (b + round)) * 0x85ebca6b) & 0xffffffff;
      }
      h1 = ((h1 ^ h2) * 0xc2b2ae35) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}'
        '${h2.toRadixString(16).padLeft(8, '0')}';
  }

  static String _randomSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(12, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  Future<void> load() async {
    try {
      final raw = await api.storage.read(key: storageKey);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return;
      _salt = data['salt']?.toString();
      _digest = data['digest']?.toString();
      final ids = ((data['rooms'] as List?) ?? const [])
          .map((e) => (e as num?)?.toInt())
          .whereType<int>()
          .toSet();
      final failed = (data['failed'] as num?)?.toInt() ?? 0;
      final until = DateTime.tryParse(data['until']?.toString() ?? '');
      state.value = ChatLockState(
        hasPin: _salt != null && _digest != null,
        unlocked: false,
        lockedRoomIds: ids,
        failedAttempts: failed,
        lockedUntil: until,
      );
    } catch (_) {
      /* Keep default empty state if storage cannot be read. */
    }
  }

  Future<void> _persist() async {
    final current = state.value;
    try {
      await api.storage.write(
        key: storageKey,
        value: jsonEncode({
          'salt': _salt,
          'digest': _digest,
          'rooms': current.lockedRoomIds.toList(),
          'failed': current.failedAttempts,
          'until': current.lockedUntil?.toIso8601String(),
        }),
      );
    } catch (_) {
      /* Keep in memory for this session. */
    }
  }

  Future<void> setPin(
    String pin, {
    String password = '',
    String currentPin = '',
  }) async {
    if (!api.isDemo && (password.isNotEmpty || currentPin.isNotEmpty)) {
      try {
        await api.request('PUT', '/api/chat-lock/pin', {
          'pin': pin,
          if (password.isNotEmpty) 'password': password,
          if (currentPin.isNotEmpty) 'currentPin': currentPin,
        });
      } catch (_) {
        /* Fall back to local lock when server route is unreachable. */
      }
    }
    final salt = _randomSalt();
    _salt = salt;
    _digest = digestPin(salt, pin);
    state.value = ChatLockState(
      hasPin: true,
      unlocked: true,
      lockedRoomIds: state.value.lockedRoomIds,
    );
    await _persist();
  }

  Future<PinCheckResult> unlock(String pin, {DateTime? now}) async {
    final clock = now ?? DateTime.now();
    final current = state.value;
    if (!current.hasPin) return PinCheckResult.ok;
    if (current.isTemporarilyLocked(clock)) return PinCheckResult.lockedOut;
    final salt = _salt;
    final digest = _digest;
    if (salt != null && digest != null && digestPin(salt, pin) == digest) {
      state.value = ChatLockState(
        hasPin: true,
        unlocked: true,
        lockedRoomIds: current.lockedRoomIds,
      );
      await _persist();
      return PinCheckResult.ok;
    }
    final nextFailed = current.failedAttempts + 1;
    DateTime? until;
    if (nextFailed >= maxAttemptsBeforeLockout) {
      final exponent = nextFailed - maxAttemptsBeforeLockout;
      final minutes = (1 << exponent.clamp(0, 10)).clamp(1, 1440);
      until = clock.add(Duration(minutes: minutes));
    }
    state.value = ChatLockState(
      hasPin: true,
      unlocked: false,
      lockedRoomIds: current.lockedRoomIds,
      failedAttempts: nextFailed,
      lockedUntil: until,
    );
    await _persist();
    return until != null ? PinCheckResult.lockedOut : PinCheckResult.wrong;
  }

  void lockNow() {
    if (!state.value.hasPin) return;
    if (!api.isDemo) {
      api.request('POST', '/api/chat-lock/lock').catchError((Object _) {});
    }
    state.value = ChatLockState(
      hasPin: true,
      unlocked: false,
      lockedRoomIds: state.value.lockedRoomIds,
      failedAttempts: state.value.failedAttempts,
      lockedUntil: state.value.lockedUntil,
    );
  }

  Future<void> toggleRoomLock(int roomId, bool lock) async {
    if (!api.isDemo) {
      try {
        await api.request(
          lock ? 'PUT' : 'DELETE',
          '/api/conversations/$roomId/lock',
        );
      } catch (_) {
        /* Keep local lock state synchronized when offline. */
      }
    }
    final next = Set<int>.from(state.value.lockedRoomIds);
    if (lock) {
      next.add(roomId);
    } else {
      next.remove(roomId);
    }
    state.value = ChatLockState(
      hasPin: state.value.hasPin,
      unlocked: state.value.unlocked,
      lockedRoomIds: next,
      failedAttempts: state.value.failedAttempts,
      lockedUntil: state.value.lockedUntil,
    );
    await _persist();
  }

  /// Resets the PIN and returns all locked conversations to the normal inbox.
  Future<void> resetAll() async {
    _salt = null;
    _digest = null;
    state.value = const ChatLockState();
    try {
      await api.storage.delete(key: storageKey);
    } catch (_) {
      /* Session state already cleared. */
    }
  }

  void dispose() => state.dispose();
}
