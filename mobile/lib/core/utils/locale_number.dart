import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../localization.dart';

/// Number format of an app language; a language without data reads as English.
NumberFormat numberFormatOf(String locale) => NumberFormat.decimalPattern(
  Intl.verifiedLocale(
    locale,
    NumberFormat.localeExists,
    onFailure: (_) => 'en',
  ),
);

/// [value] in the app language with exactly [digits] decimals.
String localeDecimal(BuildContext context, num value, {int digits = 1}) =>
    (numberFormatOf(UiTranslations.localeOf(context))
          ..minimumFractionDigits = digits
          ..maximumFractionDigits = digits)
        .format(value);

/// [count] as people read it at a glance: 999, 4,2K, 24,8K.
String compactCount(BuildContext context, int count) {
  if (count < 1000) return '$count';
  final tenths = (count / 100).round();
  return '${localeDecimal(context, tenths / 10, digits: tenths % 10 == 0 ? 0 : 1)}K';
}
