import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/dark_mode.dart';
import 'core/theme/soco_density.dart';
import 'core/theme/soco_accent_palette.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/theme/soco_motion_preference.dart';
import 'state/app_providers.dart';
import 'presentation/profile_timeline.dart';
import 'feed_visitor_profile.dart';
import 'features/profile/profile.dart';
import 'features/profile/presentation/travel_passport_summary_screen.dart';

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
import 'features/settings/presentation/security_sessions_screen.dart';
import 'features/settings/presentation/storage_and_account_screen.dart';
import 'features/travel/presentation/travel_hub_screen.dart';
import 'core/widgets/app_icon.dart';
import 'theme.dart';
import 'widgets.dart';

bool _settingsUseOled(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

Color _settingsInk(BuildContext context) => _settingsUseOled(context)
    ? Theme.of(context).colorScheme.onSurface
    : socoNavy;

Color _settingsMuted(BuildContext context) => _settingsUseOled(context)
    ? Theme.of(context).colorScheme.onSurfaceVariant
    : socoMuted;

Color _settingsSurface(BuildContext context) => _settingsUseOled(context)
    ? Theme.of(context).colorScheme.surface
    : Colors.white;

Color _settingsLine(BuildContext context) => _settingsUseOled(context)
    ? Theme.of(context).colorScheme.outlineVariant
    : const Color(0xFFEDF1F7);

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
          builder: (context, appearance, _) {
            if (MediaQuery.sizeOf(context).width < 360 ||
                MediaQuery.textScalerOf(context).scale(14) >= 18.2) {
              return RadioGroup<SocoAppearance>(
                groupValue: appearance,
                onChanged: (value) {
                  if (value != null) onChanged(value);
                },
                child: Column(
                  children: [
                    for (final option in const [
                      (SocoAppearance.light, 'profile.appearanceLight'),
                      (SocoAppearance.dark, 'profile.appearanceDark'),
                      (SocoAppearance.system, 'profile.appearanceSystem'),
                    ])
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: RadioListTile<SocoAppearance>(
                          contentPadding: EdgeInsets.zero,
                          value: option.$1,
                          title: Text(tr(context, option.$2)),
                        ),
                      ),
                  ],
                ),
              );
            }
            return SegmentedButton<SocoAppearance>(
              segments: [
                ButtonSegment(
                  value: SocoAppearance.light,
                  label: _AppearanceLabel(
                    icon: LucideIcons.sun,
                    text: tr(context, 'profile.appearanceLight'),
                  ),
                ),
                ButtonSegment(
                  value: SocoAppearance.dark,
                  label: _AppearanceLabel(
                    icon: LucideIcons.moon,
                    text: tr(context, 'profile.appearanceDark'),
                  ),
                ),
                ButtonSegment(
                  value: SocoAppearance.system,
                  label: _AppearanceLabel(
                    icon: LucideIcons.smartphone,
                    text: tr(context, 'profile.appearanceSystem'),
                  ),
                ),
              ],
              selected: {appearance},
              showSelectedIcon: false,
              onSelectionChanged: (selection) => onChanged(selection.single),
              style: SegmentedButton.styleFrom(
                minimumSize: const Size(0, 60),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                selectedBackgroundColor: socoBlue,
                selectedForegroundColor: Colors.white,
                foregroundColor: _settingsInk(context),
                side: BorderSide(color: _settingsLine(context)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            );
          },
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

class _AppearanceLabel extends StatelessWidget {
  const _AppearanceLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppIcon(icon, size: 18),
      const SizedBox(height: 4),
      Text(text, textAlign: TextAlign.center),
    ],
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
  final ValueChanged<bool>? onFullscreenChanged;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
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
  String _profileTab = 'posts';
  int _overviewRefresh = 0;
  bool _coverHeaderSolid = false;
  bool _profileTabsPinned = false;
  final _profileTabsKey = GlobalKey();
  final _profileViewportKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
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
    if (widget.refreshRequest != oldWidget.refreshRequest &&
        section == 'overview') {
      // Wait for the tab animation so the refresh does not compete with it.
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 700), () {
          if (!mounted) return;
          ref.invalidate(profileProvider);
          unawaited(_load());
        }),
      );
    }
  }

  Future<void> _refreshOverview() async {
    if (mounted) setState(() => _overviewRefresh++);
    await _load();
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
        privacyError = 'Không thể tải cài đặt riêng tư: $error';
      });
    }
  }

  Future<void> _changePrivacy(String key) async {
    if (privacy == null || privacyBusy || privacy![key] is! bool) return;
    final next = {...privacy!, key: privacy![key] != true};
    setState(() => privacyBusy = true);
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/privacy', next),
      );
      if (!mounted) return;
      ref.invalidate(privacyProvider);
      setState(() => privacy = updated);
    } catch (error) {
      _show('Không lưu được quyền riêng tư: $error');
    } finally {
      if (mounted) setState(() => privacyBusy = false);
    }
  }

  Future<void> _load() async {
    try {
      final profileRequest = ref.read(profileProvider.future);
      final preferencesRequest = ref.read(preferencesProvider.future);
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
          error = value.toString();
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
          title: const Text('Thay đổi chưa lưu'),
          content: const Text('Hủy thay đổi và quay lại?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tiếp tục chỉnh sửa'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hủy thay đổi'),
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
      _show('Vui lòng nhập tên hiển thị.');
      return;
    }
    if (!RegExp(
      r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,30}[a-zA-Z0-9]$',
    ).hasMatch(username)) {
      _show(
        'Username cần 3-32 ký tự chữ, số, dấu chấm, gạch dưới hoặc gạch ngang.',
      );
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
        _show('Đã cập nhật hồ sơ.');
      }
    } catch (value) {
      _show(value.toString());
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
      _show(value.toString());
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
      _show(value.toString());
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
      _show(error.toString());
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
              _show(error.toString());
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
      if (mounted) setState(() => blockedError = error.toString());
    } finally {
      if (mounted) setState(() => blockedBusy = false);
    }
  }

  Future<void> _unblock(Json person) async {
    if (blockedBusy || person['id'] is! num) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bỏ chặn người dùng này?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Bỏ chặn'),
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
      _show(error.toString());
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

  Widget _buildProfileTabs(BuildContext context) {
    final dark = _settingsUseOled(context);
    final colors = Theme.of(context).colorScheme;
    final activeColor = dark ? SocoDarkColors.accentText : socoBlue;
    return Material(
      color: dark ? SocoDarkColors.canvas : Colors.white,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: SizedBox(
          height: 46,
          width: double.infinity,
          child: Row(
            children: [
              for (final tab in const [
                ('posts', 'profile.posts'),
                ('image', 'profile.photos'),
                ('video', 'profile.videos'),
              ])
                Expanded(
                  child: Semantics(
                    selected: _profileTab == tab.$1,
                    button: true,
                    child: InkWell(
                      key: ValueKey('profile-tab-${tab.$1}'),
                      onTap: () {
                        if (_profileTab == tab.$1) return;
                        widget.onSearchScopeChanged?.call();
                        setState(() => _profileTab = tab.$1);
                      },
                      child: Container(
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _profileTab == tab.$1
                                  ? activeColor
                                  : Colors.transparent,
                              width: _profileTab == tab.$1 ? 2 : 0,
                            ),
                          ),
                        ),
                        child: Text(
                          tr(context, tab.$2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: _profileTab == tab.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _profileTab == tab.$1
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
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

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && profile == null) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Chưa tải được hồ sơ',
        description: error,
        action: FilledButton(
          onPressed: _retryLoad,
          child: const Text('Thử lại'),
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
      final dark = Theme.of(context).brightness == Brightness.dark;
      final inline =
          MediaQuery.sizeOf(context).width <= 760 &&
          (coverUrl == null || coverUrl.isEmpty);
      final solidBar = dark ? SocoDarkColors.surface : Colors.white;
      final solidIcon = dark ? SocoDarkColors.ink : socoNavy;
      return ColoredBox(
        color: dark ? SocoDarkColors.canvas : Colors.white,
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
                                48;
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
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(
                          child: ProfileMasthead(
                            compactOwner:
                                MediaQuery.sizeOf(context).width <= 760,
                            displayName: displayName,
                            username: username,
                            fetchProfileImage: !widget.api.isDemo,
                            coverUrl: coverUrl,
                            avatarUrl: avatarUrl,
                            noteBubble: username.isNotEmpty
                                ? ProfileExtras(
                                    key: ValueKey('profile-note-$username'),
                                    api: widget.api,
                                    username: username,
                                    refreshRequest: widget.refreshRequest,
                                    noteOnly: true,
                                  )
                                : null,
                            bio: profile?['bio']?.toString() ?? '',
                            city: profile?['city']?.toString() ?? '',
                            friendCount:
                                profile?['friendCount'] is num &&
                                    (profile!['friendCount'] as num) > 0
                                ? "${profile!['friendCount']} ${tr(context, 'nav.contacts')}"
                                : null,
                            actions: LayoutBuilder(
                              builder: (context, constraints) {
                                final story = FilledButton.icon(
                                  key: const ValueKey('profile-create-story'),
                                  onPressed: _createStory,
                                  icon: const Icon(Icons.add, size: 17),
                                  label: Text(tr(context, 'feed.createStory')),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                );
                                final edit = FilledButton.tonalIcon(
                                  key: const ValueKey('profile-edit-open'),
                                  onPressed: _openEditor,
                                  icon: const AppIcon(
                                    LucideIcons.pencil,
                                    size: 16,
                                  ),
                                  label: Text(
                                    tr(context, 'profile.editProfile'),
                                  ),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    backgroundColor: dark
                                        ? SocoDarkColors.surfaceSoft
                                        : socoLine,
                                    foregroundColor: _settingsInk(context),
                                    side: dark
                                        ? const BorderSide(
                                            color: SocoDarkColors.line,
                                          )
                                        : BorderSide.none,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                );
                                final shareQr = IconButton(
                                  key: const ValueKey('profile-share-qr'),
                                  tooltip: tr(context, 'contacts.scanQr'),
                                  onPressed: _showQr,
                                  style: IconButton.styleFrom(
                                    minimumSize: const Size.square(44),
                                    maximumSize: const Size.square(44),
                                    backgroundColor: dark
                                        ? SocoDarkColors.surfaceSoft
                                        : socoLine,
                                    foregroundColor: dark
                                        ? SocoDarkColors.accentText
                                        : socoBlue,
                                    side: dark
                                        ? const BorderSide(
                                            color: SocoDarkColors.line,
                                          )
                                        : BorderSide.none,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon: const AppIcon(
                                    LucideIcons.qrCode,
                                    size: 18,
                                  ),
                                );
                                if (constraints.maxWidth < 308) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      story,
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(child: edit),
                                          const SizedBox(width: 8),
                                          shareQr,
                                        ],
                                      ),
                                    ],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(flex: 2, child: story),
                                    const SizedBox(width: 8),
                                    Expanded(flex: 3, child: edit),
                                    const SizedBox(width: 8),
                                    shareQr,
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                        if (inline && username.isNotEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              child: Material(
                                clipBehavior: Clip.antiAlias,
                                borderRadius: BorderRadius.circular(18),
                                child: Ink(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [socoBlue, socoViolet],
                                    ),
                                  ),
                                  child: TravelPassportCard(
                                    key: ValueKey(username),
                                    api: widget.api,
                                    onOpen: _openPassport,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            key: _profileTabsKey,
                            child: _profileTabsPinned
                                ? const SizedBox(height: 56)
                                : _buildProfileTabs(context),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: ProfileTimeline(
                            key: const ValueKey('timeline-overview'),
                            selectedTab: _profileTab,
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
                            workplace: profile?['workplace']?.toString() ?? '',
                            school: profile?['school']?.toString() ?? '',
                            email: widget.api.user['email']?.toString() ?? '',
                            onCreatePost: widget.onCreatePost,
                            onOpenPost: widget.onOpenPost,
                            onOpenContacts: widget.onOpenContacts,
                            onViewFriend: _openVisitor,
                          ),
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 88)),
                      ],
                    ),
                  ),
                ),
                if (_profileTabsPinned)
                  Positioned(
                    top: 48,
                    left: 0,
                    right: 0,
                    child: _buildProfileTabs(context),
                  ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedContainer(
                    key: const ValueKey('profile-appearance-topbar'),
                    duration: const Duration(milliseconds: 120),
                    height: 48,
                    color:
                        inline ||
                            _coverHeaderSolid ||
                            widget.headerSearch != null
                        ? solidBar
                        : Colors.transparent,
                    child: widget.headerSearch != null
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: widget.headerSearch!,
                          )
                        : Row(
                            children: [
                              if (inline)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 18),
                                    child: Text(
                                      '@$username',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: solidIcon,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              IconButton(
                                tooltip: tr(context, 'profile.qr'),
                                onPressed: _showQr,
                                color: inline || _coverHeaderSolid
                                    ? solidIcon
                                    : Colors.white,
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                ),
                                icon: const Icon(
                                  Icons.qr_code_2_rounded,
                                  size: 24,
                                ),
                              ),
                              if (widget.onSearchRequested != null)
                                IconButton(
                                  key: const ValueKey('header-search-open'),
                                  tooltip: tr(context, 'common.search'),
                                  onPressed: widget.onSearchRequested,
                                  color: inline || _coverHeaderSolid
                                      ? solidIcon
                                      : Colors.white,
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                  ),
                                  icon: const Icon(
                                    Icons.search_rounded,
                                    size: 24,
                                  ),
                                ),
                              IconButton(
                                key: const ValueKey('profile-settings-open'),
                                tooltip: tr(context, 'profile.settings'),
                                onPressed: () => _changeSection('settings'),
                                color: inline || _coverHeaderSolid
                                    ? solidIcon
                                    : Colors.white,
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                ),
                                icon: const AppIcon(
                                  LucideIcons.settings,
                                  size: 22,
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
      );
    }
    return ColoredBox(
      key: section == 'settings'
          ? const ValueKey('profile-settings-canvas')
          : null,
      color: section == 'settings' && _settingsUseOled(context)
          ? Theme.of(context).scaffoldBackgroundColor
          : socoCanvas,
      child: Column(
        children: [
          if (section != 'overview')
            DecoratedBox(
              decoration: BoxDecoration(
                color: section == 'settings' && _settingsUseOled(context)
                    ? Theme.of(context).scaffoldBackgroundColor
                    : socoCanvas,
                border: Border(
                  bottom: BorderSide(color: _settingsLine(context)),
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: section != 'editor' && widget.headerSearch != null
                        ? widget.headerSearch!
                        : Row(
                            children: [
                              IconButton(
                                key: const ValueKey('profile-back'),
                                tooltip: 'Quay lại trang cá nhân',
                                onPressed: saving ? null : _back,
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  section == 'editor'
                                      ? 'Chỉnh sửa hồ sơ'
                                      : section == 'privacy'
                                      ? 'Quyền hiển thị'
                                      : section == 'blocked'
                                      ? 'Người dùng đã chặn'
                                      : section == 'saved'
                                      ? 'Bài viết đã lưu'
                                      : tr(context, 'common.settings'),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: _settingsInk(context),
                                  ),
                                ),
                              ),
                              if (section != 'editor' &&
                                  widget.onSearchRequested != null)
                                IconButton(
                                  key: const ValueKey('header-search-open'),
                                  tooltip: tr(context, 'common.search'),
                                  onPressed: widget.onSearchRequested,
                                  icon: const Icon(Icons.search_rounded),
                                ),
                            ],
                          ),
                  ),
                ),
              ),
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
                                    child: Text(blockedError),
                                  ),
                                if (!blockedBusy &&
                                    blockedError.isEmpty &&
                                    blockedUsers.isEmpty)
                                  const Text('Chưa chặn người dùng nào.'),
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
                                      child: const Text('Bỏ chặn'),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        if (section == 'privacy')
                          _card(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Quyền riêng tư tài khoản',
                                  style: TextStyle(
                                    color: _settingsInk(context),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Kiểm soát ai có thể tìm, gửi lời mời và thấy bạn trực tuyến. '
                                  'Thiết lập lưu trên máy chủ.',
                                  style: TextStyle(
                                    color: _settingsMuted(context),
                                    fontSize: 12,
                                  ),
                                ),
                                if (privacyLoading)
                                  const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                  ),
                                if (privacyError.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    privacyError,
                                    style: const TextStyle(
                                      color: Color(0xFFBE123C),
                                      fontSize: 12,
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: _loadPrivacy,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Thử lại'),
                                  ),
                                ],
                                if (privacy != null)
                                  for (final setting in const [
                                    (
                                      'searchableByUsername',
                                      'Cho phép tìm bằng username',
                                      'Người khác có thể tìm @username của bạn.',
                                    ),
                                    (
                                      'searchableByName',
                                      'Cho phép tìm bằng tên',
                                      'Tên hiển thị có thể xuất hiện trong kết quả.',
                                    ),
                                    (
                                      'searchableByEmail',
                                      'Cho phép tìm bằng email',
                                      'Chỉ tìm bằng email khớp chính xác.',
                                    ),
                                    (
                                      'allowFriendRequests',
                                      'Cho phép lời mời mới',
                                      'Tắt để ngăn yêu cầu kết bạn mới.',
                                    ),
                                    (
                                      'showOnlineStatus',
                                      'Hiển thị trạng thái online',
                                      'Ẩn sự hiện diện của bạn trong danh sách.',
                                    ),
                                  ])
                                    if (privacy![setting.$1] is bool &&
                                        _matchesSetting(
                                          '${setting.$2} ${setting.$3}',
                                        ))
                                      SwitchListTile.adaptive(
                                        key: ValueKey('privacy-${setting.$1}'),
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          setting.$2,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        subtitle: Text(
                                          setting.$3,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: socoMuted,
                                          ),
                                        ),
                                        value: privacy![setting.$1] == true,
                                        onChanged: privacyBusy
                                            ? null
                                            : (_) => _changePrivacy(setting.$1),
                                      ),
                              ],
                            ),
                          ),
                        if (section == 'settings' &&
                            _matchesSetting(tr(context, 'profile.logout')))
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                            child: OutlinedButton.icon(
                              key: const ValueKey('profile-logout'),
                              onPressed: saving ? null : widget.onLogout,
                              icon: const Icon(Icons.logout_rounded, size: 18),
                              label: Text(
                                tr(context, 'profile.logout'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _settingsUseOled(context)
                                    ? SocoDarkColors.reactionLike
                                    : const Color(0xFFE11D48),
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
                          const Padding(
                            padding: EdgeInsets.fromLTRB(14, 14, 14, 24),
                            child: Text(
                              'Sovo v2.4 · Understand. Connect. Together.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11, color: socoMuted),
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
                      fontWeight: FontWeight.w700,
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
                Icons.chevron_right_rounded,
                size: 24,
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
                : socoBlue,
          ),
        ),
      ),
      AppIcon(
        Icons.chevron_right_rounded,
        size: 24,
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
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          decoration: BoxDecoration(
            color: _settingsSurface(context),
            border: Border.all(color: _settingsLine(context)),
            borderRadius: BorderRadius.circular(20),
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
                      indent: 62,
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
    void soon() => _show('Tính năng đang phát triển.');
    final online = privacy?['showOnlineStatus'] == true;
    final account = <Widget>[
      if (handle.isNotEmpty && match(tr(context, 'profile.travelPassport')))
        _settingRow(
          key: const ValueKey('profile-settings-travel-passport'),
          icon: LucideIcons.map,
          color: socoBlue,
          title: tr(context, 'profile.travelPassport'),
          onTap: _openPassport,
        ),
      if (match('Định danh KYC'))
        _settingRow(
          key: const ValueKey('profile-settings-kyc'),
          icon: Icons.verified_user_outlined,
          color: const Color(0xFF2563EB),
          title: 'Định danh (KYC)',
          subtitle: 'CCCD · Bảo vệ giao dịch',
          onTap: soon,
        ),
      if (match('Quản lý Cửa hàng'))
        _settingRow(
          key: const ValueKey('profile-settings-shop'),
          icon: Icons.storefront_outlined,
          color: const Color(0xFF7C3AED),
          title: 'Quản lý Cửa hàng Sovo',
          subtitle: 'Sản phẩm, đơn hàng, đánh giá',
          onTap: soon,
        ),
      if (match('Bảo mật & phiên đăng nhập') || match('Bảo mật & Đăng nhập'))
        _settingRow(
          key: const ValueKey('profile-settings-security'),
          icon: Icons.lock_outline,
          color: const Color(0xFFD97706),
          title: 'Bảo mật & Đăng nhập',
          subtitle: 'Phiên đăng nhập, quyền riêng tư, dịch thuật',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SecuritySessionsScreen(
                api: widget.api,
                onOpenBlocked: () {
                  _changeSection('blocked');
                  unawaited(_loadBlocked());
                },
              ),
            ),
          ),
        ),
      if (match('Mã QR trang cá nhân'))
        _settingRow(
          key: const ValueKey('profile-settings-qr'),
          icon: Icons.qr_code_2,
          color: const Color(0xFF0891B2),
          title: 'Mã QR trang cá nhân',
          onTap: _showQr,
        ),
      if (match('Người dùng đã chặn'))
        _settingRow(
          key: const ValueKey('profile-settings-blocked'),
          icon: Icons.person_off_outlined,
          color: const Color(0xFFDC2626),
          title: 'Người dùng đã chặn',
          onTap: () {
            _changeSection('blocked');
            unawaited(_loadBlocked());
          },
        ),
      if (match('Bài viết đã lưu'))
        _settingRow(
          key: const ValueKey('profile-settings-saved'),
          icon: Icons.bookmark_outline,
          color: const Color(0xFF4F46E5),
          title: 'Bài viết đã lưu',
          onTap: () => _changeSection('saved'),
        ),
    ];
    final experience = <Widget>[
      if (match(tr(context, 'profile.autoTranslate')))
        _settingRow(
          icon: Icons.translate_rounded,
          color: const Color(0xFF2563EB),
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
          icon: Icons.language_rounded,
          color: const Color(0xFF0891B2),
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
          icon: Icons.language_rounded,
          color: const Color(0xFF4F46E5),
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
      if (match('Chia sẻ vị trí Bản đồ'))
        _settingRow(
          key: const ValueKey('profile-settings-location'),
          icon: Icons.location_on_outlined,
          color: const Color(0xFF059669),
          title: 'Chia sẻ vị trí Bản đồ Sovo',
          subtitle: 'Hiển thị với bạn bè & kết nối quanh đây',
          trailing: Switch.adaptive(value: false, onChanged: (_) => soon()),
          onTap: soon,
        ),
      if (match('Trạng thái hoạt động'))
        _settingRow(
          key: const ValueKey('profile-settings-online'),
          icon: Icons.visibility_outlined,
          color: const Color(0xFFD97706),
          title: 'Trạng thái hoạt động (Online)',
          subtitle: 'Hiện chấm xanh với bạn bè',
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
      if (match('Quyền hiển thị'))
        _settingRow(
          key: const ValueKey('profile-settings-privacy'),
          icon: Icons.shield_outlined,
          color: const Color(0xFF059669),
          title: 'Quyền hiển thị',
          subtitle: 'Ai có thể tìm và nhắn tin cho bạn',
          onTap: () => _changeSection('privacy'),
        ),
      if (match('Quyền xem Tin 24h'))
        _settingRow(
          key: const ValueKey('profile-settings-story-audience'),
          icon: Icons.auto_awesome_outlined,
          color: const Color(0xFF7C3AED),
          title: 'Quyền xem Tin 24h',
          subtitle: 'Kiểm soát ai thấy vòng tin mới',
          trailing: _valueTrailing('Bạn bè'),
          onTap: soon,
        ),
    ];
    final app = <Widget>[
      if (match(tr(context, 'profile.notifications')))
        _settingRow(
          key: const ValueKey('profile-notifications'),
          icon: Icons.notifications_none_rounded,
          color: const Color(0xFFE11D48),
          title: 'Thông báo đẩy',
          subtitle: 'Tin nhắn, đơn hàng, tin 24h',
          onTap: widget.onNotifications,
        ),
      if (match('Giao diện hiển thị') ||
          match(tr(context, 'profile.appearance')))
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
          color: socoBlue,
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
          color: socoBlue,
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
          color: const Color(0xFF0284C7),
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
          color: const Color(0xFF059669),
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
          color: const Color(0xFFD97706),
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
          color: const Color(0xFF4F46E5),
          title: tr(context, 'settings07.permissions'),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const StorageAndAccountScreen(initialSection: 2),
            ),
          ),
        ),
      if (match('Trợ giúp & Điều khoản'))
        _settingRow(
          key: const ValueKey('profile-settings-help'),
          icon: Icons.info_outline_rounded,
          color: const Color(0xFF64748B),
          title: 'Trợ giúp & Điều khoản Sovo',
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
            borderRadius: BorderRadius.circular(20),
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
                              fontWeight: FontWeight.w800,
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
                      Icons.chevron_right_rounded,
                      size: 24,
                      color: _settingsMuted(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      _group('TÀI KHOẢN & CỬA HÀNG', account),
      _group('TRẢI NGHIỆM & QUYỀN RIÊNG TƯ', experience),
      _group('ỨNG DỤNG', app),
    ];
  }

  Widget _settingIcon(IconData icon, Color color) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(11),
    ),
    child: Icon(icon, size: 19, color: color),
  );

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Text(
        text,
        style: TextStyle(
          color: _settingsMuted(context),
          fontSize: 11,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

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
              prefixIcon: Icon(icon, size: 20, color: socoMuted),
              helperText: helper,
              helperStyle: TextStyle(
                color: _settingsMuted(context),
                fontSize: 11,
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
              fontWeight: FontWeight.w800,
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
                    icon: const Icon(Icons.camera_alt_outlined, size: 17),
                    label: Text(tr(context, 'profile.changeCover')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: Colors.white.withValues(alpha: .92),
                      foregroundColor: socoNavy,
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
                              color: socoBlue,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: const Icon(
                              Icons.camera_alt_rounded,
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
        _editorGroup('Thông tin chung', [
          _editorField(
            label: 'Tên hiển thị',
            controller: displayNameController,
            hint: 'Nhập tên hiển thị',
            icon: Icons.badge_outlined,
            fieldKey: const ValueKey('profile-display-name'),
            designHeight: 56,
          ),
          _editorField(
            label: 'Tên người dùng',
            controller: usernameController,
            hint: 'Tên người dùng duy nhất',
            icon: Icons.alternate_email_rounded,
            maxLength: 32,
            autocorrect: false,
            helper: '3–32 ký tự: chữ thường, số, dấu chấm, _, hoặc -',
          ),
          _editorField(
            label: 'Tiểu sử',
            controller: bioController,
            hint: 'Một chút giới thiệu về bạn',
            icon: Icons.notes_rounded,
            fieldKey: const ValueKey('profile-bio'),
            designHeight: 74,
            maxLength: 160,
            counter: true,
          ),
        ]),
        _editorGroup('Nơi chốn và công việc', [
          _editorField(
            label: 'Thành phố',
            controller: cityController,
            hint: 'Thành phố bạn muốn chia sẻ',
            icon: Icons.location_on_outlined,
            fieldKey: const ValueKey('profile-city'),
          ),
          _editorField(
            label: 'Nơi làm việc',
            controller: workplaceController,
            hint: 'Nơi làm việc',
            icon: Icons.work_outline_rounded,
            fieldKey: const ValueKey('profile-workplace'),
          ),
          _editorField(
            label: 'Trường học',
            controller: schoolController,
            hint: 'Trường học',
            icon: Icons.school_outlined,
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
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Hủy thay đổi'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: valid ? _saveProfile : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    saving ? tr(context, 'common.saving') : 'Lưu hồ sơ',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(Widget child) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFEDF1F7)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
