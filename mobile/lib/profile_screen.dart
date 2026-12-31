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
import 'features/travel/travel.dart' show TravelHubScreen;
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
import 'features/feed/feed.dart';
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

part 'features/profile/presentation/profile_screen/profile_screen_data.dart';
part 'features/profile/presentation/profile_screen/profile_screen_settings.dart';
part 'features/profile/presentation/profile_screen/profile_screen_editor.dart';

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
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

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
  bool _preferencesNeedRefresh = false;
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
}
