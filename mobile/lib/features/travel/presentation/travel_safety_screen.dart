import 'package:flutter/material.dart';

import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// TV-10 Travel safety numbers, timed safety check-in, offline packs,
/// and TV-04 409 trip conflict resolution preview.
class TravelSafetyScreen extends StatefulWidget {
  const TravelSafetyScreen({super.key});

  @override
  State<TravelSafetyScreen> createState() => _TravelSafetyScreenState();
}

class _TravelSafetyScreenState extends State<TravelSafetyScreen> {
  static const _emergencyByCountry = <String, List<(String, String)>>{
    'JP': [('110', 'Police'), ('119', 'Ambulance'), ('+81-3-3466', 'Embassy')],
    'VN': [('113', 'Police'), ('115', 'Ambulance'), ('114', 'Fire')],
    'KR': [('112', 'Police'), ('119', 'Ambulance'), ('+82-2-720', 'Embassy')],
    'TH': [('191', 'Police'), ('1669', 'Ambulance'), ('1155', 'Tourist')],
  };

  String _country = 'JP';
  bool _timedShareOn = false;
  final Map<String, bool> _packs = {
    'Tokyo Rail & Shibuya Map (48 MB)': true,
    'On-Device JA ↔ VI Pack (64 MB)': true,
    'Trip Docs & Tickets (6.2 MB)': false,
  };
  String? _conflictChoice;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final danger = dark ? SocoDarkColors.reactionLike : SocoTokens.danger;
    final numbers = _emergencyByCountry[_country]!;
    return Scaffold(
      key: const ValueKey('travel-safety-screen'),
      backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
      appBar: AppBar(
        backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          tr(context, 'travelHub.safety'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          Container(
            padding: const EdgeInsets.all(SocoTokens.space4),
            decoration: BoxDecoration(
              color: danger.withValues(alpha: dark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              border: Border.all(color: danger.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIcon(LucideIcons.siren, color: danger, size: 18),
                    const SizedBox(width: SocoTokens.space2),
                    Expanded(
                      child: Text(
                        tr(context, 'travelHub.emergency'),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    DropdownButton<String>(
                      value: _country,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final c in _emergencyByCountry.keys)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _country = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: SocoTokens.space2),
                Row(
                  children: [
                    for (var i = 0; i < numbers.length; i++) ...[
                      if (i > 0) const SizedBox(width: SocoTokens.space2),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: SocoTokens.space2,
                            horizontal: SocoTokens.space1,
                          ),
                          decoration: BoxDecoration(
                            color: dark ? SocoDarkColors.surface : Colors.white,
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusMd,
                            ),
                            border: Border.all(
                              color: danger.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                numbers[i].$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: SocoTokens.subtitle,
                                  fontWeight: FontWeight.w800,
                                  color: danger,
                                ),
                              ),
                              Text(
                                numbers[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: SocoTokens.caption,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Material(
            color: dark ? SocoDarkColors.surface : colors.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              side: BorderSide(
                color: dark ? SocoDarkColors.line : colors.outlineVariant,
              ),
            ),
            child: SwitchListTile.adaptive(
              title: Text(
                tr(context, 'travelHub.timedShare'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(tr(context, 'travelHub.timedShareHint')),
              value: _timedShareOn,
              onChanged: (v) => setState(() => _timedShareOn = v),
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Material(
            color: dark ? SocoDarkColors.surface : colors.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              side: BorderSide(
                color: dark ? SocoDarkColors.line : colors.outlineVariant,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(SocoTokens.space3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, 'travelHub.offlinePacks'),
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w800,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  for (final entry in _packs.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.key),
                      trailing: IconButton(
                        onPressed: () =>
                            setState(() => _packs[entry.key] = !entry.value),
                        icon: AppIcon(
                          entry.value
                              ? LucideIcons.circleCheck
                              : LucideIcons.download,
                          color: entry.value
                              ? (dark
                                    ? SocoDarkColors.emeraldText
                                    : SocoTokens.emerald)
                              : accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Container(
            padding: const EdgeInsets.all(SocoTokens.space4),
            decoration: BoxDecoration(
              color: dark ? SocoDarkColors.surface : colors.surface,
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              border: Border.all(
                color: dark ? SocoDarkColors.line : colors.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIcon(
                      LucideIcons.triangleAlert,
                      size: 16,
                      color: dark ? SocoDarkColors.orangeText : Colors.orange,
                    ),
                    const SizedBox(width: SocoTokens.space2),
                    Expanded(
                      child: Text(
                        tr(context, 'travelHub.conflictTitle'),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SocoTokens.space2),
                Text(
                  _conflictChoice ?? tr(context, 'travelHub.conflictDesc'),
                  style: TextStyle(
                    fontSize: SocoTokens.label,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: SocoTokens.space3),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setState(
                          () => _conflictChoice = tr(
                            context,
                            'travelHub.keptLocal',
                          ),
                        ),
                        child: Text(tr(context, 'travelHub.keepLocal')),
                      ),
                    ),
                    const SizedBox(width: SocoTokens.space2),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => setState(
                          () => _conflictChoice = tr(
                            context,
                            'travelHub.keptServer',
                          ),
                        ),
                        child: Text(tr(context, 'travelHub.keepServer')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
