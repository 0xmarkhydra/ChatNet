import 'features/feed/presentation/widgets/post_extras_view.dart';
import 'core/utils/post_extras.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/widgets/soco_nav_clearance.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'models/feed_models.dart' show Story;
import 'core/widgets/mobile_subtab_bar.dart';
import 'presentation/feed_list_presenter.dart';
import 'presentation/post_topic_picker.dart';
import 'package:mime/mime.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'feed_post_detail.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'features/feed/presentation/events_screen.dart';
import 'features/feed/presentation/feed_thread_composer.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';
import 'core/widgets/sovo_burst.dart';
import 'core/widgets/sovo_refresh.dart';
import 'features/feed/presentation/widgets/feed_post_media.dart';
import 'features/feed/presentation/widgets/post_stamp.dart';
import 'features/feed/presentation/widgets/story_postcard.dart';
import 'features/feed/presentation/widgets/feed_thread_parts.dart';
import 'features/feed/presentation/widgets/post_background.dart';
import 'features/feed/models/post_reaction.dart';
import 'features/feed/models/feed_page_rows.dart';
import 'features/feed/presentation/widgets/feed_post_author_line.dart';
import 'public_post_location.dart';
import 'post_map_picker.dart';
import 'feed_story_create_sheet.dart';
import 'feed_story_viewer.dart';
import 'feed_post_links.dart';
import 'feed_post_share_sheet.dart';
import 'feed_visitor_profile.dart';
import 'localization.dart';
import 'core/utils/locale_number.dart';
import 'widgets.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/theme/sovo_hues.dart';

part 'features/feed/presentation/feed_screen/feed_screen_load.dart';
part 'features/feed/presentation/feed_screen/feed_screen_actions.dart';
part 'features/feed/presentation/feed_screen/feed_screen_post_options.dart';
part 'features/feed/presentation/feed_screen/feed_screen_composer.dart';
part 'features/feed/presentation/feed_screen/feed_screen_body.dart';
part 'features/feed/presentation/feed_screen/feed_screen_post.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({
    super.key,
    required this.api,
    required this.query,
    this.createRequest = 0,
    this.scrollTopRequest = 0,
    this.openPostRequest = 0,
    this.openPostId,
    this.showCommunities = false,
    this.onToggleCommunities,
    this.onOpenConversation,
    this.onOpenOwnProfile,
    this.headerBuilder,
    this.headerScrolls = false,
  });

  final Api api;
  final String query;
  final int createRequest;

  /// Bumped by the shell's back-to-top arrow to bring the timeline home.
  final int scrollTopRequest;
  final int openPostRequest;
  final int? openPostId;
  final bool showCommunities;
  final VoidCallback? onToggleCommunities;
  final ValueChanged<Json>? onOpenConversation;
  final VoidCallback? onOpenOwnProfile;

  /// Compact shell header. Receives the story tray while the timeline shows.
  final Widget Function(Widget? stories)? headerBuilder;

  /// Puts the header at the top of the timeline, so it scrolls away with the
  /// posts and is back as soon as the reader returns to the top. The page
  /// never resizes or jumps while the header comes and goes.
  final bool headerScrolls;

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

/// Lets the header's sky keep painting behind the status bar while the
/// timeline sits at its top, and clips posts out of it once scrolled.
class _StatusBarSkyClip extends CustomClipper<Rect> {
  _StatusBarSkyClip(this.controller, this.inset) : super(reclip: controller);

  final ScrollController controller;
  final double inset;

  @override
  Rect getClip(Size size) {
    // A second timeline can be attached for a frame while views swap.
    final position = controller.positions.lastOrNull;
    final offset = position != null && position.hasPixels
        ? position.pixels
        : 0.0;
    final above = (inset - offset).clamp(0.0, inset).toDouble();
    return Rect.fromLTRB(0, -above, size.width, size.height);
  }

  @override
  bool shouldReclip(_StatusBarSkyClip old) =>
      old.controller != controller || old.inset != inset;
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  final postController = TextEditingController();
  final _postTranslationCache = <(String, String), Future<String>>{};
  final postFocusNode = FocusNode();
  final _timeline = ScrollController();
  List<Json> posts = [];
  List<Json> stories = [];
  List<Json> attachments = [];
  List<Json> savedPosts = [];
  bool showingSaved = false;
  bool loadingCommunities = false;
  bool moreCommunities = false;
  int _communitiesOffset = 0;
  int _communitiesRevision = 0;
  bool _retryCommunitiesAppend = false;
  List<Json> communities = [];
  final _communityDirectory = CommunityDirectoryProjection();
  Json? activeCommunity;
  List<String>? postTopic;
  List<Json> communityPosts = [];
  bool communityPostsBusy = false;
  bool communityPostsMore = false;
  int? _communityPostsBefore;
  bool communityPostsFailed = false;
  bool _retryCommunityPostsAppend = false;
  int communityRevision = 0;
  String communityError = '';
  bool morePosts = false;
  int? _followingBefore;
  int? _legacyHomeBefore;
  bool _rankedHome = false;
  String? _rankedHomeCursor;
  bool moreSaved = false;
  bool _timelineRefreshing = false;
  bool _timelinePageLoading = false;
  bool _savedPageLoading = false;
  bool get loadingMore => showingSaved
      ? _savedPageLoading
      : _timelineRefreshing || _timelinePageLoading;
  bool _autoPageBlocked = false;
  bool _pageScheduled = false;
  String postVisibility = 'public';
  String postBackground = '';
  String checkInLocation = '';
  String feelingLine = '';
  List<String> taggedUsernames = [];
  bool loading = true;
  bool posting = false;
  bool uploading = false;
  final _pendingReactions = <int>{};
  final _feedReadReconciliation = FeedReadReconciliation();

  /// When the user last turned a post's heart on, by post id.
  final _likeBursts = <int, DateTime>{};
  String error = '';
  Timer? _searchDebounce;
  int _searchRevision = 0;
  List<Json> _searchResults = [];
  int? _searchBefore;
  bool _searching = false, _searchMore = false;
  String _searchError = '';
  bool _searchRetryAppend = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (_searchActive) _schedulePostSearch();
    if (widget.showCommunities) _loadCommunities();
    if (widget.openPostRequest > 0 && widget.openPostId != null) {
      final id = widget.openPostId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.openPostId == id) _openOriginalPost({'id': id});
      });
    }
  }

  @override
  void didUpdateWidget(covariant FeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query ||
        widget.showCommunities != oldWidget.showCommunities) {
      _autoPageBlocked = false;
      _schedulePostSearch();
    }
    if (widget.scrollTopRequest != oldWidget.scrollTopRequest &&
        _timeline.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _timeline.jumpTo(_timeline.position.minScrollExtent);
      } else {
        _timeline.animateTo(
          _timeline.position.minScrollExtent,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    }
    if (widget.createRequest != oldWidget.createRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openComposer();
      });
    }
    if (!widget.showCommunities && oldWidget.showCommunities) {
      _communitiesRevision++;
      _communityDirectory.clear();
      loadingCommunities = false;
      communityRevision++;
      activeCommunity = null;
      communityPosts = [];
      communityPostsMore = false;
      _communityPostsBefore = null;
      communityPostsBusy = false;
    }
    if (widget.showCommunities && !oldWidget.showCommunities) {
      _loadCommunities();
    }
    if (widget.openPostRequest != oldWidget.openPostRequest &&
        widget.openPostId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openOriginalPost({'id': widget.openPostId});
      });
    }
  }

  String _filter = 'feed.forYouTab';
  int _feedRevision = 0;
  Set<String> _friendAuthors = const {};

  final _reportingTargets = <(Api, int, String, int)>{};

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchRevision++;
    postController.dispose();
    postFocusNode.dispose();
    _timeline.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.headerBuilder;
    if (header == null) return _body(context);
    final timeline =
        !widget.showCommunities &&
        !_searchActive &&
        !showingSaved &&
        (error.isEmpty || posts.isNotEmpty);
    final top = header(timeline ? _storyTray() : null);
    final failed = error.isNotEmpty && posts.isEmpty;
    if (widget.headerScrolls && !loading && !failed) {
      return _body(context, leading: top);
    }
    return Column(
      children: [
        top,
        Expanded(child: _body(context)),
      ],
    );
  }
}
