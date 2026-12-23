import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// ST-03 Storage, Data & Battery Saver, ST-04 Backup & Account deletion,
/// and AU-03 Contextual OS Permissions.
/// Typed as is to confirm; it is not translated.
const _deleteWord = 'DELETE';

class StorageAndAccountScreen extends StatefulWidget {
  const StorageAndAccountScreen({super.key, this.initialSection = 0});

  final int initialSection;

  @override
  State<StorageAndAccountScreen> createState() =>
      _StorageAndAccountScreenState();
}

class _StorageAndAccountScreenState extends State<StorageAndAccountScreen> {
  late int _section = widget.initialSection.clamp(0, 2);
  bool _wifiAutoDownload = true;
  bool _batterySaver = false;
  double _cacheMb = 142.5;
  String? _backupStatus;
  final Map<String, bool> _permissions = {
    'Camera': true,
    'Microphone': true,
    'Location': false,
    'Notifications': true,
  };

  Future<void> _confirmClearCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'settings07.clearCache')),
        content: Text('${_cacheMb.toStringAsFixed(1)} MB'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, 'settings07.clearCache')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => _cacheMb = 0);
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (confirmed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'settings07.deletePreviewNote'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final labels = [
      tr(context, 'settings07.storage'),
      tr(context, 'settings07.backup'),
      tr(context, 'settings07.permissions'),
    ];
    return Scaffold(
      key: const ValueKey('storage-and-account-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(scene: SkyScene.chat, title: labels[_section]),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
            child: SovoSegmented(
              items: {
                0: tr(context, 'settings07.tabStorage'),
                1: tr(context, 'settings07.tabBackup'),
                2: tr(context, 'settings07.tabPermissions'),
              },
              value: _section,
              onChanged: (i) => setState(() => _section = i),
              itemKey: (i) => ValueKey('settings07-tab-$i'),
            ),
          ),
          Expanded(
            child: switch (_section) {
              0 => _buildStorage(dark, colors, accent),
              1 => _buildBackup(dark, colors, accent),
              _ => _buildPermissions(dark, colors, accent),
            },
          ),
        ],
      ),
    );
  }

  Widget _card(Widget child, {bool padded = true}) => Padding(
    padding: const EdgeInsets.only(bottom: SocoTokens.space3),
    child: SovoCard(
      padding: padded ? const EdgeInsets.all(SocoTokens.space4) : null,
      child: child,
    ),
  );

  Widget _buildStorage(bool dark, ColorScheme colors, Color accent) => ListView(
    padding: const EdgeInsets.all(SocoTokens.space4),
    children: [
      _card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_cacheMb.toStringAsFixed(1)} MB',
              style: TextStyle(
                fontSize: SocoTokens.display,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: SocoTokens.space2),
            ClipRRect(
              borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
              child: LinearProgressIndicator(
                value: (_cacheMb / 500).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: dark
                    ? SocoDarkColors.surfaceSoft
                    : colors.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
            const SizedBox(height: SocoTokens.space3),
            FilledButton.icon(
              onPressed: _cacheMb == 0 ? null : _confirmClearCache,
              icon: const AppIcon(LucideIcons.trash2, size: 16),
              label: Text(tr(context, 'settings07.clearCache')),
            ),
          ],
        ),
      ),
      _card(
        Column(
          children: [
            SovoRow(
              icon: LucideIcons.wifi,
              title: tr(context, 'settings07.wifiAuto'),
              onTap: () =>
                  setState(() => _wifiAutoDownload = !_wifiAutoDownload),
              trailing: Switch(
                value: _wifiAutoDownload,
                onChanged: (v) => setState(() => _wifiAutoDownload = v),
              ),
            ),
            SovoRow(
              icon: LucideIcons.batteryLow,
              color: SovoTileColors.orange,
              title: tr(context, 'settings07.batterySaver'),
              onTap: () => setState(() => _batterySaver = !_batterySaver),
              trailing: Switch(
                value: _batterySaver,
                onChanged: (v) => setState(() => _batterySaver = v),
              ),
            ),
          ],
        ),
        padded: false,
      ),
    ],
  );

  Widget _buildBackup(bool dark, ColorScheme colors, Color accent) {
    final danger = dark ? SocoDarkColors.reactionLike : SocoTokens.danger;
    return ListView(
      padding: const EdgeInsets.all(SocoTokens.space4),
      children: [
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppIcon(LucideIcons.databaseBackup, color: accent, size: 20),
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Text(
                      tr(context, 'settings07.backup'),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: SocoTokens.space2),
              Text(
                _backupStatus ?? tr(context, 'settings07.backupHint'),
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: SocoTokens.space3),
              FilledButton.icon(
                onPressed: () => setState(
                  () => _backupStatus = tr(context, 'settings07.backupReady'),
                ),
                icon: const AppIcon(LucideIcons.download, size: 16),
                label: Text(tr(context, 'settings07.exportSummary')),
              ),
            ],
          ),
        ),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'settings07.deleteAccount'),
                style: TextStyle(fontWeight: FontWeight.w700, color: danger),
              ),
              const SizedBox(height: SocoTokens.space2),
              Text(
                tr(context, 'settings07.deleteHint'),
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: SocoTokens.space3),
              OutlinedButton.icon(
                onPressed: _confirmDeleteAccount,
                style: OutlinedButton.styleFrom(
                  foregroundColor: danger,
                  side: BorderSide(color: danger.withValues(alpha: 0.5)),
                ),
                icon: const AppIcon(LucideIcons.triangleAlert, size: 16),
                label: Text(tr(context, 'settings07.deleteAccount')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPermissions(bool dark, ColorScheme colors, Color accent) =>
      ListView(
        padding: const EdgeInsets.all(SocoTokens.space4),
        children: [
          _card(
            Column(
              children: [
                for (final entry in _permissions.entries)
                  SovoRow(
                    icon: switch (entry.key) {
                      'Camera' => LucideIcons.camera,
                      'Microphone' => LucideIcons.mic,
                      'Location' => LucideIcons.mapPin,
                      _ => LucideIcons.bell,
                    },
                    color: switch (entry.key) {
                      'Camera' => SovoTileColors.pink,
                      'Microphone' => SovoTileColors.violet,
                      'Location' => SovoTileColors.orange,
                      _ => SovoTileColors.blue,
                    },
                    title: entry.key,
                    subtitle: tr(
                      context,
                      entry.value
                          ? 'settings07.permAllowed'
                          : 'settings07.permDenied',
                    ),
                    onTap: () =>
                        setState(() => _permissions[entry.key] = !entry.value),
                    trailing: Switch(
                      value: entry.value,
                      onChanged: (v) =>
                          setState(() => _permissions[entry.key] = v),
                    ),
                  ),
              ],
            ),
            padded: false,
          ),
        ],
      );
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'settings07.deleteAccount')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(context, 'settings07.deleteHint')),
        const SizedBox(height: SocoTokens.space2),
        TextField(
          controller: _ctrl,
          decoration: const InputDecoration(hintText: _deleteWord),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _ctrl.text.trim().toUpperCase() == _deleteWord,
        ),
        child: Text(tr(context, 'settings07.deleteAccount')),
      ),
    ],
  );
}
