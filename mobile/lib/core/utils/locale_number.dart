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
