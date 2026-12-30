import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../profile/profile.dart';
import '../data/safety_records.dart';
import 'travel_widgets.dart';
import 'trusted_contacts_screen.dart';

/// TV-10 Emergency numbers, two-hour location share and safety alerts.
class TravelSafetyScreen extends StatefulWidget {
  const TravelSafetyScreen({
    super.key,
    required this.api,
    this.trip,
    this.locate = devicePoint,
  });

  final Api api;
  final Json? trip;
  final Future<GeoPoint?> Function() locate;

  @override
  State<TravelSafetyScreen> createState() => _TravelSafetyScreenState();
}

class _TravelSafetyScreenState extends State<TravelSafetyScreen> {
  late final _records = SafetyRecords(widget.api);

  String? _country;
  List<Json> _numbers = [];
  bool _numbersBusy = false, _numbersFailed = false;

  List<Json>? _contacts;
  Json _sharing = const {};
  bool _busy = true, _failed = false;
  Timer? _updates;

  @override
  void initState() {
    super.initState();
    _load();
    // The names of the countries need the translations of this context.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final place = '${widget.trip?['destination'] ?? ''}'
          .split(',')
          .last
          .trim()
          .toLowerCase();
      final guess = emergencyCountries
          .where((c) => place == tr(context, 'safety.country.$c').toLowerCase())
          .firstOrNull;
      if (guess != null) _pickCountry(guess);
    });
  }

  @override
  void dispose() {
    _updates?.cancel();
    super.dispose();
  }

  Future<void> _pickCountry(String country) async {
    setState(() {
      _country = country;
      _numbers = [];
      _numbersBusy = true;
      _numbersFailed = false;
    });
    List<Json>? numbers;
    try {
      numbers = await _records.emergency(country);
    } catch (_) {}
    if (!mounted || _country != country) return;
    setState(() {
      _numbers = numbers ?? [];
      _numbersFailed = numbers == null;
      _numbersBusy = false;
    });
  }

  Future<void> _call(String phone) async {
    var opened = false;
    try {
      opened = await launchUrl(Uri(scheme: 'tel', path: phone));
    } catch (_) {}
    if (!opened && mounted) {
      travelSnack(
        context,
        fill(tr(context, 'safety.callFailed'), {'phone': phone}),
      );
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final (contacts, sharing) = await (
        _records.contacts(),
        _records.sharing(),
      ).wait;
      if (!mounted) return;
      setState(() => _contacts = contacts.outgoing);
      _setSharing(sharing);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _active => _sharing['active'] == true;

  void _setSharing(Json sharing) {
    setState(() => _sharing = sharing);
    _updates?.cancel();
    _updates = _active
        ? Timer.periodic(const Duration(minutes: 1), (_) => _update())
        : null;
  }

  Future<void> _update() async {
    final point = await widget.locate();
    if (point == null || !mounted || !_active) return;
    try {
      await _records.updateSharing(point);
    } on ApiError catch (error) {
      // 409: the two hours are over or the share was stopped elsewhere.
      if (error.status == 409 && mounted) _setSharing(const {});
    }
  }

  Future<void> _toggleSharing() async {
    if (_busy) return;
    setState(() => _busy = true);
    var problem = '';
    try {
      if (_active) {
        await _records.stopSharing();
        if (mounted) _setSharing(const {});
      } else {
        final point = await widget.locate();
        if (point == null) {
          problem = 'safety.noLocation';
        } else {
          final sharing = await _records.startSharing(point);
          if (mounted) _setSharing(sharing);
        }
      }
    } on ApiError catch (error) {
      problem = switch (error.status) {
        403 => 'safety.noRecipients',
        409 => 'travelHub.conflict',
        _ => _active ? 'safety.stopFailed' : 'safety.shareFailed',
      };
      if (error.status == 409 && mounted) await _load();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem.isNotEmpty) travelSnack(context, tr(context, problem));
  }

  Future<void> _openContacts() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => TrustedContactsScreen(api: widget.api)),
    );
    if (mounted) await _load();
  }

  Future<void> _alert(String kind) async {
    final help = kind == 'help';
    final yes = await travelConfirm(
      context,
      title: tr(context, help ? 'safety.needHelp' : 'safety.imSafe'),
      text: tr(context, help ? 'safety.helpConfirm' : 'safety.safeConfirm'),
      action: tr(context, 'safety.send'),
    );
    if (!yes || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _AlertDialog(records: _records, kind: kind, locate: widget.locate),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accepted = _contacts?.where((c) => c['status'] == 'accepted');
    final locationCount =
        accepted?.where((c) => c['receiveEmergencyLocation'] == true).length ??
        0;
    final until = DateTime.tryParse('${_sharing['expiresAt']}')?.toLocal();
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: context.sovo.accent,
    );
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
          SovoSectionTitle(
            _country == null
                ? tr(context, 'safety.pickCountry')
                : fill(tr(context, 'safety.callIn'), {
                    'country': tr(context, 'safety.country.$_country'),
                  }),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final country in emergencyCountries)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: SocoTokens.space2,
                    ),
                    child: ChoiceChip(
                      key: ValueKey('safety-country-$country'),
                      label: Text(tr(context, 'safety.country.$country')),
                      selected: _country == country,
                      showCheckmark: false,
                      onSelected: (_) => _pickCountry(country),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          if (_numbersBusy) const LinearProgressIndicator(),
          if (_numbersFailed)
            TravelNotice(
              tr(context, 'travelHub.planFailed'),
              onRetry: () => _pickCountry(_country!),
            ),
          if (_numbers.isNotEmpty)
            SovoCard(
              child: Column(
                children: [
                  for (final (index, contact) in _numbers.indexed)
                    _number(index, contact),
                ],
              ),
            ),
          SovoSectionTitle(tr(context, 'safety.share')),
          if (_busy) const LinearProgressIndicator(),
          if (_failed)
            TravelNotice(tr(context, 'travelHub.planFailed'), onRetry: _load),
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  key: const ValueKey('safety-contacts'),
                  icon: LucideIcons.users,
                  color: SovoTileColors.blue,
                  title: tr(context, 'safety.contacts'),
                  subtitle: _contacts == null
                      ? ''
                      : fill(tr(context, 'safety.count'), {
                          'n': _contacts!.length,
                        }),
                  onTap: _openContacts,
                ),
                if (_contacts != null)
                  SovoRow(
                    icon: LucideIcons.mapPin,
                    color: SovoTileColors.teal,
                    title: _active && until != null
                        ? fill(tr(context, 'safety.activeUntil'), {
                            'time': TimeOfDay.fromDateTime(
                              until,
                            ).format(context),
                          })
                        : locationCount == 0
                        ? tr(context, 'safety.noRecipients')
                        : fill(tr(context, 'safety.shareTo'), {
                            'n': locationCount,
                          }),
                    subtitle: tr(
                      context,
                      _active ? 'safety.updateHint' : 'safety.autoOff',
                    ),
                  ),
                if (_contacts != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SocoTokens.space3,
                      0,
                      SocoTokens.space3,
                      SocoTokens.space3,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('safety-share'),
                        onPressed: _busy || (!_active && locationCount == 0)
                            ? null
                            : _toggleSharing,
                        child: Text(
                          tr(context, _active ? 'safety.stop' : 'safety.start'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (accepted != null && accepted.isNotEmpty) ...[
            const SizedBox(height: SocoTokens.space4),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                key: const ValueKey('safety-safe'),
                style: buttonStyle,
                onPressed: () => _alert('safe'),
                child: Text(tr(context, 'safety.imSafe')),
              ),
            ),
            const SizedBox(height: SocoTokens.space2),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('safety-help'),
                style: FilledButton.styleFrom(
                  backgroundColor: SocoTokens.danger,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _alert('help'),
                child: Text(tr(context, 'safety.needHelp')),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _number(int index, Json contact) {
    final phone = '${contact['phone']}';
    final (icon, color) = switch (contact['kind']) {
      'ambulance' => (LucideIcons.heartPulse, SovoTileColors.red),
      'fire' => (LucideIcons.flame, SovoTileColors.orange),
      'embassy' || 'consular' => (LucideIcons.landmark, SovoTileColors.sky),
      'emergency' => (LucideIcons.siren, SovoTileColors.red),
      _ => (LucideIcons.shieldAlert, SovoTileColors.blue),
    };
    // The catalogue describes the embassies in Vietnamese only.
    final embassy =
        contact['kind'] == 'embassy' || contact['kind'] == 'consular';
    return SovoRow(
      key: ValueKey('safety-call-$index'),
      icon: icon,
      color: color,
      title: phone,
      subtitle: embassy && UiTranslations.localeOf(context) == 'vi'
          ? '${contact['label']}'
          : tr(context, 'safety.kind.${contact['kind']}'),
      onTap: () => _call(phone),
      trailing: AppIcon(
        LucideIcons.phone,
        color: context.sovo.accent,
        size: SocoTokens.iconMd,
      ),
    );
  }
}

/// Sends one alert and reports exactly what the server confirmed.
class _AlertDialog extends StatefulWidget {
  const _AlertDialog({
    required this.records,
    required this.kind,
    required this.locate,
  });

  final SafetyRecords records;
  final String kind;
  final Future<GeoPoint?> Function() locate;

  @override
  State<_AlertDialog> createState() => _AlertDialogState();
}

class _AlertDialogState extends State<_AlertDialog> {
  /// Kept for retries, so the same alert never goes out twice.
  Json? _body;
  bool _busy = true, _failed = false;
  String _text = '';

  @override
  void initState() {
    super.initState();
    _send();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    String text;
    var failed = false;
    try {
      final point = _body != null || widget.kind != 'help'
          ? null
          : await widget.locate();
      final body = _body ??= {
        'clientId': TravelTrips.newId(),
        'kind': widget.kind,
        'shareLocation': point != null,
        if (point != null) 'latitude': point.latitude,
        if (point != null) 'longitude': point.longitude,
      };
      final result = await widget.records.sendAlert(body);
      if (!mounted) return;
      final reached = objects(
        result['recipients'],
      ).where((r) => r['inApp'] == true).length;
      text = [
        fill(tr(context, 'safety.alertSent'), {'n': reached}),
        if (result['status'] != 'accepted') tr(context, 'safety.pushPartial'),
        if (widget.kind == 'help' && body['shareLocation'] != true)
          tr(context, 'safety.noPlace'),
      ].join('\n\n');
    } catch (error) {
      if (!mounted) return;
      final nobody = error is ApiError && error.status == 409;
      failed = !nobody;
      text = tr(context, nobody ? 'safety.alertNobody' : 'safety.alertFailed');
    }
    setState(() {
      _busy = false;
      _failed = failed;
      _text = text;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      tr(context, widget.kind == 'help' ? 'safety.needHelp' : 'safety.imSafe'),
    ),
    content: _busy
        ? const SizedBox(
            height: 72,
            child: Center(child: CircularProgressIndicator()),
          )
        : Text(_text),
    actions: _busy
        ? null
        : [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr(context, 'common.close')),
            ),
            if (_failed)
              FilledButton(
                key: const ValueKey('safety-alert-retry'),
                onPressed: _send,
                child: Text(tr(context, 'common.retry')),
              ),
          ],
  );
}
