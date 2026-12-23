import 'package:flutter/foundation.dart';

import '../../api.dart';

/// IA-003: how much room each inbox row takes. Body text stays at 14px or
/// larger and touch targets stay at 44px or larger in every level.
enum SocoDensity {
  compact(rowHeight: 56, rowPadding: 4),
  balanced(rowHeight: 68, rowPadding: 7),
  comfortable(rowHeight: 80, rowPadding: 12);

  const SocoDensity({required this.rowHeight, required this.rowPadding});

  final double rowHeight;
  final double rowPadding;
}

final ValueNotifier<SocoDensity> densityNotifier = ValueNotifier<SocoDensity>(
  SocoDensity.balanced,
);

const densityStorageKey = 'soco.ui.density';

SocoDensity densityFromStorage(String? value) => SocoDensity.values.firstWhere(
  (density) => density.name == value,
  orElse: () => SocoDensity.balanced,
);

Future<void> loadDensity(Api api) async {
  try {
    densityNotifier.value = densityFromStorage(
      await api.storage.read(key: densityStorageKey),
    );
  } catch (_) {
    densityNotifier.value = SocoDensity.balanced;
  }
}

Future<void> setDensity(Api api, SocoDensity value) async {
  densityNotifier.value = value;
  try {
    await api.storage.write(key: densityStorageKey, value: value.name);
  } catch (_) {
    /* Preference stays for this session only. */
  }
}
