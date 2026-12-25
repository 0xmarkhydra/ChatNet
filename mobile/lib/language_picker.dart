import 'package:soco/core/theme/sovo_colors.dart';
import 'package:flutter/material.dart';

import 'core/widgets/app_icon.dart';
import 'localization.dart';

const languageCatalog = <String, (String, String)>{
  'vi': ('Tiếng Việt', 'Việt Nam'),
  'en': ('English', 'United States'),
  'zh': ('中文', '中国'),
  'ja': ('日本語', '日本'),
  'ko': ('한국어', '대한민국'),
  'th': ('ไทย', 'ประเทศไทย'),
  'id': ('Bahasa Indonesia', 'Indonesia'),
  'ms': ('Bahasa Melayu', 'Malaysia'),
  'fil': ('Filipino', 'Philippines'),
  'fr': ('Français', 'France'),
  'de': ('Deutsch', 'Deutschland'),
  'es': ('Español', 'España'),
  'pt': ('Português', 'Brasil'),
  'it': ('Italiano', 'Italia'),
  'nl': ('Nederlands', 'Nederland'),
  'pl': ('Polski', 'Polska'),
  'ru': ('Русский', 'Россия'),
  'uk': ('Українська', 'Україна'),
  'tr': ('Türkçe', 'Türkiye'),
  'ar': ('العربية', 'العالم العربي'),
  'hi': ('हिन्दी', 'भारत'),
  'bn': ('বাংলা', 'বাংলাদেশ'),
  'ur': ('اردو', 'پاکستان'),
  'fa': ('فارسی', 'ایران'),
  'he': ('עברית', 'ישראל'),
  'sv': ('Svenska', 'Sverige'),
  'da': ('Dansk', 'Danmark'),
  'no': ('Norsk', 'Norge'),
  'fi': ('Suomi', 'Suomi'),
  'cs': ('Čeština', 'Česko'),
  'hu': ('Magyar', 'Magyarország'),
  'ro': ('Română', 'România'),
  'el': ('Ελληνικά', 'Ελλάδα'),
};

const _languageCountry = <String, String>{
  'vi': 'VN',
  'en': 'US',
  'zh': 'CN',
  'ja': 'JP',
  'ko': 'KR',
  'th': 'TH',
  'id': 'ID',
  'ms': 'MY',
  'fil': 'PH',
  'fr': 'FR',
  'de': 'DE',
  'es': 'ES',
  'pt': 'BR',
  'it': 'IT',
  'nl': 'NL',
  'pl': 'PL',
  'ru': 'RU',
  'uk': 'UA',
  'tr': 'TR',
  'ar': 'SA',
  'hi': 'IN',
  'bn': 'BD',
  'ur': 'PK',
  'fa': 'IR',
  'he': 'IL',
  'sv': 'SE',
  'da': 'DK',
  'no': 'NO',
  'fi': 'FI',
  'cs': 'CZ',
  'hu': 'HU',
  'ro': 'RO',
  'el': 'GR',
};

/// Flag emoji for a language's main country, or null when unknown.
String? languageFlag(String code) {
  final country = _languageCountry[code];
  if (country == null) return null;
  return String.fromCharCodes([
    for (final unit in country.codeUnits) 0x1F1E6 + unit - 0x41,
  ]);
}

String languageName(String? code) {
  if (code == 'auto') return 'Theo thiết bị';
  return languageCatalog[code]?.$1 ?? (code?.toUpperCase() ?? 'Tiếng Việt');
}

Future<String?> showLanguagePicker(
  BuildContext context, {
  required String selected,
  required String title,
  bool allowAuto = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) =>
        _LanguagePicker(selected: selected, title: title, allowAuto: allowAuto),
  );
}

class _LanguagePicker extends StatefulWidget {
  const _LanguagePicker({
    required this.selected,
    required this.title,
    required this.allowAuto,
  });

  final String selected;
  final String title;
  final bool allowAuto;

  @override
  State<_LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<_LanguagePicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final normalized = query.trim().toLowerCase();
    final entries = languageCatalog.entries.where((entry) {
      return normalized.isEmpty ||
          '${entry.key} ${entry.value.$1} ${entry.value.$2}'
              .toLowerCase()
              .contains(normalized);
    }).toList();
    return SafeArea(
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * .82).clamp(420, 760),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'common.close'),
                    onPressed: () => Navigator.pop(context),
                    icon: const AppIcon(LucideIcons.x),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                autofocus: true,
                onChanged: (value) => setState(() => query = value),
                decoration: InputDecoration(
                  hintText: tr(context, 'locale.searchPlaceholder'),
                  prefixIcon: const AppIcon(LucideIcons.search),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                children: [
                  if (widget.allowAuto && normalized.isEmpty)
                    _LanguageTile(
                      code: 'auto',
                      name: tr(context, 'locale.device'),
                      region: tr(context, 'locale.deviceHint'),
                      selected: widget.selected == 'auto',
                    ),
                  for (final entry in entries)
                    _LanguageTile(
                      code: entry.key,
                      name: entry.value.$1,
                      region: entry.value.$2,
                      selected: widget.selected == entry.key,
                    ),
                  if (entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        tr(context, 'locale.noResults'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.sovo.text2),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  const _LanguageTile({
    required this.code,
    required this.name,
    required this.region,
    required this.selected,
  });

  final String code;
  final String name;
  final String region;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: ValueKey('language-option-$code'),
      minTileHeight: 56,
      minVerticalPadding: 6,
      minLeadingWidth: 34,
      horizontalTitleGap: 10,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      visualDensity: VisualDensity.standard,
      selected: selected,
      selectedTileColor: context.sovo.primarySoft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.sovo.surface2,
          border: Border.all(
            color: selected ? context.sovo.accent : Colors.transparent,
            width: 2,
          ),
        ),
        child: code == 'auto'
            ? AppIcon(LucideIcons.globe, size: 18, color: context.sovo.accent)
            : Text(
                languageFlag(code) ?? code.toUpperCase(),
                style: TextStyle(
                  fontSize: languageFlag(code) == null ? 11 : 19,
                  fontWeight: FontWeight.w700,
                  color: context.sovo.text2,
                ),
              ),
      ),
      title: Text(
        name,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(region, style: Theme.of(context).textTheme.bodySmall),
      trailing: selected
          ? AppIcon(
              LucideIcons.circleCheck,
              size: 18,
              color: context.sovo.accent,
            )
          : null,
      onTap: () => Navigator.pop(context, code),
    );
  }
}
