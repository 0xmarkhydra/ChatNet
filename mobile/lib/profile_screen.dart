import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:soco/core/widgets/soco_nav_clearance.dart';

import 'core/widgets/mobile_subtab_bar.dart';
import 'core/widgets/mobile_page_header.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/dark_mode.dart';
import 'core/theme/soco_density.dart';
import 'core/theme/soco_accent_palette.dart';
import 'core/theme/soco_motion_preference.dart';
import 'state/app_providers.dart';
import 'presentation/profile_timeline.dart';
import 'feed_visitor_profile.dart';
import 'features/profile/profile.dart';
import 'features/profile/data/my_travel_repository.dart';
import 'features/profile/models/travel_counts.dart';
import 'features/profile/presentation/screens/travel_badges_screen.dart';
import 'features/profile/presentation/widgets/profile_badges_tab.dart';
import 'features/profile/presentation/widgets/profile_sky_hero.dart';
import 'features/profile/presentation/widgets/profile_trips_tab.dart';

import 'package:mime/mime.dart';

import 'api.dart';
import 'language_picker.dart';
import 'localization.dart';
import 'profile_qr.dart';
import 'profile_extras.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';
import 'feed_story_create_sheet.dart';
import 'features/chat/presentation/personal_wallpaper_screen.dart';
import 'features/settings/presentation/accent_palette_screen.dart';
import 'features/settings/presentation/appearance_picker.dart';
import 'features/settings/presentation/security_sessions_screen.dart';
import 'features/settings/presentation/storage_and_account_screen.dart';
import 'features/travel/presentation/travel_hub_screen.dart';
import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sovo_card.dart';
import 'theme.dart';
import 'widgets.dart';
import 'core/theme/sovo_hues.dart';

bool _settingsUseOled(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

Color _settingsInk(BuildContext context) => context.sovo.text;

Color _settingsMuted(BuildContext context) => context.sovo.text2;

Color _settingsSurface(BuildContext context) => context.sovo.surface;

Color _settingsLine(BuildContext context) => context.sovo.line;

class _AppearanceSetting extends StatelessWidget {
  const _AppearanceSetting({super.key, required this.onChanged});

  final ValueChanged<SocoAppearance> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, 'profile.appearance'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _settingsInk(context),
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<SocoAppearance>(
          valueListenable: appearanceNotifier,
          builder: (context, appearance, _) => AppearancePicker(
            value: appearance,
            onChanged: onChanged,
            ink: _settingsInk(context),
            line: _settingsLine(context),
          ),
        ),
      ],
    ),
  );
}

class _DensitySetting extends StatelessWidget {
  const _DensitySetting({super.key, required this.onChanged});

  final ValueChanged<SocoDensity> onChanged;

  static const _labels = {
    SocoDensity.compact: 'profile.densityCompact',
    SocoDensity.balanced: 'profile.densityBalanced',
    SocoDensity.comfortable: 'profile.densityComfortable',
  };

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(context, 'profile.density'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _settingsInk(context),
          ),
        ),
        ValueListenableBuilder<SocoDensity>(
          valueListenable: densityNotifier,
          builder: (context, density, _) => RadioGroup<SocoDensity>(
            groupValue: density,
            onChanged: (value) {
              if (value != null) onChanged(value);
            },
            child: Column(
              children: [
                for (final entry in _labels.entries)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: RadioListTile<SocoDensity>(
                      contentPadding: EdgeInsets.zero,
                      value: entry.key,
                      title: Text(tr(context, entry.value)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({
    super.key,
    required this.api,
    this.refreshRequest = 0,
    this.settingsRequest = 0,
    required this.onLogout,
    required this.onConnect,
    required this.onLocaleChanged,
    this.onCreatePost,
    this.onNotifications,
    this.onOpenPost,
    this.onOpenContacts,
    this.onOpenConversation,
    this.query = '',
    this.onSearchScopeChanged,
    this.onSearchRequested,
    this.headerSearch,
    this.hideHeader = false,
    this.onFullscreenChanged,
  });

  final Api api;
  final int refreshRequest;
  final int settingsRequest;
  final Future<void> Function() onLogout;
  final ValueChanged<String> onConnect;
  final ValueChanged<String> onLocaleChanged;
  final VoidCallback? onCreatePost;
  final VoidCallback? onNotifications;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onOpenContacts;
  final ValueChanged<Json>? onOpenConversation;
  final String query;
  final VoidCallback? onSearchScopeChanged;
  final VoidCallback? onSearchRequested;
  final Widget? headerSearch;

  /// On phones the header slides away once the page is scrolled and comes
  /// back at the top, as on the other tabs.
  final bool hideHeader;
  final ValueChanged<bool>? onFullscreenChanged;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  /// Slides the overview header up and out while [ProfileScreen.hideHeader].
  Widget _slidingHeader({required Duration duration, required Widget child}) {
    final hidden = widget.hideHeader;
    return IgnorePointer(
      ignoring: hidden,
      child: ExcludeSemantics(
        excluding: hidden,
        child: AnimatedSlide(
          duration: duration,
          curve: Curves.easeInOutCubic,
          offset: hidden ? const Offset(0, -1) : Offset.zero,
          child: AnimatedOpacity(
            duration: duration,
            curve: Curves.easeInOutCubic,
            opacity: hidden ? 0 : 1,
            child: child,
          ),
        ),
      ),
    );
  }

  final displayNameController = TextEditingController();
  final usernameController = TextEditingController();
  final bioController = TextEditingController();
  final cityController = TextEditingController();
  final workplaceController = TextEditingController();
  final schoolController = TextEditingController();
  bool preferencesBusy = false;
  bool blockedBusy = false;
  String blockedError = '';
  List<Json> blockedUsers = [];
  String editorReturn = 'overview';
  Json? profile;
  Json? privacy;
  bool privacyLoading = true;
  bool privacyBusy = false;
  String privacyError = '';
  Json preferences = {
    'targetLanguage': 'vi',
    'autoTranslate': true,
    'appLocale': 'vi',
  };
  bool loading = true;
  bool saving = false;
  String error = '';
  // Match the PWA: profile, identity editor and settings are distinct views.
  String section = 'overview';
  String _profileTab = 'trips';
  AsyncValue<TravelCounts?> _passport = const AsyncLoading();
  AsyncValue<MyTrips> _trips = const AsyncLoading();
  int _travelRevision = 0;
  int _overviewRefresh = 0;
  bool _coverHeaderSolid = false;
  bool _profileTabsPinned = false;
  final _profileTabsKey = GlobalKey();
  final _profileViewportKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_loadTravel());
    unawaited(_loadPrivacy());
  }

  void _notifyFullscreen() {
    final open = section != 'overview';
    widget.onFullscreenChanged?.call(open);
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settingsRequest != oldWidget.settingsRequest) {
      setState(() => section = 'settings');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifyFullscreen();
      });
    }
    // Search looks through posts, which the two travel tabs do not list.
    if (widget.headerSearch != null &&
        oldWidget.headerSearch == null &&
        const ['trips', 'badges'].contains(_profileTab)) {
      _profileTab = 'posts';
    }
    if (widget.refreshRequest != oldWidget.refreshRequest &&
        section == 'overview') {
      // Wait for the tab animation so the refresh does not compete with it.
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 700), () {
          if (!mounted) return;
          ref.invalidate(profileProvider);
          unawaited(_load());
          unawaited(_loadTravel());
        }),
      );
    }
  }

  Future<void> _refreshOverview() async {
    if (mounted) setState(() => _overviewRefresh++);
    await Future.wait([_load(), _loadTravel()]);
  }

  /// Passport and trips load side by side; a failed refresh keeps what the
  /// tab already shows.
  Future<void> _loadTravel() async {
    final api = widget.api;
    final epoch = api.generation;
    final revision = ++_travelRevision;
    bool current() =>
        mounted && revision == _travelRevision && api.generation == epoch;
    if (!_passport.hasValue || !_trips.hasValue) {
      setState(() {
        if (!_passport.hasValue) _passport = const AsyncLoading();
        if (!_trips.hasValue) _trips = const AsyncLoading();
      });
    }
    await Future.wait([
      AsyncValue.guard(() => loadTravelPassport(api)).then((value) {
        if (current() && (value.hasValue || !_passport.hasValue)) {
          setState(() => _passport = value);
        }
      }),
      AsyncValue.guard(() => loadMyTrips(api)).then((value) {
        if (current() && (value.hasValue || !_trips.hasValue)) {
          setState(() => _trips = value);
        }
      }),
    ]);
  }

  Future<void> _openTrip(Json trip) async {
    // Only the owner can open the full trip; a joined one is on the passport.
    if (trip['isOwner'] == false) return _openPassport();
    await openTravelTrip(context, widget.api, trip);
    if (mounted) await _loadTravel();
  }

  Future<void> _newTrip() async {
    if (await createTravelTrip(context, widget.api) && mounted) {
      await _loadTravel();
    }
  }

  Future<void> _loadPrivacy() async {
    setState(() {
      privacyLoading = true;
      privacyError = '';
    });
    try {
      ref.invalidate(privacyProvider);
      final values = (await ref.read(privacyProvider.future)).toJson();
      if (!mounted) return;
      setState(() {
        privacy = values;
        privacyLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        privacyLoading = false;
        privacyError = apiErrorKey(error);
      });
    }
  }

  Future<void> _changePrivacy(String key) async {
    if (privacy == null || privacyBusy || privacy![key] is! bool) return;
    await _savePrivacy({...privacy!, key: privacy![key] != true});
  }

  Future<void> _pickWhoCanMessage() async {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr(context, 'account.whoCanMessage')),
        children: [
          for (final value in const ['friends', 'everyone'])
            SimpleDialogOption(
              key: ValueKey('who-can-message-$value'),
              onPressed: () => Navigator.pop(context, value),
              child: Text(tr(context, 'account.who.$value')),
            ),
        ],
      ),
    );
    if (value == null || !mounted || value == privacy?['whoCanMessage']) return;
    await _savePrivacy({...privacy!, 'whoCanMessage': value});
  }

  Future<void> _savePrivacy(Json next) async {
    setState(() => privacyBusy = true);
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/privacy', next),
      );
      if (!mounted) return;
      ref.invalidate(privacyProvider);
      setState(() => privacy = updated);
    } catch (error) {
      if (mounted) {
        _show(
          '${_t('ui.couldNotSaveThePrivacySettings')}: ${tr(context, apiErrorKey(error))}',
        );
      }
    } finally {
      if (mounted) setState(() => privacyBusy = false);
    }
  }

  Future<void> _load() async {
    // A failure from an earlier visit must not be shown again as current.
    if (ref.read(profileProvider).hasError) ref.invalidate(profileProvider);
    if (ref.read(preferencesProvider).hasError) {
      ref.invalidate(preferencesProvider);
    }
    try {
      final profileRequest = ref.read(profileProvider.future);
      final preferencesRequest = ref.read(preferencesProvider.future);
      // Offline both fail; waiting together leaves no unhandled error behind.
      await Future.wait<Object>([profileRequest, preferencesRequest]);
      final loadedProfile = await profileRequest;
      final loadedPreferences = await preferencesRequest;
      if (!mounted) return;
      profile = loadedProfile.toJson();
      preferences = loadedPreferences.toJson();
      displayNameController.text = profile!['displayName']?.toString() ?? '';
      usernameController.text = profile!['username']?.toString() ?? '';
      bioController.text = profile!['bio']?.toString() ?? '';
      cityController.text = profile!['city']?.toString() ?? '';
      workplaceController.text = profile!['workplace']?.toString() ?? '';
      schoolController.text = profile!['school']?.toString() ?? '';
      setState(() {
        loading = false;
        error = '';
      });
    } catch (value) {
      if (mounted) {
        setState(() {
          loading = false;
          error = apiErrorKey(value);
        });
      }
    }
  }

  /// Retry after a failed load: drop the cached failure and show progress.
  void _retryLoad() {
    ref.invalidate(profileProvider);
    ref.invalidate(preferencesProvider);
    setState(() {
      loading = true;
      error = '';
    });
    _load();
  }

  void _resetProfileDraft() {
    final current = profile;
    if (current == null) return;
    displayNameController.text = current['displayName']?.toString() ?? '';
    usernameController.text = current['username']?.toString() ?? '';
    bioController.text = current['bio']?.toString() ?? '';
    cityController.text = current['city']?.toString() ?? '';
    workplaceController.text = current['workplace']?.toString() ?? '';
    schoolController.text = current['school']?.toString() ?? '';
  }

  bool get _dirty =>
      profile != null &&
      (displayNameController.text.trim() !=
              (profile!['displayName']?.toString() ?? '') ||
          usernameController.text.trim().toLowerCase() !=
              (profile!['username']?.toString() ?? '') ||
          bioController.text.trim() != (profile!['bio']?.toString() ?? '') ||
          cityController.text.trim() != (profile!['city']?.toString() ?? '') ||
          workplaceController.text.trim() !=
              (profile!['workplace']?.toString() ?? '') ||
          schoolController.text.trim() !=
              (profile!['school']?.toString() ?? ''));

  void _changeSection(String next) {
    if (section == next) return;
    widget.onSearchScopeChanged?.call();
    setState(() => section = next);
    _notifyFullscreen();
  }

  void _openEditor() {
    widget.onSearchScopeChanged?.call();
    _resetProfileDraft();
    setState(() {
      editorReturn = section;
      section = 'editor';
    });
    _notifyFullscreen();
  }

  Future<void> _back() async {
    if (saving) return;
    if (section == 'editor' && _dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(_t('ui.unsavedChanges')),
          content: Text(_t('ui.discardChangesAndGoBack')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('storyx.keepEditing')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(context, 'editor.cancel')),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    if (!mounted) return;
    widget.onSearchScopeChanged?.call();
    setState(() {
      if (section == 'editor') {
        _resetProfileDraft();
        section = editorReturn;
      } else if (['privacy', 'blocked', 'saved'].contains(section)) {
        section = 'settings';
      } else {
        section = 'overview';
      }
    });
    _notifyFullscreen();
  }

  Future<void> _saveProfile() async {
    if (saving || !_dirty) return;
    final username = usernameController.text.trim().toLowerCase();
    final displayName = displayNameController.text.trim();
    if (displayName.isEmpty) {
      _show(_t('ui.pleaseEnterADisplayName'));
      return;
    }
    if (!RegExp(
      r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,30}[a-zA-Z0-9]$',
    ).hasMatch(username)) {
      _show(_t('ui.theUsernameNeeds332Letters'));
      return;
    }
    setState(() => saving = true);
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/profile', {
          'username': username,
          'displayName': displayName,
          'bio': bioController.text.trim(),
          'city': cityController.text.trim(),
          'workplace': workplaceController.text.trim(),
          'school': schoolController.text.trim(),
        }),
      );
      await widget.api.updateUser(updated);
      if (mounted) {
        ref.invalidate(profileProvider);
        setState(() {
          profile = {...profile ?? {}, ...updated};
          _resetProfileDraft();
          section = editorReturn;
        });
        _notifyFullscreen();
        _show(_t('ui.profileUpdated'));
      }
    } catch (value) {
      _showApiError(value);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _updateImage(String kind) async {
    if (saving) return;
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null || !mounted || saving) return;
    setState(() => saving = true);
    try {
      final bytes = await file.readAsBytes();
      final attachment = await widget.api.upload(
        'profile',
        file.name,
        lookupMimeType(file.name, headerBytes: bytes) ?? 'image/jpeg',
        bytes,
      );
      final updated = object(
        await widget.api.request('PUT', '/api/profile/media', {
          'kind': kind,
          'attachment': attachment,
        }),
      );
      if (mounted) {
        ref.invalidate(profileProvider);
        setState(() => profile = {...profile ?? {}, ...updated});
      }
    } catch (value) {
      _showApiError(value);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _savePreferences({
    bool? autoTranslate,
    String? target,
    String? appLocale,
  }) async {
    if (preferencesBusy || !mounted) return;
    setState(() => preferencesBusy = true);
    final next = {...preferences};
    if (autoTranslate != null) next['autoTranslate'] = autoTranslate;
    if (target != null) next['targetLanguage'] = target;
    if (appLocale != null) next['appLocale'] = appLocale;
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/preferences', next),
      );
      if (!mounted) return;
      ref.invalidate(preferencesProvider);
      setState(() => preferences = updated);
      if (appLocale != null) {
        widget.onLocaleChanged(updated['appLocale']?.toString() ?? appLocale);
      }
    } catch (value) {
      _showApiError(value);
    } finally {
      if (mounted) setState(() => preferencesBusy = false);
    }
  }

  Future<bool> _publishStory(Json body) async {
    try {
      await widget.api.request('POST', '/api/stories', body);
      if (mounted) {
        ref.invalidate(storiesProvider);
        ref.invalidate(feedProvider);
      }
      return true;
    } catch (error) {
      _showApiError(error);
      return false;
    }
  }

  Future<void> _createStory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => FeedStoryCreateSheet(
          onCreateText: (text, background) =>
              _publishStory({'text': text.trim(), 'background': background}),
          onCreateMedia: (file) async {
            try {
              final bytes = await file.readAsBytes();
              final attachment = await widget.api.upload(
                'story',
                file.name,
                lookupMimeType(file.name, headerBytes: bytes) ??
                    'application/octet-stream',
                bytes,
              );
              return await _publishStory({'attachment': attachment});
            } catch (error) {
              _showApiError(error);
              return false;
            }
          },
        ),
      ),
    );
  }

  Future<void> _loadBlocked() async {
    if (blockedBusy) return;
    setState(() {
      blockedBusy = true;
      blockedError = '';
    });
    try {
      final value = await widget.api.request('GET', '/api/users/blocked');
      final list = value is Map
          ? objects(value['users'] ?? value['blockedUsers'])
          : objects(value);
      if (mounted) setState(() => blockedUsers = list);
    } catch (error) {
      if (mounted) setState(() => blockedError = apiErrorKey(error));
    } finally {
      if (mounted) setState(() => blockedBusy = false);
    }
  }

  Future<void> _unblock(Json person) async {
    if (blockedBusy || person['id'] is! num) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('ui.unblockThisUser')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('friend.unblock')),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || blockedBusy) return;
    setState(() => blockedBusy = true);
    try {
      await widget.api.request('DELETE', "/api/users/${person['id']}/block");
      if (!mounted) return;
      ref.invalidate(contactsProvider);
      setState(
        () => blockedUsers.removeWhere((user) => user['id'] == person['id']),
      );
    } catch (error) {
      _showApiError(error);
    } finally {
      if (mounted) setState(() => blockedBusy = false);
    }
  }

  Future<void> _openVisitor(String username) async {
    if (username.trim().isEmpty || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FeedVisitorProfile(
          api: widget.api,
          username: username,
          onOpenConversation: (room) {
            Navigator.of(context).pop();
            widget.onOpenConversation?.call(room);
          },
          onOpenPost: (post) {
            final id = (post['id'] as num?)?.toInt();
            Navigator.of(context).pop();
            if (id != null) widget.onOpenPost?.call(id);
          },
        ),
      ),
    );
  }

  void _showQr() {
    final username =
        profile?['username']?.toString() ??
        widget.api.user['username']?.toString() ??
        '';
    showProfileQr(
      context,
      username: username,
      displayName:
          profile?['displayName']?.toString() ??
          widget.api.user['displayName']?.toString() ??
          username,
      onConnect: widget.onConnect,
    );
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _showApiError(Object error) {
    if (mounted) _show(tr(context, apiErrorKey(error)));
  }

  @override
  void dispose() {
    displayNameController.dispose();
    usernameController.dispose();
    bioController.dispose();
    cityController.dispose();
    workplaceController.dispose();
    schoolController.dispose();
    super.dispose();
  }

  void _openPassport() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelPassportSummaryScreen(api: widget.api),
      ),
    );
  }

  void _openBadges() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TravelBadgesScreen(api: widget.api),
      ),
    );
  }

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
      setState(() => _profileTab = id);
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

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && profile == null) {
      return EmptyState(
        icon: LucideIcons.cloudOff,
        title: _t('ui.couldNotLoadTheProfile'),
        description: tr(context, error),
        action: FilledButton(
          onPressed: _retryLoad,
          child: Text(_t('ui.retry')),
        ),
      );
    }
    final username = profile?['username']?.toString() ?? '';
    final displayName = profile?['displayName']?.toString() ?? username;
    final version = profile?['updatedAt'];
    final coverUrl =
        profile?['coverUrl']?.toString() ??
        (profile?['coverSet'] == true
            ? profileAssetUrl(username, 'cover', version: version)
            : null);
    final avatarUrl =
        profile?['avatarUrl']?.toString() ??
        (profile?['avatarSet'] == true
            ? profileAssetUrl(username, 'avatar', version: version)
            : null);
    final profileChanged = _dirty;
    final contacts = section == 'overview' ? ref.watch(contactsProvider) : null;
    final friends = (contacts?.value?.friends ?? [])
        .where(
          (friend) =>
              friend.status.name == 'accepted' &&
              friend.blockedByMe != true &&
              friend.blockedByOther != true,
        )
        .map((friend) => friend.toJson())
        .toList();
    if (section == 'overview') {
      final solidBar = context.sovo.surface;
      final solidIcon = context.sovo.text;
      final compact = MediaQuery.sizeOf(context).width <= 760;
      final barHeight = compact ? MobilePageHeader.height : 48.0;
      final actions = <Widget>[
        IconButton(
          tooltip: tr(context, 'profile.qr'),
          onPressed: _showQr,
          icon: const AppIcon(LucideIcons.qrCode, size: SocoTokens.iconMd),
        ),
        if (widget.onSearchRequested != null)
          IconButton(
            key: const ValueKey('header-search-open'),
            tooltip: tr(context, 'common.search'),
            onPressed: widget.onSearchRequested,
            icon: const AppIcon(LucideIcons.search, size: SocoTokens.iconMd),
          ),
        IconButton(
          key: const ValueKey('profile-settings-open'),
          tooltip: tr(context, 'profile.settings'),
          onPressed: () => _changeSection('settings'),
          icon: const AppIcon(LucideIcons.settings, size: SocoTokens.iconMd),
        ),
      ];
      final note = username.isEmpty
          ? null
          : ProfileExtras(
              key: ValueKey('profile-note-$username'),
              api: widget.api,
              username: username,
              refreshRequest: widget.refreshRequest,
              noteOnly: true,
              onScene: compact,
            );
      final bio = profile?['bio']?.toString() ?? '';
      final city = profile?['city']?.toString() ?? '';
      final followers = profile?['followersCount'];
      final people = [
        if (friends.isNotEmpty)
          tr(
            context,
            'visitor.friends',
          ).replaceFirst('{count}', '${friends.length}'),
        if (followers is num && followers > 0)
          tr(
            context,
            'profile.followerCount',
          ).replaceFirst('{n}', '$followers'),
      ].join(' · ');
      final headerDuration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 540);
      return ColoredBox(
        color: context.sovo.bg,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Stack(
              key: _profileViewportKey,
              children: [
                NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0) {
                      final solid = notification.metrics.pixels > 170;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted || section != 'overview') return;
                        final tabs = _profileTabsKey.currentContext
                            ?.findRenderObject();
                        final viewport = _profileViewportKey.currentContext
                            ?.findRenderObject();
                        final pinned =
                            tabs is RenderBox &&
                            viewport is RenderBox &&
                            tabs.attached &&
                            viewport.attached &&
                            tabs
                                    .localToGlobal(
                                      Offset.zero,
                                      ancestor: viewport,
                                    )
                                    .dy <=
                                (widget.hideHeader ? 0 : barHeight);
                        if (solid != _coverHeaderSolid ||
                            pinned != _profileTabsPinned) {
                          setState(() {
                            _coverHeaderSolid = solid;
                            _profileTabsPinned = pinned;
                          });
                        }
                      });
                    }
                    return false;
                  },
                  child: RefreshIndicator(
                    onRefresh: _refreshOverview,
                    child: CustomScrollView(
                      key: const PageStorageKey('profile-overview-scroll'),
                      // The scene continues behind the status bar.
                      clipBehavior: compact ? Clip.none : Clip.hardEdge,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        if (compact)
                          SliverToBoxAdapter(
                            child: ProfileSkyHero(
                              displayName: displayName,
                              username: username,
                              bio: bio,
                              details: [
                                if (people.isNotEmpty) people,
                                if (city.isNotEmpty) city,
                              ].join(' · '),
                              coverUrl: coverUrl,
                              avatarUrl: avatarUrl,
                              fetchProfileImage: !widget.api.isDemo,
                              note: note,
                              onEdit: _openEditor,
                              onCreateStory: _createStory,
                              passport: username.isEmpty
                                  ? const SizedBox.shrink()
                                  : TravelPassportCard(
                                      key: ValueKey(username),
                                      api: widget.api,
                                      homeCity: city,
                                      counts: _passport,
                                      onOpen: _openPassport,
                                    ),
                            ),
                          )
                        else
                          SliverToBoxAdapter(
                            child: ProfileMasthead(
                              displayName: displayName,
                              username: username,
                              fetchProfileImage: !widget.api.isDemo,
                              coverUrl: coverUrl,
                              avatarUrl: avatarUrl,
                              noteBubble: note,
                              bio: bio,
                              city: city,
                              friendCount: people.isEmpty ? null : people,
                            ),
                          ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            key: _profileTabsKey,
                            child: _profileTabsPinned
                                ? SizedBox(
                                    height: compact
                                        ? MobileSubtabBar.height
                                        : 52,
                                  )
                                : _buildProfileTabs(context),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: switch (_profileTab) {
                            'trips' => ProfileTripsTab(
                              trips: _trips,
                              badges: _passport.value?.earned ?? const {},
                              onOpenTrip: _openTrip,
                              onOpenBadges: _openBadges,
                              onCreateTrip: _newTrip,
                              onRetry: _loadTravel,
                            ),
                            'badges' => ProfileBadgesTab(
                              counts: _passport,
                              preview:
                                  widget.api.isDemo &&
                                  widget.api.user['demoPassport'] != null,
                              onOpenAll: _openBadges,
                              onRetry: _loadTravel,
                            ),
                            _ => ProfileTimeline(
                              key: ValueKey(
                                _profileTab == 'saved'
                                    ? 'timeline-overview-saved'
                                    : 'timeline-overview',
                              ),
                              savedOnly: _profileTab == 'saved',
                              selectedTab: _profileTab == 'saved'
                                  ? 'posts'
                                  : _profileTab,
                              query: widget.query,
                              onSearchScopeChanged: widget.onSearchScopeChanged,
                              friends: friends,
                              onCreateStory: _createStory,
                              onEditProfile: _openEditor,
                              highlights: ProfileExtras(
                                api: widget.api,
                                username: username,
                                refreshRequest:
                                    widget.refreshRequest + _overviewRefresh,
                                highlightsOnly: true,
                                onCreateStory: _createStory,
                              ),
                              api: widget.api,
                              refreshRequest:
                                  widget.refreshRequest + _overviewRefresh,
                              username: username,
                              displayName: displayName,
                              bio: profile?['bio']?.toString() ?? '',
                              city: profile?['city']?.toString() ?? '',
                              workplace:
                                  profile?['workplace']?.toString() ?? '',
                              school: profile?['school']?.toString() ?? '',
                              email: widget.api.user['email']?.toString() ?? '',
                              onCreatePost: widget.onCreatePost,
                              onOpenPost: widget.onOpenPost,
                              onOpenContacts: widget.onOpenContacts,
                              onViewFriend: _openVisitor,
                            ),
                          },
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(height: SocoNavClearance.of(context)),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_profileTabsPinned)
                  AnimatedPositioned(
                    duration: headerDuration,
                    curve: Curves.easeInOutCubic,
                    top: widget.hideHeader ? 0 : barHeight,
                    left: 0,
                    right: 0,
                    child: _buildProfileTabs(context),
                  ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _slidingHeader(
                    duration: headerDuration,
                    child: AnimatedContainer(
                      key: const ValueKey('profile-appearance-topbar'),
                      duration: const Duration(milliseconds: 120),
                      height: barHeight,
                      color:
                          !compact &&
                              (_coverHeaderSolid || widget.headerSearch != null)
                          ? solidBar
                          : Colors.transparent,
                      child: compact
                          ? MobilePageHeader(
                              title: '@$username',
                              transparent: !_coverHeaderSolid,
                              expandedSearch: widget.headerSearch,
                              actions: actions,
                            )
                          : widget.headerSearch ??
                                IconTheme(
                                  data: IconThemeData(
                                    color: _coverHeaderSolid
                                        ? solidIcon
                                        : Colors.white,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: actions,
                                  ),
                                ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return ColoredBox(
      key: section == 'settings'
          ? const ValueKey('profile-settings-canvas')
          : null,
      color: context.sovo.bg,
      child: Column(
        children: [
          if (section != 'overview')
            section != 'editor' && widget.headerSearch != null
                ? SkyBar(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SocoTokens.space4,
                        vertical: SocoTokens.space2,
                      ),
                      child: widget.headerSearch,
                    ),
                  )
                : SkyAppBar(
                    backKey: const ValueKey('profile-back'),
                    onBack: saving ? () {} : _back,
                    title: tr(context, switch (section) {
                      'editor' => 'settings.editProfile',
                      'privacy' => 'settings.privacy',
                      'blocked' => 'settings.blocked',
                      'saved' => 'settings.saved',
                      _ => 'common.settings',
                    }),
                    actions: [
                      if (section != 'editor' &&
                          widget.onSearchRequested != null)
                        IconButton(
                          key: const ValueKey('header-search-open'),
                          tooltip: tr(context, 'common.search'),
                          onPressed: widget.onSearchRequested,
                          icon: const AppIcon(LucideIcons.search),
                        ),
                    ],
                  ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(
                top: section != 'overview' ? 12 : 0,
                bottom:
                    section == 'overview' &&
                        MediaQuery.sizeOf(context).width < 768
                    ? 88
                    : 28,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (section == 'saved')
                          ProfileTimeline(
                            key: ValueKey('timeline-$section'),
                            savedOnly: true,
                            query: widget.query,
                            onSearchScopeChanged: widget.onSearchScopeChanged,
                            api: widget.api,
                            refreshRequest: widget.refreshRequest,
                            username: username,
                            displayName: displayName,
                            bio: profile?['bio']?.toString() ?? '',
                            city: profile?['city']?.toString() ?? '',
                            workplace: profile?['workplace']?.toString() ?? '',
                            school: profile?['school']?.toString() ?? '',
                            email: widget.api.user['email']?.toString() ?? '',
                            onCreatePost: widget.onCreatePost,
                            onOpenPost: widget.onOpenPost,
                            onOpenContacts: widget.onOpenContacts,
                            onViewFriend: _openVisitor,
                            friends: friends,
                            onEditProfile: _openEditor,
                            onSettings: () => _changeSection('settings'),
                            onCreateStory: _createStory,
                            highlights: section == 'overview'
                                ? ProfileExtras(
                                    api: widget.api,
                                    username: username,
                                    refreshRequest: widget.refreshRequest,
                                    highlightsOnly: true,
                                  )
                                : null,
                          ),
                        if (section == 'editor')
                          _editorBody(
                            coverUrl: coverUrl,
                            avatarUrl: avatarUrl,
                            displayName: displayName,
                            username: username,
                            changed: profileChanged,
                          ),
                        if (section == 'settings') ..._settingsGroups(),
                        if (section == 'blocked')
                          _card(
                            Column(
                              children: [
                                if (blockedBusy)
                                  const LinearProgressIndicator(),
                                if (blockedError.isNotEmpty)
                                  TextButton(
                                    onPressed: blockedBusy
                                        ? null
                                        : _loadBlocked,
                                    child: Text(tr(context, blockedError)),
                                  ),
                                if (!blockedBusy &&
                                    blockedError.isEmpty &&
                                    blockedUsers.isEmpty)
                                  Text(tr(context, 'settings.blockedEmpty')),
                                for (final person in blockedUsers.where(
                                  (person) =>
                                      "${person['displayName'] ?? ''} ${person['username'] ?? ''}"
                                          .toLowerCase()
                                          .contains(
                                            widget.query.trim().toLowerCase(),
                                          ),
                                ))
                                  ListTile(
                                    leading: UserAvatar(
                                      name:
                                          person['displayName']?.toString() ??
                                          person['username']?.toString() ??
                                          '',
                                      username: person['username']?.toString(),
                                      size: 38,
                                      fetchProfileImage: !widget.api.isDemo,
                                    ),
                                    title: Text(
                                      person['displayName']?.toString() ??
                                          person['username']?.toString() ??
                                          '',
                                    ),
                                    trailing: TextButton(
                                      onPressed: blockedBusy
                                          ? null
                                          : () => _unblock(person),
                                      child: Text(
                                        tr(context, 'settings.unblock'),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        if (section == 'blocked')
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: Text(
                              tr(context, 'settings.blockedInfo'),
                              style: TextStyle(
                                fontSize: SocoTokens.caption,
                                color: _settingsMuted(context),
                              ),
                            ),
                          ),
                        if (section == 'privacy') ..._privacyGroups(),
                        if (section == 'settings' &&
                            _matchesSetting(tr(context, 'profile.logout')))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 16, 14, 0),
                            child: OutlinedButton.icon(
                              key: const ValueKey('profile-logout'),
                              onPressed: saving ? null : widget.onLogout,
                              icon: const AppIcon(LucideIcons.logOut, size: 18),
                              label: Text(
                                tr(context, 'profile.logout'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _settingsUseOled(context)
                                    ? SovoHues.rose400
                                    : const Color(0xFFBE123C),
                                backgroundColor: _settingsSurface(context),
                                minimumSize: const Size.fromHeight(52),
                                side: BorderSide(
                                  color: _settingsUseOled(context)
                                      ? _settingsLine(context)
                                      : const Color(0xFFFECDD3),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                            ),
                          ),
                        if (section == 'settings')
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                            child: Text(
                              tr(context, 'brand.tagline'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: SocoTokens.caption,
                                color: _settingsMuted(context),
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
        ],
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

  Future<void> _openSecurity() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SecuritySessionsScreen(
          api: widget.api,
          onOpenBlocked: () {
            _changeSection('blocked');
            unawaited(_loadBlocked());
          },
        ),
      ),
    );
    if (!mounted) return;
    // Security saves privacy and translation settings too. Both endpoints
    // replace the whole record, so an old copy here would undo its changes.
    setState(() => privacy = null);
    ref.invalidate(preferencesProvider);
    unawaited(_loadPrivacy());
    unawaited(_load());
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
          onTap: _openSecurity,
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
          // Stories are public; there is no audience choice to open yet.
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

  Widget _settingIcon(IconData icon, Color color) =>
      SovoIconTile(icon, color: color);

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: SovoSectionTitle(text),
  );

  Widget _editorField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    Key? fieldKey,
    int maxLength = 100,
    String? prefix,
    String? helper,
    bool counter = false,
    bool autocorrect = true,
    double? designHeight,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final styled = designHeight != null;
    OutlineInputBorder fieldBorder(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: _settingsMuted(context),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: fieldKey,
            controller: controller,
            enabled: !saving,
            maxLength: maxLength,
            autocorrect: autocorrect,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: hint,
              constraints: designHeight == null
                  ? null
                  : BoxConstraints(minHeight: designHeight),
              filled: styled ? true : null,
              fillColor: styled ? scheme.surfaceContainerLow : null,
              enabledBorder: styled ? fieldBorder(scheme.outlineVariant) : null,
              focusedBorder: styled ? fieldBorder(scheme.primary) : null,
              prefixText: prefix,
              counterText: counter ? null : '',
              prefixIcon: AppIcon(icon, size: 20, color: context.sovo.text2),
              helperText: helper,
              helperStyle: TextStyle(
                color: _settingsMuted(context),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorGroup(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
    decoration: BoxDecoration(
      color: _settingsSurface(context),
      border: Border.all(color: _settingsLine(context)),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: _settingsInk(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _editorBody({
    required String? coverUrl,
    required String? avatarUrl,
    required String displayName,
    required String username,
    required bool changed,
  }) {
    final valid =
        !saving &&
        changed &&
        displayNameController.text.trim().isNotEmpty &&
        RegExp(
          r'^[a-z0-9][a-z0-9_.-]{1,30}[a-z0-9]$',
        ).hasMatch(usernameController.text.trim().toLowerCase());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Cover and avatar live here only; the profile page itself stays clean.
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: SizedBox(
            height: 190,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  bottom: 38,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF2563EB), Color(0xFF7C4DEB)],
                      ),
                    ),
                    child: coverUrl == null
                        ? null
                        : FeedAttachmentImage(
                            attachment: {'url': coverUrl},
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('profile-cover-edit'),
                    onPressed: saving ? null : () => _updateImage('cover'),
                    icon: const AppIcon(LucideIcons.camera, size: 17),
                    label: Text(tr(context, 'profile.changeCover')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: Colors.white.withValues(alpha: .92),
                      foregroundColor: SovoColors.light.text,
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  bottom: 0,
                  child: GestureDetector(
                    key: const ValueKey('profile-avatar-edit'),
                    onTap: saving ? null : () => _updateImage('avatar'),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: UserAvatar(
                            name: displayName,
                            username: username,
                            size: 78,
                            imageUrl: avatarUrl,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                        ),
                        Positioned(
                          right: -2,
                          bottom: 2,
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: context.sovo.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const AppIcon(
                              LucideIcons.camera,
                              size: 15,
                              color: Colors.white,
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
        ),
        _editorGroup(tr(context, 'editor.general'), [
          _editorField(
            label: tr(context, 'editor.displayName'),
            controller: displayNameController,
            hint: tr(context, 'editor.displayNameHint'),
            icon: LucideIcons.idCard,
            fieldKey: const ValueKey('profile-display-name'),
            designHeight: 56,
          ),
          _editorField(
            label: tr(context, 'editor.username'),
            controller: usernameController,
            hint: tr(context, 'editor.usernameHint'),
            icon: LucideIcons.atSign,
            maxLength: 32,
            autocorrect: false,
            helper: tr(context, 'editor.usernameRule'),
          ),
          _editorField(
            label: tr(context, 'editor.bio'),
            controller: bioController,
            hint: tr(context, 'editor.bioHint'),
            icon: LucideIcons.notebook,
            fieldKey: const ValueKey('profile-bio'),
            designHeight: 74,
            maxLength: 160,
            counter: true,
          ),
        ]),
        _editorGroup(tr(context, 'editor.places'), [
          _editorField(
            label: tr(context, 'editor.city'),
            controller: cityController,
            hint: tr(context, 'editor.cityHint'),
            icon: LucideIcons.mapPin,
            fieldKey: const ValueKey('profile-city'),
          ),
          _editorField(
            label: tr(context, 'editor.work'),
            controller: workplaceController,
            hint: tr(context, 'editor.work'),
            icon: LucideIcons.briefcaseBusiness,
            fieldKey: const ValueKey('profile-workplace'),
          ),
          _editorField(
            label: tr(context, 'editor.school'),
            controller: schoolController,
            hint: tr(context, 'editor.school'),
            icon: LucideIcons.graduationCap,
            fieldKey: const ValueKey('profile-school'),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: saving ? null : _back,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: Text(tr(context, 'editor.cancel')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: valid ? _saveProfile : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: Text(
                    tr(context, saving ? 'common.saving' : 'editor.save'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
    child: SovoCard(
      padding: const EdgeInsets.all(SocoTokens.space3),
      child: child,
    ),
  );
}
