import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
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
    final numbers = _emergencyByCountry[_country]!;
    return Scaffold(
      key: const ValueKey('travel-safety-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travelHub.safety'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(context, 'travelHub.emergency'),
                  style: TextStyle(
                    fontSize: SocoTokens.subtitle,
                    fontWeight: FontWeight.w700,
                    color: context.sovo.text,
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
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, (number, label)) in numbers.indexed) ...[
                  if (index > 0) const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(SocoTokens.space3),
                      decoration: BoxDecoration(
                        color: const [
                          SovoTileColors.red,
                          SovoTileColors.orange,
                          SovoTileColors.sky,
                        ][index % 3],
                        borderRadius: BorderRadius.circular(
                          SocoTokens.radiusLg,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              number,
                              style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontSize: SocoTokens.caption,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space4),
          SovoCard(
            child: SovoRow(
              icon: LucideIcons.mapPin,
              color: SovoTileColors.teal,
              title: tr(context, 'travelHub.timedShare'),
              subtitle: tr(context, 'travelHub.timedShareHint'),
              onTap: () => setState(() => _timedShareOn = !_timedShareOn),
              trailing: Switch(
                value: _timedShareOn,
                onChanged: (v) => setState(() => _timedShareOn = v),
              ),
            ),
          ),
          SovoSectionTitle(tr(context, 'travelHub.offlinePacks')),
          SovoCard(
            child: Column(
              children: [
                for (final (index, entry) in _packs.entries.indexed)
                  SovoRow(
                    icon: LucideIcons.download,
                    color: const [
                      SovoTileColors.violet,
                      SovoTileColors.blue,
                      SovoTileColors.orange,
                    ][index % 3],
                    title: entry.key,
                    onTap: () =>
                        setState(() => _packs[entry.key] = !entry.value),
                    trailing: AppIcon(
                      entry.value
                          ? LucideIcons.circleCheck
                          : LucideIcons.download,
                      color: entry.value
                          ? (dark
                                ? SocoDarkColors.emeraldText
                                : SocoTokens.emerald)
                          : context.sovo.accent,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space4),
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  icon: LucideIcons.triangleAlert,
                  color: SovoTileColors.orange,
                  title: tr(context, 'travelHub.conflictTitle'),
                  subtitle:
                      _conflictChoice ?? tr(context, 'travelHub.conflictDesc'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SocoTokens.space3,
                    0,
                    SocoTokens.space3,
                    SocoTokens.space3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton(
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
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: context.sovo.accent,
                          ),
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
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
