import 'package:flutter/widgets.dart';

/// Height of the floating bottom navigation dock on phones.
const double kSocoDockHeight = 74;

/// Gap the dock keeps from the bottom edge when the device has no safe-area
/// inset of its own.
const double kSocoDockMargin = 16;

/// Space between the last item of a page and the top of the dock.
const double kSocoDockBreathingRoom = 16;

/// Distance from the bottom of the page body to the dock's bottom edge.
double socoDockMargin(BuildContext context) =>
    (kSocoDockMargin - MediaQuery.viewPaddingOf(context).bottom)
        .clamp(0.0, kSocoDockMargin)
        .toDouble();

/// Tells the pages inside the home shell how much of their bottom edge the
/// floating navigation dock covers.
///
/// Scrollable pages end with `SocoNavClearance.of(context)` worth of padding
/// so their last row can scroll fully above the dock. The dock area is zero
/// on wide layouts, where the navigation sits below the page instead of over
/// it, and when the dock is hidden (an open conversation).
class SocoNavClearance extends InheritedWidget {
  const SocoNavClearance({
    super.key,
    required this.bottom,
    required super.child,
  });

  /// Dock height plus its margin; zero when no dock floats over the page.
  final double bottom;

  /// Bottom padding for the end of a scrollable page: the area the dock
  /// covers plus [kSocoDockBreathingRoom], so the last row always ends that
  /// far above the dock (or above the screen edge when there is no dock).
  static double of(BuildContext context) =>
      dockOf(context) + kSocoDockBreathingRoom;

  /// The area the dock itself covers, without breathing room: for bars pinned
  /// to the bottom of a page that should sit right above the dock.
  static double dockOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SocoNavClearance>()?.bottom ??
      0;

  @override
  bool updateShouldNotify(SocoNavClearance oldWidget) =>
      oldWidget.bottom != bottom;
}
