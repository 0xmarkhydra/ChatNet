import 'package:flutter/material.dart';

import '../../api.dart';
import '../../theme.dart' show buildSocoTheme;

/// App-wide dark appearance.
///
/// Screens that are on the Sovo role tokens (`context.sovo`) are drawn with a
/// real dark palette through `MaterialApp.darkTheme`. Screens that still use
/// hard-coded light colours are wrapped in [LegacyDarkScope], which keeps the
/// old repaint (invert + 180° hue-rotate, so brand blues stay blue) for that
/// subtree only. Remove a screen's [LegacyDarkScope] once it is on tokens.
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

/// The light theme that legacy screens are drawn with before the dark-mode
/// filter repaints them (top-level finals are created on first use).
final ThemeData _legacyLightTheme = buildSocoTheme(Brightness.light);

/// Keeps the old colour-inversion dark mode for a subtree whose colours are
/// still hard-coded for light. Does nothing in light mode.
class LegacyDarkScope extends StatelessWidget {
  const LegacyDarkScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: darkModeNotifier,
    builder: (context, dark, _) =>
        dark ? _LegacyDarkFilter.apply(context, child) : child,
  );
}

/// Marks a filtered subtree. It is an [InheritedTheme], so sheets and dialogs
/// opened from a legacy screen are filtered the same way.
class _LegacyDarkFilter extends InheritedTheme {
  const _LegacyDarkFilter({required super.child});

  static Widget apply(BuildContext context, Widget child) {
    if (context.getInheritedWidgetOfExactType<_LegacyDarkFilter>() != null) {
      return child;
    }
    return _LegacyDarkFilter(
      child: ColorFiltered(
        colorFilter: darkModeFilter,
        child: Theme(data: _legacyLightTheme, child: child),
      ),
    );
  }

  @override
  Widget wrap(BuildContext context, Widget child) => apply(context, child);

  @override
  bool updateShouldNotify(_LegacyDarkFilter oldWidget) => false;
}

/// Wrap photos and avatars so they keep their colours inside a
/// [LegacyDarkScope] (the filter is applied once more, which cancels it).
/// Outside a legacy scope, real dark mode never recolours images.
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
  Widget build(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LegacyDarkFilter>() == null
      ? child
      : ColorFiltered(colorFilter: darkModeFilter, child: child);
}

/// Page transitions that put every pushed route not yet on tokens in a
/// [LegacyDarkScope]. The app's first route (sign-in or the home shell) is
/// drawn with the real dark theme.
class LegacyDarkTransitionsBuilder extends PageTransitionsBuilder {
  const LegacyDarkTransitionsBuilder(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    route.settings.name == Navigator.defaultRouteName
        ? child
        : LegacyDarkScope(child: child),
  );
}
