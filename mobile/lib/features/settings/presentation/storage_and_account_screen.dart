import 'package:flutter/material.dart';

import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../core/utils/locale_number.dart';
import '../data/app_permissions.dart';

/// Storage, account data and the permissions the phone gives the app.
class StorageAndAccountScreen extends StatefulWidget {
  const StorageAndAccountScreen({
    super.key,
    this.initialSection = 0,
    this.permissions = const AppPermissions(),
  });

  final int initialSection;
  final AppPermissions permissions;

  @override
  State<StorageAndAccountScreen> createState() =>
      _StorageAndAccountScreenState();
}

class _StorageAndAccountScreenState extends State<StorageAndAccountScreen> {
  late int _section = widget.initialSection.clamp(0, 2);
  late final AppLifecycleListener _lifecycle;
  bool? _location;
  bool? _microphone;

  @override
  void initState() {
    super.initState();
    // The person may change a permission in the system settings and come back.
    _lifecycle = AppLifecycleListener(onResume: _readPermissions);
    _readPermissions();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readPermissions() async {
    final (location, microphone) = await (
      widget.permissions.location(),
      widget.permissions.microphone(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _location = location;
      _microphone = microphone;
    });
  }

  Future<void> _openSettings() async {
    if (await widget.permissions.openSettings() || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'account.settingsNotOpened'))),
    );
  }

  Future<void> _clearImages() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr(context, 'settings07.clearCache')),
        content: Text(tr(context, 'account.imageMemory')),
        actions: [
          TextButton(
            key: const ValueKey('storage-clear-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr(context, 'common.cancel')),
          ),
          FilledButton(
            key: const ValueKey('storage-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr(context, 'settings07.clearCache')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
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
            child: ListView(
              padding: const EdgeInsets.all(SocoTokens.space4),
              children: switch (_section) {
                0 => _storage(),
                1 => _data(),
                _ => _permissions(),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(String key) => Padding(
    padding: const EdgeInsets.symmetric(vertical: SocoTokens.space3),
    child: Text(
      tr(context, key),
      style: TextStyle(fontSize: SocoTokens.label, color: context.sovo.text2),
    ),
  );

  /// A row of the design that nothing behind the app supports yet.
  Widget _later(IconData icon, Color color, String key) => SovoRow(
    icon: icon,
    color: color,
    title: tr(context, key),
    value: tr(context, 'account.notYet'),
  );

  List<Widget> _storage() {
    final bytes = PaintingBinding.instance.imageCache.currentSizeBytes;
    return [
      SovoCard(
        padding: const EdgeInsets.all(SocoTokens.space4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${localeDecimal(context, bytes / (1024 * 1024))} MB',
              key: const ValueKey('storage-image-size'),
              style: TextStyle(
                fontSize: SocoTokens.display,
                fontWeight: FontWeight.w700,
                color: context.sovo.text,
              ),
            ),
            _note('account.imageMemory'),
            FilledButton.icon(
              key: const ValueKey('storage-clear'),
              onPressed: bytes == 0 ? null : _clearImages,
              icon: const AppIcon(LucideIcons.trash2, size: 16),
              label: Text(tr(context, 'settings07.clearCache')),
            ),
          ],
        ),
      ),
      const SizedBox(height: SocoTokens.space3),
      SovoCard(
        child: Column(
          children: [
            _later(
              LucideIcons.wifi,
              SovoTileColors.blue,
              'settings07.wifiAuto',
            ),
            _later(
              LucideIcons.batteryLow,
              SovoTileColors.orange,
              'settings07.batterySaver',
            ),
          ],
        ),
      ),
    ];
  }

  // The server has no open route for either action, so neither row acts.
  List<Widget> _data() => [
    SovoCard(
      child: Column(
        children: [
          _later(
            LucideIcons.download,
            SovoTileColors.blue,
            'account.downloadData',
          ),
          _later(
            LucideIcons.trash2,
            SovoTileColors.red,
            'settings07.deleteAccount',
          ),
        ],
      ),
    ),
    _note('account.dataNotOpen'),
  ];

  Widget _permission(
    String key,
    IconData icon,
    Color color,
    String title, [
    bool? allowed,
  ]) => SovoRow(
    key: ValueKey('permission-$key'),
    icon: icon,
    color: color,
    title: tr(context, title),
    subtitle: tr(context, switch (allowed) {
      true => 'settings07.permAllowed',
      false => 'settings07.permDenied',
      null => 'account.permInSettings',
    }),
    onTap: _openSettings,
  );

  List<Widget> _permissions() => [
    SovoCard(
      child: Column(
        children: [
          _permission(
            'location',
            LucideIcons.mapPin,
            SovoTileColors.orange,
            'account.permLocation',
            _location,
          ),
          _permission(
            'microphone',
            LucideIcons.mic,
            SovoTileColors.violet,
            'account.permMicrophone',
            _microphone,
          ),
          _permission(
            'camera',
            LucideIcons.camera,
            SovoTileColors.pink,
            'account.permCamera',
          ),
          _permission(
            'notifications',
            LucideIcons.bell,
            SovoTileColors.blue,
            'account.permNotifications',
          ),
        ],
      ),
    ),
    _note('account.permNote'),
  ];
}
