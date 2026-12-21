import 'package:flutter/material.dart';

import '../../api.dart';

/// DS-007: the appearance the person chose. [SocoAppearance.system] follows
/// the device's light or dark setting.
enum SocoAppearance { light, dark, system }

final ValueNotifier<SocoAppearance> appearanceNotifier =
    ValueNotifier<SocoAppearance>(SocoAppearance.light);

/// App-wide dark appearance actually painted right now. The light UI is
/// repainted through an invert + 180° hue-rotate matrix (brand blues stay
/// blue), and photos are passed through the same matrix once more via
/// [DarkImageGuard] so they keep their natural colours.
final ValueNotifier<bool> darkModeNotifier = ValueNotifier<bool>(false);

const _storageKey = 'soco.theme.dark';

bool _platformIsDark() =>
    WidgetsBinding.instance.platformDispatcher.platformBrightness ==
    Brightness.dark;

void _applyAppearance(SocoAppearance value) {
  appearanceNotifier.value = value;
  darkModeNotifier.value = switch (value) {
    SocoAppearance.light => false,
    SocoAppearance.dark => true,
    SocoAppearance.system => _platformIsDark(),
  };
}

const ColorFilter darkModeFilter = ColorFilter.matrix(<double>[
  0.574, -1.43, -0.144, 0, 255, //
  -0.426, -0.43, -0.144, 0, 255, //
  -0.426, -1.43, 0.856, 0, 255, //
  0, 0, 0, 1, 0, //
]);

Future<void> loadDarkMode(Api api) async {
  try {
    final stored = await api.storage.read(key: _storageKey);
    _applyAppearance(switch (stored) {
      '1' => SocoAppearance.dark,
      'system' => SocoAppearance.system,
      _ => SocoAppearance.light,
    });
  } catch (_) {
    /* The theme falls back to light without local storage. */
  }
}

Future<void> setAppearance(Api api, SocoAppearance value) async {
  _applyAppearance(value);
  try {
    await api.storage.write(
      key: _storageKey,
      value: switch (value) {
        SocoAppearance.light => '0',
        SocoAppearance.dark => '1',
        SocoAppearance.system => 'system',
      },
    );
  } catch (_) {
    /* Preference stays for this session only. */
  }
}

Future<void> setDarkMode(Api api, bool value) =>
    setAppearance(api, value ? SocoAppearance.dark : SocoAppearance.light);

class DarkModeScope extends StatefulWidget {
  const DarkModeScope({
    super.key,
    required this.child,
    this.legacyFilter = true,
  });
  final Widget child;
  final bool legacyFilter;
  @override
  State<DarkModeScope> createState() => _DarkModeScopeState();
}

class _DarkModeScopeState extends State<DarkModeScope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (appearanceNotifier.value == SocoAppearance.system) {
      darkModeNotifier.value = _platformIsDark();
    }
  }

  @override
  Widget build(BuildContext context) => _DarkRenderMode(
    legacyFilter: widget.legacyFilter,
    child: widget.legacyFilter
        ? ValueListenableBuilder<bool>(
            valueListenable: darkModeNotifier,
            builder: (context, dark, _) => dark
                ? ColorFiltered(
                    colorFilter: darkModeFilter,
                    child: widget.child,
                  )
                : widget.child,
          )
        : widget.child,
  );
}

class _DarkRenderMode extends InheritedWidget {
  const _DarkRenderMode({required this.legacyFilter, required super.child});

  final bool legacyFilter;

  @override
  bool updateShouldNotify(_DarkRenderMode oldWidget) =>
      oldWidget.legacyFilter != legacyFilter;
}

/// Wrap photos and avatars so they are not recoloured in dark mode.
class DarkImageGuard extends StatelessWidget {
  const DarkImageGuard({super.key, required this.child});

  static Widget frame(
    BuildContext context,
    Widget child,
    int? frame,
    bool synchronous,
  ) => frame == null && !synchronous ? child : DarkImageGuard(child: child);
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final mode = context.dependOnInheritedWidgetOfExactType<_DarkRenderMode>();
    if (mode?.legacyFilter == false) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: darkModeNotifier,
      builder: (context, dark, _) => dark
          ? ColorFiltered(colorFilter: darkModeFilter, child: child)
          : child,
    );
  }
}
