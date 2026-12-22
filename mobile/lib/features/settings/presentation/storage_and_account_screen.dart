import 'package:flutter/material.dart';

import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// ST-03 Storage, Data & Battery Saver, ST-04 Backup & Account deletion,
/// and AU-03 Contextual OS Permissions.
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
      backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
      appBar: AppBar(
        backgroundColor: dark ? SocoDarkColors.canvas : colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text(
          labels[_section],
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Column(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: dark ? SocoDarkColors.line : colors.outlineVariant,
                ),
              ),
            ),
            child: Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: InkWell(
                      key: ValueKey('settings07-tab-$i'),
                      onTap: () => setState(() => _section = i),
                      child: Container(
                        height: SocoTokens.touch,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _section == i
                                  ? accent
                                  : Colors.transparent,
                              width: _section == i ? 2 : 0,
                            ),
                          ),
                        ),
                        child: Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: SocoTokens.label,
                            fontWeight: _section == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _section == i
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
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

  Widget _card(bool dark, ColorScheme colors, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: SocoTokens.space3),
    child: Material(
      color: dark ? SocoDarkColors.surface : colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        side: BorderSide(
          color: dark ? SocoDarkColors.line : colors.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(SocoTokens.space4),
        child: child,
      ),
    ),
  );

  Widget _buildStorage(bool dark, ColorScheme colors, Color accent) => ListView(
    padding: const EdgeInsets.all(SocoTokens.space4),
    children: [
      _card(
        dark,
        colors,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_cacheMb.toStringAsFixed(1)} MB',
              style: TextStyle(
                fontSize: SocoTokens.display,
                fontWeight: FontWeight.w800,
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
        dark,
        colors,
        Column(
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, 'settings07.wifiAuto')),
              value: _wifiAutoDownload,
              onChanged: (v) => setState(() => _wifiAutoDownload = v),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, 'settings07.batterySaver')),
              value: _batterySaver,
              onChanged: (v) => setState(() => _batterySaver = v),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _buildBackup(bool dark, ColorScheme colors, Color accent) {
    final danger = dark ? SocoDarkColors.reactionLike : SocoTokens.danger;
    return ListView(
      padding: const EdgeInsets.all(SocoTokens.space4),
      children: [
        _card(
          dark,
          colors,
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
                        fontWeight: FontWeight.w800,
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
          dark,
          colors,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(context, 'settings07.deleteAccount'),
                style: TextStyle(fontWeight: FontWeight.w800, color: danger),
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
            dark,
            colors,
            Column(
              children: [
                for (final entry in _permissions.entries)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: AppIcon(
                      switch (entry.key) {
                        'Camera' => LucideIcons.camera,
                        'Microphone' => LucideIcons.mic,
                        'Location' => LucideIcons.mapPin,
                        _ => LucideIcons.bell,
                      },
                      color: entry.value ? accent : colors.onSurfaceVariant,
                      size: 20,
                    ),
                    title: Text(entry.key),
                    subtitle: Text(
                      entry.value
                          ? tr(context, 'settings07.permAllowed')
                          : tr(context, 'settings07.permDenied'),
                    ),
                    value: entry.value,
                    onChanged: (v) =>
                        setState(() => _permissions[entry.key] = v),
                  ),
              ],
            ),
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
          decoration: const InputDecoration(hintText: 'DELETE'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, _ctrl.text.trim().toUpperCase() == 'DELETE'),
        child: Text(tr(context, 'settings07.deleteAccount')),
      ),
    ],
  );
}
