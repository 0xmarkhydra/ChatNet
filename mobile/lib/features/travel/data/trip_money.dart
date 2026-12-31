import '../../../core/utils/locale_number.dart';

/// Amounts travel as integer minor units, so nothing here uses a double.
const _noDecimals = {'JPY', 'KRW', 'VND', 'CLP', 'ISK', 'XAF', 'XOF', 'XPF'};
const _threeDecimals = {'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'};

/// Currencies offered in the forms. Any other code from the server still shows.
const tripCurrencies = [
  'VND',
  'JPY',
  'KRW',
  'THB',
  'USD',
  'EUR',
  'SGD',
  'AUD',
  'CNY',
  'TWD',
];

int moneyDigits(String currency) => _noDecimals.contains(currency)
    ? 0
    : _threeDecimals.contains(currency)
    ? 3
    : 2;

/// Reads "5400", "5.400", "12,50" or "1,234.50". Returns null when unclear.
int? parseMoney(String text, String currency) {
  final digits = moneyDigits(currency);
  final match =
      (digits == 3
              ? RegExp(r'^(\d{1,12})(?:[.,](\d{1,3}))?$')
              : RegExp(
                  r'^(\d{1,3}(?:[., ]\d{3}){1,3}|\d{1,12})(?:[.,](\d{1,2}))?$',
                ))
          .firstMatch(text.trim());
  if (match == null) return null;
  final fraction = match.group(2) ?? '';
  if (fraction.length > digits) return null;
  final whole = match.group(1)!.replaceAll(RegExp(r'\D'), '');
  return int.parse('$whole${fraction.padRight(digits, '0')}');
}

/// "142.800 JPY" in Vietnamese, "142,800 JPY" in English.
String formatMoney(int minor, String currency, {required String locale}) {
  final digits = moneyDigits(currency);
  final raw = '${minor.abs()}'.padLeft(digits + 1, '0');
  final whole = raw.substring(0, raw.length - digits);
  final fraction = raw.substring(raw.length - digits);
  final format = numberFormatOf(locale);
  final grouped = format.format(int.parse(whole));
  final decimals = int.parse('0$fraction') == 0
      ? ''
      : format.symbols.DECIMAL_SEP +
            fraction.split('').map((d) => format.format(int.parse(d))).join();
  return '${minor < 0 ? '-' : ''}$grouped$decimals $currency';
}

/// The value placed back in a text field: no grouping, dot for decimals.
String editMoney(int minor, String currency) {
  final digits = moneyDigits(currency);
  if (digits == 0) return '$minor';
  final raw = '$minor'.padLeft(digits + 1, '0');
  final split = raw.length - digits;
  final fraction = raw.substring(split);
  return int.parse(fraction) == 0
      ? raw.substring(0, split)
      : '${raw.substring(0, split)}.$fraction';
}
