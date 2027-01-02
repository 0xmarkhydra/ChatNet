part of '../../../../profile_screen.dart';

/// Profile tabs, privacy and settings groups.
extension _ProfileSettings on _ProfileScreenState {
  Widget _buildProfileTabs(BuildContext context) {
    final trips = _trips.value;
    final tripCount = trips?.trips.length ?? 0;
    final badgeCount = _passport.value?.badges ?? 0;
    final tabs = [
      (
        'trips',
        'profile.travelTrips',
        tripCount == 0 ? '' : '$tripCount${trips!.hasMore ? '+' : ''}',
      ),
      ('badges', 'travel.badges', badgeCount == 0 ? '' : '$badgeCount'),
      ('posts', 'profile.posts', ''),
      ('image', 'profile.photos', ''),
      ('saved', 'explore.quick.saved', ''),
      ('video', 'profile.videos', ''),
    ];
    Widget count(String id, String value) => Text(
      value,
      style: TextStyle(
        fontSize: SocoTokens.label,
        fontWeight: FontWeight.w600,
        color: _profileTab == id
            ? Theme.of(context).colorScheme.onPrimary
            : context.sovo.accent,
      ),
    );
    void select(String id) {
      if (_profileTab == id) return;
      widget.onSearchScopeChanged?.call();
      _rebuild(() => _profileTab = id);
    }

    if (MediaQuery.sizeOf(context).width <= 760) {
      return Material(
        color: context.sovo.bg,
        child: MobileSubtabBar(
          key: const ValueKey('profile-tabs'),
          labels: [for (final tab in tabs) tr(context, tab.$2)],
          tabKeys: [for (final tab in tabs) ValueKey('profile-tab-${tab.$1}')],
          selectedIndex: tabs.indexWhere((tab) => tab.$1 == _profileTab),
          badges: {
            for (final (i, tab) in tabs.indexed)
              if (tab.$3.isNotEmpty) i: count(tab.$1, tab.$3),
          },
          onSelected: (i) => select(tabs[i].$1),
        ),
      );
    }
    return Material(
      color: _settingsUseOled(context) ? context.sovo.bg : Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final tab in tabs)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: TextButton(
                          key: ValueKey('profile-tab-${tab.$1}'),
                          onPressed: () => select(tab.$1),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            backgroundColor: _profileTab == tab.$1
                                ? context.sovo.surface2
                                : Colors.transparent,
                            foregroundColor: _profileTab == tab.$1
                                ? context.sovo.accent
                                : _settingsInk(context),
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(
                              fontFamily: kSovoFontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: Text(
                            [
                              tr(context, tab.$2),
                              if (tab.$3.isNotEmpty) tab.$3,
                            ].join(' '),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _privacyGroups() {
    Widget group(
      String title,
      List<String> keys,
    ) => _group(tr(context, title), [
      for (final key in keys)
        if (privacy![key] is bool &&
            _matchesSetting(
              '${tr(context, 'privacy.$key')} ${tr(context, 'privacy.${key}Hint')}',
            ))
          SwitchListTile(
            key: ValueKey('privacy-$key'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: SocoTokens.space3,
            ),
            title: Text(
              tr(context, 'privacy.$key'),
              style: TextStyle(
                fontSize: SocoTokens.body,
                fontWeight: FontWeight.w600,
                color: _settingsInk(context),
              ),
            ),
            subtitle: Text(
              tr(context, 'privacy.${key}Hint'),
              style: TextStyle(
                fontSize: SocoTokens.caption,
                color: _settingsMuted(context),
              ),
            ),
            value: privacy![key] == true,
            onChanged: privacyBusy ? null : (_) => _changePrivacy(key),
          ),
    ]);
    return [
      if (privacyLoading)
        const Padding(
          padding: EdgeInsets.all(SocoTokens.space4),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (privacyError.isNotEmpty)
        _card(
          Column(
            children: [
              Text(
                '${tr(context, 'ui.couldNotLoadThePrivacySettings')}: ${tr(context, privacyError)}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              TextButton(
                onPressed: _loadPrivacy,
                child: Text(tr(context, 'common.retry')),
              ),
            ],
          ),
        ),
      if (privacy != null) ...[
        group('settings.privacyFind', const [
          'searchableByUsername',
          'searchableByName',
          'searchableByEmail',
        ]),
        group('settings.privacyContact', const [
          'allowFriendRequests',
          'showOnlineStatus',
        ]),
        if (privacy!['whoCanMessage'] is String &&
            _matchesSetting(tr(context, 'account.whoCanMessage')))
          _group(tr(context, 'account.messages'), [
            _settingRow(
              key: const ValueKey('privacy-whoCanMessage'),
              icon: LucideIcons.messageCircle,
              color: SovoTileColors.blue,
              title: tr(context, 'account.whoCanMessage'),
              trailing: _valueTrailing(
                tr(context, 'account.who.${privacy!['whoCanMessage']}'),
              ),
              onTap: privacyBusy ? null : _pickWhoCanMessage,
            ),
          ]),
      ],
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Text(
          tr(context, 'settings.privacyStored'),
          style: TextStyle(
            fontSize: SocoTokens.caption,
            color: _settingsMuted(context),
          ),
        ),
      ),
    ];
  }

  bool _matchesSetting(String label) =>
      label.toLowerCase().contains(widget.query.trim().toLowerCase());

  Future<void> _openSecurity() async {
    final api = widget.api;
    final generation = api.generation;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SecuritySessionsScreen(
          api: api,
          onOpenBlocked: () {
            _changeSection('blocked');
            unawaited(_loadBlocked());
          },
        ),
      ),
    );
    if (!mounted ||
        !identical(widget.api, api) ||
        api.generation != generation) {
      return;
    }
    await _refreshSecuritySettings();
  }

  Widget _settingRow({
    Key? key,
    required IconData icon,
    required Color color,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) => InkWell(
    key: key,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            _settingIcon(icon, color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _settingsInk(context),
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: _settingsMuted(context),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
                child: trailing,
              )
            else
              AppIcon(
                LucideIcons.chevronRight,
                size: SocoTokens.iconSm,
                color: _settingsMuted(context),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _valueTrailing(String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _settingsUseOled(context)
                ? Theme.of(context).colorScheme.secondary
                : context.sovo.primary,
          ),
        ),
      ),
      AppIcon(
        LucideIcons.chevronRight,
        size: SocoTokens.iconSm,
        color: _settingsMuted(context),
      ),
    ],
  );

  Widget _group(String title, List<Widget> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(title),
        Container(
          key: const ValueKey('profile-settings-group-surface'),
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 0),
          decoration: BoxDecoration(
            color: _settingsSurface(context),
            border: Border.all(color: _settingsLine(context)),
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 66,
                      color: _settingsLine(context),
                    ),
                  rows[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _settingsGroups() {
    final motion = SocoMotionScope.maybeOf(context);
    if (privacy == null && !privacyLoading && privacyError.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && privacy == null && !privacyLoading) _loadPrivacy();
      });
    }
    bool match(String label) => _matchesSetting(label);
    final user = widget.api.user;
    final name = user['displayName']?.toString() ?? '';
    final handle = user['username']?.toString() ?? '';
    final email = user['email']?.toString() ?? '';
    void soon() => _show(tr(context, 'settings.soon'));
    final online = privacy?['showOnlineStatus'] == true;
    final account = <Widget>[
      if (handle.isNotEmpty && match(tr(context, 'profile.travelPassport')))
        _settingRow(
          key: const ValueKey('profile-settings-travel-passport'),
          icon: LucideIcons.map,
          color: context.sovo.primary,
          title: tr(context, 'profile.travelPassport'),
          onTap: _openPassport,
        ),
      if (match(tr(context, 'profile.travelJourney')))
        _settingRow(
          key: const ValueKey('profile-settings-travel'),
          icon: LucideIcons.compass,
          color: SovoTileColors.violet,
          title: tr(context, 'profile.travelJourney'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TravelScreen(
                api: widget.api,
                onOpenPost: (id) {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  widget.onOpenPost?.call(id);
                },
              ),
            ),
          ),
        ),
      if (match(tr(context, 'settings.kyc')))
        _settingRow(
          key: const ValueKey('profile-settings-kyc'),
          icon: LucideIcons.shieldCheck,
          color: SovoTileColors.blue,
          title: tr(context, 'settings.kyc'),
          subtitle: tr(context, 'settings.kycHint'),
          onTap: soon,
        ),
      if (match(tr(context, 'settings.shop')))
        _settingRow(
          key: const ValueKey('profile-settings-shop'),
          icon: LucideIcons.store,
          color: SovoTileColors.violet,
          title: tr(context, 'settings.shop'),
          subtitle: tr(context, 'settings.shopHint'),
          onTap: soon,
        ),
      if (match(tr(context, 'settings.security')))
        _settingRow(
          key: const ValueKey('profile-settings-security'),
          icon: LucideIcons.lock,
          color: SovoTileColors.orange,
          title: tr(context, 'settings.security'),
          subtitle: tr(context, 'settings.securityHint'),
          onTap: privacyLoading || privacyBusy || preferencesBusy
              ? null
              : _openSecurity,
        ),
      if (match(tr(context, 'settings.qr')))
        _settingRow(
          key: const ValueKey('profile-settings-qr'),
          icon: LucideIcons.qrCode,
          color: SovoTileColors.sky,
          title: tr(context, 'settings.qr'),
          onTap: _showQr,
        ),
      if (match(tr(context, 'settings.blocked')))
        _settingRow(
          key: const ValueKey('profile-settings-blocked'),
          icon: LucideIcons.ban,
          color: SovoTileColors.red,
          title: tr(context, 'settings.blocked'),
          onTap: () {
            _changeSection('blocked');
            unawaited(_loadBlocked());
          },
        ),
      if (match(tr(context, 'settings.saved')))
        _settingRow(
          key: const ValueKey('profile-settings-saved'),
          icon: LucideIcons.bookmark,
          color: SovoTileColors.violet,
          title: tr(context, 'settings.saved'),
          onTap: () => _changeSection('saved'),
        ),
    ];
    final experience = <Widget>[
      if (match(tr(context, 'profile.autoTranslate')))
        _settingRow(
          key: const ValueKey('profile-settings-auto-translate'),
          icon: LucideIcons.languages,
          color: SovoTileColors.blue,
          title: tr(context, 'profile.autoTranslate'),
          subtitle:
              '${tr(context, 'profile.translationLanguage')}: ${languageName(preferences['targetLanguage']?.toString())}',
          trailing: Switch.adaptive(
            value: preferences['autoTranslate'] == true,
            onChanged: preferencesBusy
                ? null
                : (value) => _savePreferences(autoTranslate: value),
          ),
          onTap: preferencesBusy
              ? null
              : () => _savePreferences(
                  autoTranslate: preferences['autoTranslate'] != true,
                ),
        ),
      if (match(tr(context, 'profile.translationLanguage')))
        _settingRow(
          icon: LucideIcons.globe,
          color: SovoTileColors.sky,
          title: tr(context, 'profile.translationLanguage'),
          trailing: _valueTrailing(
            languageName(preferences['targetLanguage']?.toString()),
          ),
          onTap: () async {
            final target = await showLanguagePicker(
              context,
              selected: preferences['targetLanguage']?.toString() ?? 'vi',
              title: tr(context, 'profile.translationLanguage'),
            );
            if (target != null) _savePreferences(target: target);
          },
        ),
      if (match(tr(context, 'profile.appLanguage')))
        _settingRow(
          icon: LucideIcons.globe,
          color: SovoTileColors.violet,
          title: tr(context, 'profile.appLanguage'),
          trailing: _valueTrailing(
            languageName(preferences['appLocale']?.toString()),
          ),
          onTap: () async {
            final locale = await showLanguagePicker(
              context,
              selected: preferences['appLocale']?.toString() ?? 'auto',
              title: tr(context, 'locale.title'),
              allowAuto: true,
            );
            if (locale != null) _savePreferences(appLocale: locale);
          },
        ),
      if (match(tr(context, 'settings.location')))
        _settingRow(
          key: const ValueKey('profile-settings-location'),
          icon: LucideIcons.mapPin,
          color: SovoTileColors.teal,
          title: tr(context, 'settings.location'),
          subtitle: tr(context, 'settings.locationHint'),
          trailing: Switch.adaptive(value: false, onChanged: (_) => soon()),
          onTap: soon,
        ),
      if (match(tr(context, 'settings.online')))
        _settingRow(
          key: const ValueKey('profile-settings-online'),
          icon: LucideIcons.eye,
          color: SovoTileColors.orange,
          title: tr(context, 'settings.online'),
          subtitle: tr(context, 'settings.onlineHint'),
          trailing: Switch.adaptive(
            value: online,
            onChanged: privacy == null || privacyBusy
                ? null
                : (_) => _changePrivacy('showOnlineStatus'),
          ),
          onTap: privacy == null || privacyBusy
              ? null
              : () => _changePrivacy('showOnlineStatus'),
        ),
      if (match(tr(context, 'settings.privacy')))
        _settingRow(
          key: const ValueKey('profile-settings-privacy'),
          icon: LucideIcons.shield,
          color: SovoTileColors.teal,
          title: tr(context, 'settings.privacy'),
          subtitle: tr(context, 'settings.privacyHint'),
          onTap: () => _changeSection('privacy'),
        ),
      if (match(tr(context, 'settings.storyAudience')))
        _settingRow(
          key: const ValueKey('profile-settings-story-audience'),
          icon: LucideIcons.sparkles,
          color: SovoTileColors.violet,
          title: tr(context, 'settings.storyAudience'),
          // Stories are public until an audience setting exists.
          trailing: Text(
            tr(context, 'account.who.everyone'),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: _settingsMuted(context)),
          ),
        ),
    ];
    final app = <Widget>[
      if (match(tr(context, 'profile.notifications')))
        _settingRow(
          key: const ValueKey('profile-notifications'),
          icon: LucideIcons.bell,
          color: SovoTileColors.pink,
          title: tr(context, 'settings.push'),
          subtitle: tr(context, 'settings.pushHint'),
          onTap: widget.onNotifications,
        ),
      if (match(tr(context, 'profile.appearance')))
        _AppearanceSetting(
          key: const ValueKey('profile-settings-theme'),
          onChanged: (value) => setAppearance(widget.api, value),
        ),
      if (match(tr(context, 'settings.accent.title')))
        ValueListenableBuilder<SocoAccentPalette>(
          valueListenable: accentPaletteNotifier,
          builder: (context, palette, _) => _settingRow(
            key: const ValueKey('profile-settings-accent'),
            icon: LucideIcons.palette,
            color: palette.primary,
            title: tr(context, 'settings.accent.title'),
            subtitle: tr(context, palette.labelKey),
            trailing: _valueTrailing(palette.contrastLabel),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => AccentPaletteScreen(api: widget.api),
              ),
            ),
          ),
        ),
      if (match(tr(context, 'wallpaper.photo.title')))
        _settingRow(
          key: const ValueKey('profile-settings-wallpaper'),
          icon: LucideIcons.image,
          color: context.sovo.primary,
          title: tr(context, 'wallpaper.photo.title'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PersonalWallpaperScreen(api: widget.api),
            ),
          ),
        ),
      if (match(tr(context, 'profile.density')))
        _DensitySetting(
          key: const ValueKey('profile-settings-density'),
          onChanged: (value) => setDensity(widget.api, value),
        ),
      if (motion != null && match(tr(context, 'profile.reduceMotion')))
        _settingRow(
          key: const ValueKey('profile-settings-reduced-motion'),
          icon: LucideIcons.move,
          color: context.sovo.primary,
          title: tr(context, 'profile.reduceMotion'),
          trailing: Switch.adaptive(
            value: motion.value,
            onChanged: (value) => unawaited(motion.setReduced(value)),
          ),
        ),
      if (match(tr(context, 'travelHub.title')))
        _settingRow(
          key: const ValueKey('profile-settings-travel-hub'),
          icon: LucideIcons.compass,
          color: SovoTileColors.sky,
          title: tr(context, 'travelHub.title'),
          subtitle:
              '${tr(context, 'travelHub.itinerary')} · ${tr(context, 'travelHub.expenses')} · ${tr(context, 'travelHub.safety')}',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TravelHubScreen(api: widget.api),
            ),
          ),
        ),
      if (match(tr(context, 'settings07.storage')))
        _settingRow(
          key: const ValueKey('profile-settings-storage'),
          icon: LucideIcons.hardDrive,
          color: SovoTileColors.teal,
          title: tr(context, 'settings07.storage'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const StorageAndAccountScreen(initialSection: 0),
            ),
          ),
        ),
      if (match(tr(context, 'settings07.backup')))
        _settingRow(
          key: const ValueKey('profile-settings-backup'),
          icon: LucideIcons.databaseBackup,
          color: SovoTileColors.orange,
          title: tr(context, 'settings07.backup'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const StorageAndAccountScreen(initialSection: 1),
            ),
          ),
        ),
      if (match(tr(context, 'settings07.permissions')))
        _settingRow(
          key: const ValueKey('profile-settings-permissions'),
          icon: LucideIcons.shieldCheck,
          color: SovoHues.indigo600,
          title: tr(context, 'settings07.permissions'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const StorageAndAccountScreen(initialSection: 2),
            ),
          ),
        ),
      if (match(tr(context, 'settings.help')))
        _settingRow(
          key: const ValueKey('profile-settings-help'),
          icon: LucideIcons.info,
          color: SovoTileColors.slate,
          title: tr(context, 'settings.help'),
          onTap: soon,
        ),
    ];
    return [
      if (widget.query.trim().isEmpty)
        Container(
          key: const ValueKey('profile-settings-group-surface'),
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          decoration: BoxDecoration(
            color: _settingsSurface(context),
            border: Border.all(color: _settingsLine(context)),
            borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('profile-settings-edit'),
              onTap: _openEditor,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    UserAvatar(
                      name: name,
                      username: handle,
                      size: 52,
                      fetchProfileImage: !widget.api.isDemo,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: _settingsInk(context),
                            ),
                          ),
                          Text(
                            [
                              if (handle.isNotEmpty) '@$handle',
                              if (email.isNotEmpty) email,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: _settingsMuted(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    AppIcon(
                      LucideIcons.chevronRight,
                      size: SocoTokens.iconSm,
                      color: _settingsMuted(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      _group(tr(context, 'settings.group.account'), account),
      _group(tr(context, 'settings.group.experience'), experience),
      _group(tr(context, 'settings.group.app'), app),
    ];
  }
}
