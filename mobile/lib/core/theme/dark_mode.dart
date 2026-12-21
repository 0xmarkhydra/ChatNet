import 'package:flutter/material.dart';

import '../../api.dart';

/// App-wide dark appearance. The light UI is repainted through an
/// invert + 180° hue-rotate matrix (brand blues stay blue), and photos are
/// passed through the same matrix once more via [DarkImageGuard] so they keep
/// their natural colours.
final ValueNotifier<bool> darkModeNotifier = ValueNotifier<bool>(false);

const _storageKey = 'soco.theme.dark';

const ColorFilter darkModeFilter = ColorFilter.matrix(<double>[
  0.574, -1.43, -0.144, 0, 255, //
  -0.426, -0.43, -0.144, 0, 255, //
  -0.426, -1.43, 0.856, 0, 255, //
  0, 0, 0, 1, 0, //
]);

Future<void> loadDarkMode(Api api) async {
  try {
    darkModeNotifier.value = await api.storage.read(key: _storageKey) == '1';
  } catch (_) {
    /* The theme falls back to light without local storage. */
  }
}

Future<void> setDarkMode(Api api, bool value) async {
  darkModeNotifier.value = value;
  try {
    await api.storage.write(key: _storageKey, value: value ? '1' : '0');
  } catch (_) {
    /* Preference stays for this session only. */
  }
}

class DarkModeScope extends StatelessWidget {
  const DarkModeScope({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: darkModeNotifier,
    builder: (context, dark, _) =>
        dark ? ColorFiltered(colorFilter: darkModeFilter, child: child) : child,
  );
}

/// Wrap photos and avatars so they are not recoloured in dark mode.
class DarkImageGuard extends StatelessWidget {
  const DarkImageGuard({super.key, required this.child});

  /// Apply the correction to decoded frames, never to an error placeholder.
  static Widget frame(
    BuildContext context,
    Widget child,
    int? frame,
    bool synchronous,
  ) => frame == null ? child : DarkImageGuard(child: child);

  final Widget child;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: darkModeNotifier,
    builder: (context, dark, _) =>
        dark ? ColorFiltered(colorFilter: darkModeFilter, child: child) : child,
  );
}
