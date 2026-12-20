part of '../../../../feed_screen.dart';

/// State shared by the feed screen's mixins. Each mixin owns one
/// responsibility and reaches the rest of the screen through these members.
abstract class _FeedScreenBase extends ConsumerState<FeedScreen> {
  final postController = TextEditingController();
  final _postTranslationCache = <(String, String), Future<String>>{};
  final postFocusNode = FocusNode();
  List<Json> posts = [];
  List<Json> stories = [];
  List<Json> attachments = [];
  List<Json> savedPosts = [];
  bool showingSaved = false;
  bool _savedFailed = false;
  bool showingLatest = false;
  bool showingFollowing = false;
  List<Json> followingPosts = [];
  bool moreFollowing = false;
  bool followingBusy = false;
  int followingRevision = 0;
  String followingError = '';
  bool loadingCommunities = false;
  bool moreCommunities = false;
  List<Json> communities = [];
  Json? activeCommunity;
  List<String>? postTopic;
  List<Json> communityPosts = [];
  bool communityPostsBusy = false;
  bool communityPostsMore = false;
  String communityPostsError = '';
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
  Json? selectedPlace;
  String feelingLine = '';
  List<String> taggedUsernames = [];
  bool loading = true;
  bool posting = false;
  bool uploading = false;
  final _pendingReactions = <int>{};
  String error = '';
  Timer? _searchDebounce;
  int _searchRevision = 0;
  List<Json> _searchResults = [];
  bool _searching = false, _searchMore = false;
  String _searchError = '';
  bool get _searchActive =>
      !widget.showCommunities && widget.query.trim().isNotEmpty;

  int _feedRevision = 0;

  // Implemented by the screen or another mixin.
  Future<void> _load();
  void _applyUpdatedPost(Json updated);
  Future<void> _createStory();
  Future<void> _openVisitor(String username);
  Future<void> _deleteStory(Json story);
  Future<Json?> _manageComment(Json post, Json comment, String action);
  Future<void> _showPostOptions(Json post);
  Future<void> _postAction(Json post, String action);
  void _show(String text);
}
