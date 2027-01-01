import 'core/utils/post_extras.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/widgets/soco_nav_clearance.dart';

import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/mobile_page_header.dart';
import 'core/widgets/sky_scene.dart';

import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sovo_card.dart';
import 'core/widgets/app_icon.dart';
import 'features/places/presentation/saved_places_screen.dart';
import 'core/widgets/mobile_subtab_bar.dart';

import 'api.dart';
import 'features/discover/presentation/widgets/explore_entry_links.dart';
import 'discover_screen.dart';
import 'features/interpretation/presentation/interpretation_screen.dart';
import 'localization.dart';
import 'core/utils/locale_number.dart';

import 'package:soco/features/map/presentation/soco_map_view.dart';

import 'theme.dart';
import 'widgets.dart';
import 'presentation/explore_nearby_posts.dart';
import 'presentation/mobile_header_search.dart';
import 'presentation/profile_timeline.dart';
import 'presentation/explore_topic_communities.dart';
import 'core/theme/sovo_hues.dart';

part 'features/discover/presentation/explore_screen/explore_screen_data.dart';
part 'features/discover/presentation/explore_screen/explore_screen_sections.dart';
part 'features/discover/presentation/explore_screen/explore_screen_compact.dart';
part 'features/discover/presentation/explore_screen/explore_screen_compact_all.dart';

/// Mirrors the PWA Explore shell. The category strip is a sibling of the
/// vertically scrollable content, never a sticky child that can be covered by
/// a collapsing header or floating footer.
enum ExploreCategory { all, people, posts, communities, recent, interpretation }

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    super.key,
    required this.api,
    required this.query,
    this.visible = true,
    this.hideHeader = false,
    this.onOpenConversation,
    this.onViewPosts,
    this.onOpenPost,
    this.onSearchScopeChanged,
    this.interpretationRequest = 0,
    this.interpretationBottomInset = 0,
    this.onCategoryChanged,
    this.onOpenInterpretation,
    this.onBack,
    this.headerSearch,
    this.destination = '',
    this.onOpenMarket,
  });

  final Api api;
  final String query;
  final bool visible;
  final bool hideHeader;
  final ValueChanged<Json>? onOpenConversation;
  final VoidCallback? onViewPosts;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onSearchScopeChanged;
  final int interpretationRequest;
  final double interpretationBottomInset;
  final ValueChanged<ExploreCategory>? onCategoryChanged;

  /// When set, the Phiên dịch tab opens the same live interpretation modal
  /// as the floating button instead of switching to an inline interpreter,
  /// so the current category stays underneath.
  final VoidCallback? onOpenInterpretation;

  /// Shown only when Khám phá is opened as a secondary screen. As a bottom
  /// tab (IA-001) it has no back button.
  final VoidCallback? onBack;

  /// IA-001: the market lives inside Khám phá instead of the bottom bar.
  final VoidCallback? onOpenMarket;

  /// Opens the shared header search on compact layouts, where the shell
  /// hides its toolbar on this tab.
  final Widget? headerSearch;

  /// Travel Mode destination, empty while Travel Mode is off.
  final String destination;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  ExploreCategory category = ExploreCategory.all;
  int scanRequest = 0;
  final _visited = <ExploreCategory>{};
  Future<void>? _pendingRelationships;
  int _relationshipReadRevision = 0;
  bool _directoryStarted = false;
  bool _overviewStarted = false;
  bool _groupsStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _activate(category);
  }

  final topicListKey = GlobalKey<ExploreTopicCommunitiesState>();
  final topicPreviewKey = GlobalKey<ExploreTopicCommunitiesState>();
  List<Json> communities = [];
  Set<int>? _communityReadExclusions;
  List<Json> nearbyUsers = [];
  List<Json> suggestedUsers = [];
  bool suggestionsLoading = false;
  List<Json> trendingTopics = [];
  final _compactSearch = TextEditingController();
  final _compactSearchFocus = FocusNode();
  // Keeps the box (and its focus) when it moves into the header's top row.
  final _compactSearchBox = GlobalKey();

  /// Like the other tabs, a tapped search box moves to the top of the header.
  bool _searchOnTop = false;
  bool suggestionsLoadFailed = false;

  List<Json> friends = [];
  List<Json> friendRequests = [];
  int? friendBusyId;
  bool loading = true;
  bool communitiesLoadFailed = false;
  String notice = '';
  String? topic;
  int? joiningId;

  @override
  void initState() {
    super.initState();
    _compactSearch.text = widget.query;
    _compactSearchFocus.addListener(_searchFocusChanged);
    if (widget.interpretationRequest > 0) {
      category = ExploreCategory.interpretation;
    }
  }

  @override
  void dispose() {
    _compactSearchFocus.dispose();
    _compactSearch.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ExploreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.interpretationRequest != widget.interpretationRequest) {
      category = ExploreCategory.interpretation;
    }
    if (widget.query != oldWidget.query) {
      _compactSearch.text = widget.query;
    }
    if (oldWidget.visible != widget.visible ||
        oldWidget.interpretationRequest != widget.interpretationRequest) {
      _activate(category);
    }
  }

  Future<List<Json>>? _publicPosts;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final showSearch = category != ExploreCategory.interpretation;
    final headerHeight =
        widget.headerSearch == null && !(showSearch && _searchOnTop)
        ? _sceneHeight + (showSearch ? MobilePageHeader.searchRow : 0)
        : MobilePageHeader.height;
    return Material(
      color: context.sovo.bg,
      child: Column(
        children: [
          if (compact)
            AnimatedContainer(
              key: const ValueKey('mobile-header-slot'),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 540),
              curve: Curves.easeInOutCubic,
              height: widget.hideHeader ? 0 : headerHeight,
              child: ClipRect(
                clipper: SkySlotClipper(skyTopInset(context)),
                child: OverflowBox(
                  alignment: Alignment.bottomCenter,
                  minHeight: headerHeight,
                  maxHeight: headerHeight,
                  child: IgnorePointer(
                    ignoring: widget.hideHeader,
                    child: ExcludeSemantics(
                      excluding: widget.hideHeader,
                      child: AnimatedOpacity(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 540),
                        opacity: widget.hideHeader ? 0 : 1,
                        child: _compactHeader(showSearch),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          _tabs(),
          // Keep the Nearby scanner mounted when switching categories so an
          // active geolocation scan and its results are not discarded.
          Expanded(
            child: GestureDetector(
              onHorizontalDragEnd: MediaQuery.sizeOf(context).width <= 760
                  ? (details) => MobileSubtabBar.selectAdjacent(
                      index: category.index,
                      count: ExploreCategory.values.length,
                      velocity: details.primaryVelocity ?? 0,
                      onSelected: (index) {
                        final next = ExploreCategory.values[index];
                        // A swipe never opens the interpreter modal; only a
                        // tap on its tab does.
                        if (next == ExploreCategory.interpretation &&
                            widget.onOpenInterpretation != null) {
                          return;
                        }
                        _select(next);
                      },
                    )
                  : null,
              child: IndexedStack(
                index: category.index,
                children: [
                  for (final view in ExploreCategory.values)
                    TickerMode(
                      enabled: widget.visible && category == view,
                      child:
                          _visited.contains(view) ||
                              view == ExploreCategory.recent
                          ? _bodyFor(view)
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _count(BuildContext context, num value) => value >= 1000
    ? '${localeDecimal(context, value / 1000, digits: value >= 10000 ? 0 : 1)}K'
    : '$value';
