import 'features/feed/presentation/widgets/post_extras_view.dart';
import 'core/utils/post_extras.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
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
import 'features/feed/presentation/widgets/feed_post_author_line.dart';
import 'public_post_location.dart';
import 'post_map_picker.dart';
import 'feed_story_create_sheet.dart';
import 'feed_story_viewer.dart';
import 'feed_post_links.dart';
import 'feed_post_share_sheet.dart';
import 'feed_visitor_profile.dart';
import 'theme.dart';
import 'localization.dart';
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

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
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
  List<Json> communities = [];
  Json? activeCommunity;
  List<String>? postTopic;
  List<Json> communityPosts = [];
  bool communityPostsBusy = false;
  bool communityPostsMore = false;
  bool communityPostsFailed = false;
  bool _retryCommunityPostsAppend = false;
  int communityRevision = 0;
  String communityError = '';
  bool morePosts = false;
  bool moreSaved = false;
  bool loadingMore = false;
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

  /// When the user last turned a post's heart on, by post id.
  final _likeBursts = <int, DateTime>{};
  String error = '';
  Timer? _searchDebounce;
  int _searchRevision = 0;
  List<Json> _searchResults = [];
  bool _searching = false, _searchMore = false;
  String _searchError = '';

  @override
  void initState() {
    super.initState();
    _load();
    if (_searchActive) _schedulePostSearch();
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
      communityRevision++;
      activeCommunity = null;
      communityPosts = [];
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
    return Column(
      children: [
        header(timeline ? _storyTray() : null),
        Expanded(child: _body(context)),
      ],
    );
  }
}
