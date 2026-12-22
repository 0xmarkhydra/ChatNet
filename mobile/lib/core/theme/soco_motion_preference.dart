import 'package:flutter/material.dart';

import '../../api.dart';

/// Local preference; system accessibility settings cannot be overridden.
class SocoMotionPreference extends ValueNotifier<bool> {
  SocoMotionPreference(this._api) : super(false);

  static const storageKey = 'soco.motion.reduce';
  final Api _api;
  int _revision = 0;
  bool _disposed = false;
  Future<void> _writes = Future<void>.value();

  Future<void> restore() async {
    final revision = _revision;
    try {
      final saved = await _api.storage.read(key: storageKey);
      if (!_disposed && revision == _revision) value = saved == '1';
    } catch (_) {
      // Keep the default or the selection already made in this session.
    }
  }

  Future<void> setReduced(bool next) {
    ++_revision;
    value = next;
    _writes = _writes.then((_) async {
      try {
        await _api.storage.write(key: storageKey, value: next ? '1' : '0');
      } catch (_) {
        // The active preference still applies for this session.
      }
    });
    return _writes;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class SocoMotionScope extends InheritedNotifier<SocoMotionPreference> {
  const SocoMotionScope({
    super.key,
    required SocoMotionPreference preference,
    required super.child,
  }) : super(notifier: preference);

  static SocoMotionPreference? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SocoMotionScope>()?.notifier;
}

class SocoMotionMedia extends StatelessWidget {
  const SocoMotionMedia({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final reduced = SocoMotionScope.maybeOf(context)?.value ?? false;
    if (!reduced || media.disableAnimations) return child;
    return MediaQuery(
      data: media.copyWith(disableAnimations: true),
      child: child,
    );
  }
}
