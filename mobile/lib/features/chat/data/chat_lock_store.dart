import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../api.dart';

/// CH-01h / CH-01i / CH-01j: chat lock state and PIN.
///
/// The server owns the PIN, the failed attempts and the locked conversations.
/// It leaves locked conversations out of every list until this session is
/// unlocked. Only the demo keeps the PIN on the device.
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

  /// The server names these only while unlocked; after locking again the last
  /// known ids stay, so the rooms do not flash back into the inbox.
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

  ChatLockState copyWith({
    bool? unlocked,
    Set<int>? lockedRoomIds,
    int? failedAttempts,
    DateTime? lockedUntil,
  }) => ChatLockState(
    hasPin: hasPin,
    unlocked: unlocked ?? this.unlocked,
    lockedRoomIds: lockedRoomIds ?? this.lockedRoomIds,
    failedAttempts: failedAttempts ?? this.failedAttempts,
    lockedUntil: lockedUntil ?? this.lockedUntil,
  );
}

enum PinCheckResult { ok, wrong, lockedOut, failed }

class ChatLockStore {
  ChatLockStore(this.api);

  static const storageKey = 'soco.chatlock.v1';
  static const pinLength = 6;
  static const maxAttemptsBeforeLockout = 5;
  static const _path = '/api/chat-lock';

  final Api api;
  final ValueNotifier<ChatLockState> state = ValueNotifier<ChatLockState>(
    const ChatLockState(),
  );

  Timer? _expiry;
  bool _disposed = false;

  String? _salt;
  String? _digest;

  void _set(ChatLockState next) {
    if (!_disposed) state.value = next;
  }

  /// Salted iterative hash of the demo PIN.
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

  /// Reads the state. Keeps the last one when the server cannot be reached.
  Future<void> load() async {
    if (api.isDemo) return _loadDemo();
    try {
      await _readServer();
    } catch (_) {
      // Locked rooms are still left out by the server.
    }
  }

  Future<void> _readServer() async {
    final epoch = api.generation;
    final data = object(await api.request('GET', _path));
    if (epoch != api.generation) return;
    final unlocked = data['unlocked'] == true;
    _set(
      ChatLockState(
        hasPin: data['enabled'] == true,
        unlocked: unlocked,
        lockedRoomIds: data['enabled'] != true
            ? const {}
            : unlocked
            ? {
                for (final id in data['lockedConversationIds'] as List? ?? [])
                  (id as num).toInt(),
              }
            : state.value.lockedRoomIds,
      ),
    );
    _expiry?.cancel();
    final expires = DateTime.tryParse('${data['unlockExpiresAt']}');
    if (unlocked && expires != null && !_disposed) {
      final left = expires.difference(DateTime.now());
      _expiry = Timer(left.isNegative ? Duration.zero : left, () {
        _set(state.value.copyWith(unlocked: false));
      });
    }
  }

  Future<void> _loadDemo() async {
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
      _set(
        ChatLockState(
          hasPin: _salt != null && _digest != null,
          lockedRoomIds: ids,
          failedAttempts: (data['failed'] as num?)?.toInt() ?? 0,
          lockedUntil: DateTime.tryParse(data['until']?.toString() ?? ''),
        ),
      );
    } catch (_) {
      /* Keep default empty state if storage cannot be read. */
    }
  }

  Future<void> _persistDemo() async {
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

  /// Creates the PIN, or replaces it. The server wants the account password.
  /// Throws an [ApiError] when it refuses.
  Future<void> setPin(String pin, {String password = ''}) async {
    if (!api.isDemo) {
      await api.request('PUT', '$_path/pin', {
        'pin': pin,
        'password': password,
      });
      _set(
        ChatLockState(
          hasPin: true,
          unlocked: true,
          lockedRoomIds: state.value.lockedRoomIds,
        ),
      );
      return load();
    }
    final salt = _randomSalt();
    _salt = salt;
    _digest = digestPin(salt, pin);
    _set(
      ChatLockState(
        hasPin: true,
        unlocked: true,
        lockedRoomIds: state.value.lockedRoomIds,
      ),
    );
    await _persistDemo();
  }

  Future<PinCheckResult> unlock(String pin, {DateTime? now}) async {
    final clock = now ?? DateTime.now();
    final current = state.value;
    if (!current.hasPin) return PinCheckResult.ok;
    if (current.isTemporarilyLocked(clock)) return PinCheckResult.lockedOut;
    if (!api.isDemo) return _unlockServer(pin, clock);
    final salt = _salt;
    final digest = _digest;
    if (salt != null && digest != null && digestPin(salt, pin) == digest) {
      _set(
        ChatLockState(
          hasPin: true,
          unlocked: true,
          lockedRoomIds: current.lockedRoomIds,
        ),
      );
      await _persistDemo();
      return PinCheckResult.ok;
    }
    final nextFailed = current.failedAttempts + 1;
    DateTime? until;
    if (nextFailed >= maxAttemptsBeforeLockout) {
      final exponent = nextFailed - maxAttemptsBeforeLockout;
      final minutes = (1 << exponent.clamp(0, 10)).clamp(1, 1440);
      until = clock.add(Duration(minutes: minutes));
    }
    _set(
      current.copyWith(
        unlocked: false,
        failedAttempts: nextFailed,
        lockedUntil: until,
      ),
    );
    await _persistDemo();
    return until != null ? PinCheckResult.lockedOut : PinCheckResult.wrong;
  }

  Future<PinCheckResult> _unlockServer(String pin, DateTime clock) async {
    try {
      await api.request('POST', '$_path/unlock', {'pin': pin});
      // The ids of the locked rooms come with the next read.
      await _readServer();
      return PinCheckResult.ok;
    } on ApiError catch (error) {
      if (error.status == 403) return PinCheckResult.wrong;
      if (error.status != 429) return PinCheckResult.failed;
      _set(
        state.value.copyWith(
          unlocked: false,
          lockedUntil: clock.add(Duration(seconds: error.retryAfter ?? 60)),
        ),
      );
      return PinCheckResult.lockedOut;
    }
  }

  /// Hides the locked rooms at once. Throws when the server did not confirm.
  Future<void> lockNow() async {
    if (!state.value.hasPin) return;
    _expiry?.cancel();
    _set(state.value.copyWith(unlocked: false));
    if (!api.isDemo) await api.request('POST', '$_path/lock');
  }

  /// Throws an [ApiError] when the server refuses; 423 asks for the PIN first.
  Future<void> toggleRoomLock(int roomId, bool lock) async {
    if (!api.isDemo) {
      await api.request(
        lock ? 'PUT' : 'DELETE',
        '/api/conversations/$roomId/lock',
      );
    }
    final next = Set<int>.from(state.value.lockedRoomIds);
    if (lock) {
      next.add(roomId);
    } else {
      next.remove(roomId);
    }
    _set(state.value.copyWith(lockedRoomIds: next));
    if (api.isDemo) await _persistDemo();
  }

  /// Turns the lock off: every locked conversation returns to the inbox.
  Future<void> resetAll({String password = ''}) async {
    if (!api.isDemo) {
      await api.request('DELETE', '$_path/pin', {'password': password});
    }
    _expiry?.cancel();
    _salt = null;
    _digest = null;
    _set(const ChatLockState());
    if (!api.isDemo) return;
    try {
      await api.storage.delete(key: storageKey);
    } catch (_) {
      /* Session state already cleared. */
    }
  }

  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    state.dispose();
  }
}
