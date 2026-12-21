import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/app_providers.dart';
import 'presentation/feed_list_presenter.dart';
import 'presentation/post_topic_picker.dart';

import 'package:mime/mime.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'features/discover/presentation/place_page.dart';
import 'feed_post_detail.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/mobile_subtab_bar.dart';
import 'features/feed/presentation/widgets/topic_onboarding.dart';
import 'features/feed/presentation/widgets/feed_post_media.dart';
import 'features/feed/presentation/widgets/feed_story_card.dart';
import 'features/feed/models/post_reaction.dart';
import 'features/feed/presentation/widgets/feed_post_author_line.dart';
import 'features/feed/presentation/widgets/topic_links.dart';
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

part 'features/feed/presentation/screens/feed_screen_base.dart';
part 'features/feed/presentation/screens/feed_screen_loading.dart';
part 'features/feed/presentation/screens/feed_screen_publishing.dart';
part 'features/feed/presentation/screens/feed_screen_interactions.dart';
part 'features/feed/presentation/screens/feed_screen_stories.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({
    super.key,
    required this.api,
    required this.query,
    this.createRequest = 0,
    this.openPostRequest = 0,
    this.openPostId,
    this.showCommunities = false,
    this.onToggleCommunities,
    this.onOpenConversation,
    this.onOpenOwnProfile,
  });

  final Api api;
  final String query;
  final int createRequest;
  final int openPostRequest;
  final int? openPostId;
  final bool showCommunities;
  final VoidCallback? onToggleCommunities;
  final ValueChanged<Json>? onOpenConversation;
  final VoidCallback? onOpenOwnProfile;

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends _FeedScreenBase
    with _FeedLoading, _FeedPublishing, _FeedPostInteractions, _FeedStories {
  @override
  void initState() {
    super.initState();
    widget.api.topicRevision.addListener(_preferencesChanged);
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
    if (oldWidget.api != widget.api) {
      oldWidget.api.topicRevision.removeListener(_preferencesChanged);
      widget.api.topicRevision.addListener(_preferencesChanged);
      _preferencesChanged();
    }
    if (widget.query != oldWidget.query ||
        widget.showCommunities != oldWidget.showCommunities) {
      _autoPageBlocked = false;
      _schedulePostSearch();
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

  Widget _communitiesPanel() {
    final query = widget.query.trim().toLowerCase();
    final visible =
        communities
            .where(
              (room) => (room['name']?.toString() ?? '').toLowerCase().contains(
                query,
              ),
            )
            .toList()
          ..sort(
            (a, b) => (a['name']?.toString() ?? '').compareTo(
              b['name']?.toString() ?? '',
            ),
          );
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
        border: Border.all(color: context.sovo.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                key: const ValueKey('feed-communities-back'),
                tooltip: 'Quay lại bảng tin',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _openCommunities,
              ),
              Expanded(
                child: Text(
                  'Cộng đồng',
                  style: TextStyle(
                    color: context.sovo.text,
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                  ),
                ),
              ),
              Text(
                '${visible.length} cộng đồng',
                style: TextStyle(color: context.sovo.text2),
              ),
            ],
          ),
          Text(
            'Chọn cộng đồng để xem bài viết hoặc trò chuyện nhóm.',
            style: TextStyle(fontSize: 14, color: context.sovo.text2),
          ),
          const SizedBox(height: 10),
          if (loadingCommunities) const LinearProgressIndicator(),
          if (communityError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                communityError,
                style: const TextStyle(color: Colors.red),
              ),
            ),
          if (!loadingCommunities && communityError.isEmpty && visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                query.isEmpty
                    ? 'Bạn chưa tham gia cộng đồng nào.'
                    : 'Không tìm thấy cộng đồng phù hợp.',
              ),
            ),
          for (final room in visible)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                key: ValueKey('feed-community-${room['id']}'),
                leading: UserAvatar(
                  name: room['name']?.toString() ?? 'Cộng đồng',
                  group: true,
                  size: 43,
                  imageUrl: room['avatarUrl']?.toString(),
                  fetchProfileImage: false,
                ),
                title: Text(
                  room['name']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${room['memberCount'] ?? 0} thành viên'
                      '${((room['unreadCount'] as num?)?.toInt() ?? 0) > 0 ? ' · ${room['unreadCount']} tin chưa đọc' : ''}',
                    ),
                    Text(
                      room['lastMessage']?.toString().isNotEmpty == true
                          ? room['lastMessage'].toString()
                          : 'Xem cuộc trò chuyện và các kênh của nhóm',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: 'Trò chuyện',
                  icon: const Icon(Icons.chat_bubble_outline),
                  onPressed: () => widget.onOpenConversation?.call(room),
                ),
                onTap: () => _openCommunityFeed(room),
              ),
            ),
          if (moreCommunities)
            TextButton(
              key: const ValueKey('feed-communities-load-more'),
              onPressed: loadingCommunities
                  ? null
                  : () => _loadCommunities(append: true),
              child: const Text('Tải thêm cộng đồng'),
            ),
          if (communityError.isNotEmpty)
            TextButton(
              onPressed: loadingCommunities ? null : () => _loadCommunities(),
              child: const Text('Thử lại'),
            ),
        ],
      ),
    );
  }

  Widget _feedWidth(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );

  @override
  Future<void> _deleteStory(Json story) async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Xóa story?'),
            content: const Text('Story sẽ bị xóa ngay khỏi bảng tin.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Xóa'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    try {
      await widget.api.request('DELETE', '/api/stories/${story['id']}');
      if (mounted) {
        setState(
          () => stories.removeWhere((item) => item['id'] == story['id']),
        );
        ref.invalidate(storiesProvider);
      }
    } catch (value) {
      _show(value.toString());
    }
  }

  @override
  Future<Json?> _manageComment(Json post, Json comment, String action) async {
    final postId = (post['id'] as num).toInt();
    final commentId = (comment['id'] as num).toInt();
    if (action == 'report') {
      final reason = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Báo cáo bình luận'),
          children: [
            for (final reason in [
              'Nội dung spam',
              'Quấy rối hoặc xúc phạm',
              'Lừa đảo hoặc giả mạo',
              'Nội dung không phù hợp',
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, reason),
                child: Text(reason),
              ),
          ],
        ),
      );
      if (reason == null) return null;
      try {
        await widget.api.request('POST', '/api/feed/reports', {
          'targetType': 'comment',
          'targetId': commentId,
          'reason': reason,
        });
        if (mounted) _show(tr(context, 'feed.reportSubmitted'));
      } catch (cause) {
        _showReportError(cause);
      }
      return null;
    }
    if (action == 'delete') {
      final confirmed =
          await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Xóa bình luận?'),
              content: const Text(
                'Các phản hồi bên dưới bình luận cũng sẽ bị xóa.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Xóa'),
                ),
              ],
            ),
          ) ??
          false;
      if (!confirmed) return null;
      try {
        return object(
          await widget.api.request(
            'DELETE',
            '/api/posts/$postId/comments/$commentId',
          ),
        );
      } catch (err) {
        _show(err.toString());
        return null;
      }
    }
    if (action == 'edit') {
      final editor = TextEditingController(
        text: comment['content']?.toString() ?? '',
      );
      final content = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Chỉnh sửa bình luận'),
          content: TextField(
            controller: editor,
            minLines: 2,
            maxLines: 5,
            maxLength: 1000,
            decoration: const InputDecoration(hintText: 'Nội dung bình luận'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, editor.text.trim()),
              child: const Text('Lưu'),
            ),
          ],
        ),
      );
      editor.dispose();
      if (content == null || content.isEmpty) return null;
      try {
        return object(
          await widget.api.request(
            'PATCH',
            '/api/posts/$postId/comments/$commentId',
            {'content': content},
          ),
        );
      } catch (err) {
        _show(err.toString());
        return null;
      }
    }
    return null;
  }

  @override
  Future<void> _showPostOptions(Json post) async {
    final mine = post['author'] == widget.api.user['username'];
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: context.sovo.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SocoTokens.radius2xl),
        ),
      ),
      builder: (sheetContext) {
        Widget option(
          String key,
          IconData icon,
          String label, {
          bool danger = false,
        }) {
          return ListTile(
            leading: Icon(
              icon,
              size: 22,
              color: danger ? context.sovo.badge : context.sovo.text,
            ),
            title: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: danger ? context.sovo.badge : context.sovo.text,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            minTileHeight: 52,
            onTap: () {
              Navigator.pop(sheetContext);
              _postAction(post, key);
            },
          );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 15),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                child: Text(
                  'Tùy chọn bài viết',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: context.sovo.text,
                  ),
                ),
              ),
              option(
                'save',
                Icons.bookmark_border_rounded,
                post['saved'] == true ? 'Bỏ lưu bài viết' : 'Lưu bài viết',
              ),
              option('share', Icons.ios_share_rounded, 'Chia sẻ bài viết'),
              option('copy', Icons.link_rounded, 'Sao chép liên kết'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                child: Divider(height: 1),
              ),
              if (mine) ...[
                if (post['repostKind'] != 'quick')
                  option('edit', Icons.edit_outlined, 'Chỉnh sửa bài viết'),
                option(
                  'delete',
                  Icons.delete_outline_rounded,
                  post['repostKind'] == 'quick'
                      ? 'Bỏ đăng lại'
                      : 'Xóa bài viết',
                  danger: true,
                ),
              ] else
                option('report', Icons.flag_outlined, 'Báo cáo bài viết'),
            ],
          ),
        );
      },
    );
  }

  @override
  Future<void> _postAction(Json post, String action) async {
    final id = (post['id'] as num).toInt();
    switch (action) {
      case 'share':
        try {
          final box = context.findRenderObject() as RenderBox?;
          await SharePlus.instance.share(
            ShareParams(
              text: postShareUri(
                id,
                username: post['author']?.toString(),
              ).toString(),
              sharePositionOrigin: box == null
                  ? const Rect.fromLTWH(0, 0, 1, 1)
                  : box.localToGlobal(Offset.zero) & box.size,
            ),
          );
        } catch (err) {
          _show('Không thể chia sẻ bài viết: $err');
        }
        return;
      case 'copy':
        final link = postShareUri(
          id,
          username: post['author']?.toString(),
        ).toString();
        await Clipboard.setData(ClipboardData(text: link));
        _show('Đã sao chép liên kết bài viết.');
        return;
      case 'save':
        try {
          final updated = object(
            await widget.api.request('POST', '/api/posts/$id/save'),
          );
          _applyUpdatedPost(updated);
          _show(updated['saved'] == true ? 'Đã lưu bài viết.' : 'Đã bỏ lưu.');
        } catch (err) {
          _show(err.toString());
        }
        return;
      case 'delete':
        final yes =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(
                  post['repostKind'] == 'quick'
                      ? 'Bỏ đăng lại bài viết?'
                      : 'Xóa bài viết?',
                ),
                content: Text(
                  post['repostKind'] == 'quick'
                      ? 'Bài viết gốc sẽ không bị xóa.'
                      : 'Bài viết cùng các bình luận sẽ bị xóa.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(
                      post['repostKind'] == 'quick' ? 'Bỏ đăng lại' : 'Xóa',
                    ),
                  ),
                ],
              ),
            ) ??
            false;
        if (!yes) return;
        try {
          await widget.api.request('DELETE', '/api/posts/$id');
          if (mounted) {
            setState(() {
              posts.removeWhere((item) => item['id'] == id);
              communityPosts.removeWhere((item) => item['id'] == id);
              savedPosts.removeWhere((item) => item['id'] == id);
            });
          }
          _show(
            post['repostKind'] == 'quick'
                ? 'Đã bỏ đăng lại.'
                : 'Đã xóa bài viết.',
          );
          if (post['repostKind'] == 'quick') await _load();
        } catch (err) {
          _show(err.toString());
        }
        return;
      case 'report':
        final reason = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Báo cáo bài viết'),
            children: [
              for (final reason in [
                'Nội dung spam',
                'Quấy rối hoặc xúc phạm',
                'Lừa đảo hoặc giả mạo',
                'Nội dung không phù hợp',
              ])
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, reason),
                  child: Text(reason),
                ),
            ],
          ),
        );
        if (reason == null) return;
        try {
          await widget.api.request('POST', '/api/feed/reports', {
            'targetType': 'post',
            'targetId': id,
            'reason': reason,
          });
          if (mounted) _show(tr(context, 'feed.reportSubmitted'));
        } catch (cause) {
          _showReportError(cause);
        }
        return;
      case 'edit':
        var editCheckIn = namedPostCheckIn(post);
        String? editPlaceId;
        final rawContent = post['content']?.toString() ?? '';
        final initialText = editCheckIn.isEmpty
            ? rawContent
            : rawContent
                  .replaceAll('\r\n', '\n')
                  .split('\n')
                  .skip(1)
                  .join('\n');
        var editedText = initialText;
        var visibility = post['visibility']?.toString() ?? 'public';
        var background = post['background']?.toString() ?? '';
        var busy = false;
        var locationDenied = false;
        final requiresLocationForPublic =
            post['visibility'] != null && post['visibility'] != 'public';
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheetState) => Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                18,
                18,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Chỉnh sửa bài viết',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      initialValue: initialText,
                      onChanged: (value) => editedText = value,
                      maxLines: 5,
                      minLines: 2,
                      maxLength: 5000,
                      decoration: const InputDecoration(
                        labelText: 'Nội dung bài viết',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<String>(
                      value: visibility,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'public',
                          child: Text('🌐 Công khai'),
                        ),
                        DropdownMenuItem(
                          value: 'friends',
                          child: Text('👥 Bạn bè'),
                        ),
                        DropdownMenuItem(
                          value: 'private',
                          child: Text('🔒 Chỉ mình tôi'),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setSheetState(() {
                                  visibility = value;
                                  locationDenied = false;
                                });
                              }
                            },
                    ),
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final item in [
                          '',
                          'violet',
                          'blue',
                          'sunset',
                          'mint',
                          'night',
                        ])
                          ChoiceChip(
                            label: Text(item.isEmpty ? 'Không nền' : item),
                            selected: background == item,
                            onSelected: busy
                                ? null
                                : (_) => setSheetState(() => background = item),
                          ),
                      ],
                    ),
                    if (visibility == 'public')
                      Wrap(
                        children: [
                          TextButton.icon(
                            icon: const AppIcon(LucideIcons.mapPin),
                            label: Text(
                              editCheckIn.isEmpty
                                  ? tr(ctx, 'discover.places')
                                  : editCheckIn,
                            ),
                            onPressed: busy
                                ? null
                                : () async {
                                    final place = await pickPlace(
                                      ctx,
                                      widget.api,
                                    );
                                    if (ctx.mounted && place != null) {
                                      setSheetState(() {
                                        editCheckIn = place['name'] as String;
                                        editPlaceId = place['id'] as String;
                                      });
                                    }
                                  },
                          ),
                          if (editCheckIn.isNotEmpty)
                            IconButton(
                              tooltip: tr(ctx, 'ui.delete'),
                              icon: const AppIcon(LucideIcons.x),
                              onPressed: busy
                                  ? null
                                  : () => setSheetState(() {
                                      editCheckIn = '';
                                      editPlaceId = '';
                                    }),
                            ),
                        ],
                      ),
                    if (visibility != 'public')
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                final result = await choosePostMapLocation(
                                  ctx,
                                  editCheckIn,
                                );
                                if (result != null && ctx.mounted) {
                                  setSheetState(() {
                                    editCheckIn = result;
                                    editPlaceId = '';
                                  });
                                }
                              },
                        icon: const Icon(Icons.location_on_outlined),
                        label: Text(
                          editCheckIn.isEmpty
                              ? 'Chọn vị trí trên bản đồ'
                              : checkInDisplayName(editCheckIn),
                        ),
                      ),
                    if (visibility == 'public' && requiresLocationForPublic)
                      Text(tr(context, 'feed.publicLocationNotice')),
                    if (locationDenied && visibility == 'public')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          key: const ValueKey('feed-edit-location-denied'),
                          liveRegion: true,
                          child: Text(
                            tr(ctx, 'feed.publicEditLocationDenied'),
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setSheetState(() {
                                busy = true;
                                locationDenied = false;
                              });
                              try {
                                final location =
                                    visibility == 'public' &&
                                        requiresLocationForPublic
                                    ? await capturePublicPostLocation()
                                    : null;
                                if (!ctx.mounted) return;
                                final updated = object(
                                  await widget.api.request(
                                    'PATCH',
                                    '/api/posts/$id',
                                    {
                                      'content': [
                                        if (editCheckIn.isNotEmpty)
                                          '📍 $editCheckIn',
                                        if (editedText.trim().isNotEmpty)
                                          editedText.trim(),
                                      ].join('\n'),
                                      'visibility': visibility,
                                      'background': background,
                                      'publishLocation': ?location,
                                      if (visibility == 'public' &&
                                          editPlaceId != null)
                                        'placeId': editPlaceId,
                                    },
                                  ),
                                );
                                _applyUpdatedPost(updated);
                                if (ctx.mounted) Navigator.pop(ctx);
                                _show('Đã cập nhật bài viết.');
                              } on PublicPostLocationPermissionDenied {
                                if (ctx.mounted) {
                                  setSheetState(() {
                                    locationDenied = true;
                                    busy = false;
                                  });
                                }
                              } catch (err) {
                                _show(err.toString());
                                if (ctx.mounted) {
                                  setSheetState(() => busy = false);
                                }
                              }
                            },
                      child: Text(busy ? 'Đang lưu...' : 'Lưu thay đổi'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        return;
    }
  }

  void _showReportError(Object cause) {
    if (!mounted) return;
    final status = cause is ApiError ? cause.status : null;
    final key = switch (status) {
      401 => 'feed.reportAuthRequired',
      404 => 'feed.reportTargetUnavailable',
      429 => 'feed.reportRateLimited',
      int code when code >= 400 && code < 500 => 'feed.reportRejected',
      _ => 'feed.reportSubmitFailed',
    };
    _show(tr(context, key));
  }

  @override
  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _chooseTags(StateSetter refreshSheet) async {
    try {
      final friends = objects(await widget.api.request('GET', '/api/friends'));
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refreshTags) => SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .58,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'Gắn thẻ bạn bè',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: friends.length,
                      itemBuilder: (context, index) {
                        final person = friends[index];
                        final username = person['username']?.toString() ?? '';
                        return CheckboxListTile(
                          title: Text(
                            person['displayName']?.toString() ?? username,
                          ),
                          subtitle: Text('@$username'),
                          value: taggedUsernames.contains(username),
                          onChanged: username.isEmpty
                              ? null
                              : (checked) {
                                  setState(() {
                                    if (checked == true) {
                                      if (!taggedUsernames.contains(username)) {
                                        taggedUsernames.add(username);
                                      }
                                    } else {
                                      taggedUsernames.remove(username);
                                    }
                                  });
                                  refreshTags(() {});
                                  refreshSheet(() {});
                                },
                        );
                      },
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Xong'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      _show('Không tải được danh sách bạn bè: $error');
    }
  }

  Future<void> _chooseFeeling(StateSetter refreshSheet) async {
    const feelings = [
      ('😊', 'vui vẻ'),
      ('🥰', 'hạnh phúc'),
      ('🤩', 'hào hứng'),
      ('😌', 'bình yên'),
      ('🙏', 'biết ơn'),
      ('😍', 'yêu đời'),
      ('😔', 'buồn'),
      ('😟', 'lo lắng'),
      ('😴', 'mệt mỏi'),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final item in feelings)
              ListTile(
                leading: Text(item.$1, style: const TextStyle(fontSize: 24)),
                title: Text(item.$2),
                onTap: () =>
                    Navigator.pop(ctx, '${item.$1} Đang cảm thấy ${item.$2}'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Bỏ cảm xúc'),
            ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() => feelingLine = choice);
      refreshSheet(() {});
    }
  }

  Future<void> _chooseCheckIn(StateSetter refreshSheet) async {
    if (postTopic == null && postVisibility != 'public') {
      final result = await choosePostMapLocation(context, checkInLocation);
      if (result != null && mounted) {
        setState(() {
          checkInLocation = result;
          selectedPlace = null;
        });
        refreshSheet(() {});
      }
      return;
    }
    var locationName = checkInDisplayName(checkInLocation);
    Json? choice = selectedPlace;
    final location = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'discover.places')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: locationName,
              onChanged: (value) {
                locationName = value;
                choice = null;
              },
              autofocus: true,
              maxLength: 120,
              decoration: const InputDecoration(hintText: 'Nhập tên địa điểm'),
            ),
            TextButton.icon(
              icon: const AppIcon(LucideIcons.mapPin),
              label: Text(tr(ctx, 'discover.placeQuery')),
              onPressed: () async {
                final place = await pickPlace(ctx, widget.api);
                if (!ctx.mounted || place == null) return;
                choice = place;
                Navigator.pop(ctx, place['name']);
              },
            ),
            Text(
              (postTopic != null || postVisibility == 'public')
                  ? 'Bài công khai luôn có vị trí GPS. Địa điểm nhập thêm là check-in tùy chọn.'
                  : 'Không bắt buộc. Chỉ người có quyền xem bài viết mới thấy vị trí này.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Xóa'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, locationName.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (location != null && mounted) {
      setState(() {
        checkInLocation = location;
        selectedPlace = location.isEmpty ? null : choice;
      });
      refreshSheet(() {});
    }
  }

  Future<void> _openComposer() async {
    if (!mounted) return;
    var confirming = false;
    var locationDenied = false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (routeContext) => StatefulBuilder(
          builder: (sheetContext, setComposerState) {
            void refreshSheet(VoidCallback update) {
              if (sheetContext.mounted) setComposerState(update);
            }

            final colors = Theme.of(sheetContext).colorScheme;
            final enabled = !posting && !uploading;
            final hasContent =
                postController.text.trim().isNotEmpty ||
                attachments.isNotEmpty ||
                taggedUsernames.isNotEmpty ||
                checkInLocation.isNotEmpty ||
                feelingLine.isNotEmpty;
            final name =
                widget.api.user['displayName']?.toString() ??
                widget.api.user['username']?.toString() ??
                '';
            final effectiveVisibility = postTopic == null
                ? postVisibility
                : 'public';
            final topicsValid =
                postTopic == null ||
                (postTopic!.isNotEmpty &&
                    postTopic!.length <= 5 &&
                    postTopic!.every(
                      (name) =>
                          name.trim().isNotEmpty && name.runes.length <= 80,
                    ));
            String audienceLabel(BuildContext ctx, String visibility) =>
                tr(ctx, switch (visibility) {
                  'friends' => 'feed.postCompose.friends',
                  'private' => 'feed.postCompose.private',
                  _ => 'feed.postCompose.public',
                });
            final audience = audienceLabel(sheetContext, effectiveVisibility);
            final audienceIcon = switch (effectiveVisibility) {
              'friends' => LucideIcons.users,
              'private' => LucideIcons.lock,
              _ => LucideIcons.globe,
            };
            Future<void> publish() async {
              if (!enabled ||
                  !hasContent ||
                  !topicsValid ||
                  confirming ||
                  posting ||
                  uploading) {
                return;
              }
              confirming = true;
              try {
                FocusScope.of(sheetContext).unfocus();
                final confirmed = await showDialog<bool>(
                  context: sheetContext,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr(ctx, 'feed.postCompose.confirm')),
                    scrollable: effectiveVisibility == 'public',
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AppIcon(audienceIcon),
                            const SizedBox(width: 8),
                            Expanded(child: Text(audience)),
                          ],
                        ),
                        if (effectiveVisibility == 'public') ...[
                          const SizedBox(height: 12),
                          Text(tr(ctx, 'feed.publicLocationNotice')),
                        ],
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(tr(ctx, 'feed.postCompose.back')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(tr(ctx, 'feed.postCompose.publish')),
                      ),
                    ],
                  ),
                );
                if (confirmed != true || !sheetContext.mounted) return;
                final future = _createPost();
                refreshSheet(() => locationDenied = false);
                final published = await future;
                if (!sheetContext.mounted) return;
                if (published) {
                  Navigator.pop(sheetContext);
                } else {
                  refreshSheet(() {});
                }
              } on PublicPostLocationPermissionDenied {
                refreshSheet(() => locationDenied = true);
              } finally {
                confirming = false;
              }
            }

            Future<void> pickMedia() async {
              if (!enabled) return;
              final future = _pickAndUpload('feed', multiple: true);
              refreshSheet(() {});
              await future;
              refreshSheet(() {});
            }

            Widget option(
              IconData icon,
              String label,
              VoidCallback callback, {
              bool active = false,
            }) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: active ? colors.primaryContainer : context.sovo.surface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: active ? colors.primary : colors.outlineVariant,
                  ),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: enabled ? callback : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          icon,
                          size: 18,
                          color: active ? colors.primary : colors.onSurface,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: active ? colors.primary : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            Widget advanceButton() => ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 138),
              child: FilledButton(
                key: const ValueKey('feed-post-compose-next'),
                onPressed: enabled && hasContent && topicsValid
                    ? publish
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(76, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  tr(
                    sheetContext,
                    posting
                        ? 'feed.postCompose.posting'
                        : 'feed.postCompose.next',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            );

            return PopScope(
              canPop: enabled,
              child: Scaffold(
                backgroundColor: context.sovo.bg,
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  centerTitle: false,
                  actions: [advanceButton(), const SizedBox(width: 12)],
                  leading: IconButton(
                    tooltip: tr(sheetContext, 'feed.postCompose.close'),
                    onPressed: enabled
                        ? () => Navigator.pop(sheetContext)
                        : null,
                    icon: const AppIcon(LucideIcons.x, size: 24),
                  ),
                  title: const Text(
                    'Bài viết mới',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                ),
                body: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            UserAvatar(
                              name: name,
                              username: widget.api.user['username']?.toString(),
                              size: 42,
                              circular: true,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  PopupMenuButton<String>(
                                    key: const ValueKey(
                                      'feed-post-compose-audience',
                                    ),
                                    enabled: enabled && postTopic == null,
                                    initialValue: effectiveVisibility,
                                    onSelected: (value) {
                                      setState(() => postVisibility = value);
                                      refreshSheet(
                                        () => locationDenied = false,
                                      );
                                    },
                                    itemBuilder: (menuContext) => [
                                      for (final value in [
                                        'public',
                                        'friends',
                                        'private',
                                      ])
                                        PopupMenuItem(
                                          value: value,
                                          child: Text(
                                            audienceLabel(menuContext, value),
                                          ),
                                        ),
                                    ],
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        minHeight: 44,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AppIcon(audienceIcon, size: 14),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              audience,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const AppIcon(
                                            LucideIcons.chevronDown,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (effectiveVisibility == 'public')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: InkWell(
                                        onTap: () => showDialog<void>(
                                          context: sheetContext,
                                          builder: (ctx) => AlertDialog(
                                            title: Text(
                                              tr(
                                                ctx,
                                                'feed.postCompose.locationDetails',
                                              ),
                                            ),
                                            content: Text(
                                              tr(
                                                ctx,
                                                'feed.publicLocationNotice',
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: Text(
                                                  tr(
                                                    ctx,
                                                    'feed.postCompose.locationAcknowledged',
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            AppIcon(
                                              LucideIcons.mapPin,
                                              size: 14,
                                              color: colors.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                'Vị trí của bạn sẽ được chia sẻ',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            AppIcon(
                                              LucideIcons.info,
                                              size: 14,
                                              color: colors.onSurfaceVariant,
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
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            option(
                              LucideIcons.userRoundPlus,
                              'Gắn thẻ',
                              () => _chooseTags(refreshSheet),
                              active: taggedUsernames.isNotEmpty,
                            ),
                            option(
                              LucideIcons.mapPin,
                              'Vị trí',
                              () => _chooseCheckIn(refreshSheet),
                              active: checkInLocation.isNotEmpty,
                            ),
                            option(
                              LucideIcons.smile,
                              'Cảm xúc',
                              () => _chooseFeeling(refreshSheet),
                              active: feelingLine.isNotEmpty,
                            ),
                            option(LucideIcons.palette, 'Nền chữ', () {
                              setState(
                                () => postBackground = postBackground.isEmpty
                                    ? 'violet'
                                    : '',
                              );
                              refreshSheet(() {});
                            }, active: postBackground.isNotEmpty),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (locationDenied &&
                                  effectiveVisibility == 'public')
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Semantics(
                                    key: const ValueKey(
                                      'feed-compose-location-denied',
                                    ),
                                    liveRegion: true,
                                    child: Text(
                                      tr(
                                        sheetContext,
                                        postTopic == null
                                            ? 'feed.publicLocationDenied'
                                            : 'feed.publicLocationDeniedTopic',
                                      ),
                                      style: TextStyle(color: colors.error),
                                    ),
                                  ),
                                ),
                              const Text(
                                'Nơi đăng bài',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  ChoiceChip(
                                    label: const Text('Trang cá nhân'),
                                    selected: postTopic == null,
                                    onSelected: enabled
                                        ? (_) {
                                            setState(() => postTopic = null);
                                            refreshSheet(() {});
                                          }
                                        : null,
                                  ),
                                  ChoiceChip(
                                    label: const Text('Chủ đề'),
                                    selected: postTopic != null,
                                    onSelected: enabled
                                        ? (_) {
                                            setState(
                                              () => postTopic =
                                                  postTopic ?? <String>[],
                                            );
                                            refreshSheet(() {});
                                          }
                                        : null,
                                  ),
                                ],
                              ),
                              if (postTopic != null)
                                PostTopicPicker(
                                  api: widget.api,
                                  selected: postTopic!,
                                  disabled: !enabled,
                                  onChanged: (topics) {
                                    setState(() => postTopic = topics);
                                    refreshSheet(() {});
                                  },
                                ),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('feed-post-compose-input'),
                                controller: postController,
                                focusNode: postFocusNode,
                                enabled: enabled,
                                maxLines: null,
                                minLines: 5,
                                maxLength: 5000,
                                onChanged: (_) => refreshSheet(() {}),
                                style: TextStyle(
                                  fontSize: 16,
                                  height: 1.2,
                                  color: colors.onSurface,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Bạn đang nghĩ gì?',
                                  filled: true,
                                  fillColor: colors.surface,
                                  contentPadding: const EdgeInsets.all(14),
                                  counterText: '',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                              ),
                              if (attachments.isNotEmpty)
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (var i = 0; i < attachments.length; i++)
                                      InputChip(
                                        label: Text(
                                          attachments[i]['name']?.toString() ??
                                              'Media',
                                        ),
                                        avatar: const AppIcon(
                                          LucideIcons.image,
                                          size: 16,
                                        ),
                                        onDeleted: !enabled
                                            ? null
                                            : () {
                                                setState(
                                                  () => attachments.removeAt(i),
                                                );
                                                refreshSheet(() {});
                                              },
                                      ),
                                  ],
                                ),
                              if (checkInLocation.isNotEmpty)
                                Chip(
                                  avatar: const AppIcon(
                                    LucideIcons.mapPin,
                                    size: 16,
                                  ),
                                  label: Text(
                                    checkInDisplayName(checkInLocation),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onDeleted: !enabled
                                      ? null
                                      : () {
                                          setState(() {
                                            checkInLocation = '';
                                            selectedPlace = null;
                                          });
                                          refreshSheet(() {});
                                        },
                                ),
                              if (taggedUsernames.isNotEmpty)
                                Text(
                                  'Cùng với ${taggedUsernames.map((name) => '@$name').join(', ')}',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              if (feelingLine.isNotEmpty)
                                Text(
                                  feelingLine,
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      ColoredBox(
                        color: context.sovo.surface,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: 'Ảnh / video',
                                onPressed: enabled ? pickMedia : null,
                                icon: const AppIcon(
                                  LucideIcons.images,
                                  size: 24,
                                ),
                              ),
                              if (uploading)
                                const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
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
          },
        ),
      ),
    );
  }

  Widget _compactComposer() {
    final enabled = !posting && !uploading;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        border: Border(bottom: BorderSide(color: context.sovo.line)),
      ),
      child: Row(
        children: [
          UserAvatar(
            name: widget.api.user['displayName']?.toString() ?? '',
            username: widget.api.user['username']?.toString(),
            size: SocoTokens.controlMd,
            circular: true,
            showShadow: false,
            fetchProfileImage: !widget.api.isDemo,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              key: const ValueKey('feed-composer-open'),
              onTap: enabled ? _openComposer : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr(
                      context,
                      postController.text.trim().isEmpty
                          ? 'feed.threadPrompt'
                          : 'feed.continuePost',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.sovo.text3, fontSize: 15),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            key: const ValueKey('feed-composer-publish'),
            onPressed: enabled ? _openComposer : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, SocoTokens.touch),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            child: Text(tr(context, 'feed.publishShort')),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    widget.api.topicRevision.removeListener(_preferencesChanged);
    _searchDebounce?.cancel();
    _searchRevision++;
    postController.dispose();
    postFocusNode.dispose();
    super.dispose();
  }

  Widget _emptyFeed(BuildContext context) {
    final (title, hint) = _searchActive
        ? ('feed.searchEmpty', 'feed.searchHint')
        : showingSaved
        ? ('feed.savedEmpty', 'feed.savedHint')
        : showingFollowing
        ? ('feed.followingEmpty', 'feed.followingHint')
        : ('feed.empty', 'feed.emptyHint');
    return EmptyState(
      icon: Icons.dynamic_feed_outlined,
      title: tr(context, title),
      description: tr(context, hint),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && posts.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Chưa tải được bảng tin',
        description: error,
        action: FilledButton(
          onPressed: _retryLoad,
          child: const Text('Thử lại'),
        ),
      );
    }
    final visible = collapseQuickReposts(
      _searchActive
          ? _searchResults
          : filterFeedPosts(
              showingSaved
                  ? savedPosts
                  : showingFollowing
                  ? followingPosts
                  : posts,
            ),
    ).toList();
    // Keep stored posts in chronological cursor order; only rank presentation.
    if (!_searchActive &&
        !showingSaved &&
        !showingLatest &&
        !showingFollowing &&
        visible.any((post) => post['recommendationScore'] is num)) {
      final ranked = visible.any((post) => post['recommendationOrder'] is num);
      visible.sort((a, b) {
        if (ranked) {
          return ((b['recommendationOrder'] ?? b['id']) as num).compareTo(
            (a['recommendationOrder'] ?? a['id']) as num,
          );
        }
        final score = ((b['recommendationScore'] as num?) ?? 0).compareTo(
          (a['recommendationScore'] as num?) ?? 0,
        );
        return score != 0
            ? score
            : ((b['id'] as num?) ?? 0).compareTo((a['id'] as num?) ?? 0);
      });
    }
    return ColoredBox(
      color: context.sovo.bg,
      child: RefreshIndicator(
        onRefresh: () => widget.showCommunities
            ? (activeCommunity == null
                  ? _loadCommunities()
                  : _openCommunityFeed(activeCommunity!))
            : _searchActive
            ? _searchPosts(++_searchRevision)
            : showingSaved
            ? _loadSaved()
            : showingFollowing
            ? _loadFollowing()
            : _load(),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onFeedScroll,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (widget.showCommunities) ...[
                if (activeCommunity == null)
                  SliverToBoxAdapter(child: _feedWidth(_communitiesPanel()))
                else ...[
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            leading: IconButton(
                              tooltip: tr(context, 'common.back'),
                              icon: const Icon(Icons.arrow_back),
                              onPressed: _closeCommunityFeed,
                            ),
                            title: Text(
                              activeCommunity?['name']?.toString() ?? '',
                            ),
                            trailing: IconButton(
                              tooltip: 'Trò chuyện',
                              icon: const Icon(Icons.chat_bubble_outline),
                              onPressed: () => widget.onOpenConversation?.call(
                                activeCommunity!,
                              ),
                            ),
                          ),
                          if (communityPostsBusy)
                            const LinearProgressIndicator(),
                          if (communityPostsError.isNotEmpty)
                            TextButton(
                              onPressed: () =>
                                  _openCommunityFeed(activeCommunity!),
                              child: Text(communityPostsError),
                            ),
                          if (!communityPostsBusy &&
                              communityPostsError.isEmpty &&
                              communityPosts.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('Chưa có bài viết trong cộng đồng.'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) =>
                          _feedWidth(_post(communityPosts[index])),
                      childCount: communityPosts.length,
                    ),
                  ),
                  if (communityPostsMore)
                    SliverToBoxAdapter(
                      child: TextButton(
                        onPressed: communityPostsBusy
                            ? null
                            : () => _openCommunityFeed(
                                activeCommunity!,
                                append: true,
                              ),
                        child: const Text('Tải thêm'),
                      ),
                    ),
                ],
              ] else ...[
                SliverToBoxAdapter(
                  child: _feedWidth(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _storyTray(),
                        _compactComposer(),
                        if (showingSaved)
                          TextButton(
                            onPressed: () =>
                                setState(() => showingSaved = false),
                            child: const Text('Quay lại Bảng tin'),
                          ),
                      ],
                    ),
                  ),
                ),
                if (!showingSaved)
                  PinnedHeaderSliver(
                    child: ColoredBox(
                      color: context.sovo.bg,
                      child: _feedWidth(
                        MobileSubtabBar(
                          labels: [
                            tr(context, 'feed.forYou'),
                            tr(context, 'feed.latest'),
                            tr(context, 'feed.followingTab'),
                          ],
                          tabKeys: const [
                            ValueKey('feed-for-you'),
                            ValueKey('feed-latest'),
                            ValueKey('feed-following'),
                          ],
                          selectedIndex: showingFollowing
                              ? 2
                              : showingLatest
                              ? 1
                              : 0,
                          onSelected: (index) => _chooseFeedMode(
                            latest: index == 1,
                            following: index == 2,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!showingSaved)
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SocoTokens.space3,
                        ),
                        child: TextButton(
                          key: const ValueKey('feed-nearby'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, SocoTokens.touch),
                          ),
                          onPressed: _openDiscovery,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(tr(context, 'feed.nearbyPosts')),
                              ),
                              const SizedBox(width: SocoTokens.space2),
                              const AppIcon(LucideIcons.arrowRight),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!showingSaved &&
                    !showingFollowing &&
                    !showingLatest &&
                    !_searchActive)
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      TopicOnboarding(
                        key: ValueKey((widget.api, widget.api.user['id'])),
                        api: widget.api,
                      ),
                    ),
                  ),
                if (_searchActive && _searchError.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      TextButton(
                        onPressed: () => _searchPosts(++_searchRevision),
                        child: Text(_searchError),
                      ),
                    ),
                  )
                else if (_searchActive && _searching && visible.isEmpty)
                  const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (showingSaved && !_searchActive && _savedFailed)
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      TextButton(
                        onPressed: () => _loadSaved(),
                        child: Text(tr(context, 'feed.savedError')),
                      ),
                    ),
                  )
                else if (showingSaved &&
                    !_searchActive &&
                    loadingMore &&
                    visible.isEmpty)
                  const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (!showingSaved &&
                    showingFollowing &&
                    followingError.isNotEmpty &&
                    !_searchActive)
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      TextButton(
                        onPressed: () => _loadFollowing(),
                        child: Text(followingError),
                      ),
                    ),
                  )
                else if (!showingSaved &&
                    showingFollowing &&
                    followingBusy &&
                    visible.isEmpty &&
                    !_searchActive)
                  const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (visible.isEmpty)
                  SliverToBoxAdapter(child: _emptyFeed(context))
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => KeyedSubtree(
                        key: ValueKey('feed-row-${visible[index]['id']}'),
                        child: _feedWidth(_post(visible[index])),
                      ),
                      childCount: visible.length,
                      findChildIndexCallback: (key) {
                        final index = visible.indexWhere(
                          (post) => key == ValueKey('feed-row-${post['id']}'),
                        );
                        return index < 0 ? null : index;
                      },
                    ),
                  ),
                if (_hasNextPage)
                  SliverToBoxAdapter(
                    child: _feedWidth(
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
                        child: OutlinedButton(
                          onPressed: loadingMore || _searching || followingBusy
                              ? null
                              : _loadMore,
                          child: Text(
                            loadingMore || _searching || followingBusy
                                ? 'Đang tải...'
                                : 'Tải thêm bài viết',
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              // Clear the floating tab bar so it never covers the last post.
              const SliverToBoxAdapter(
                child: SizedBox(height: SocoTokens.bottomNavClearance),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _compactCount(int count) {
    if (count < 1000) return '$count';
    final scaled = (count / 1000).toStringAsFixed(1);
    return '${scaled.endsWith('.0') ? scaled.substring(0, scaled.length - 2) : scaled}K';
  }

  Widget _post(Json post) {
    final compactAuthor = MediaQuery.sizeOf(context).width <= 760;
    final media = objects(post['attachments']);
    final original = post['originalPost'] is Map
        ? object(post['originalPost'])
        : null;
    final comments = objects(post['comments']);
    final commentCount =
        (post['commentCount'] as num?)?.toInt() ?? comments.length;
    final liked = post['liked'] == true;
    final likes = (post['likes'] as num?)?.toInt() ?? 0;
    final engagementStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      foregroundColor: context.sovo.text2,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(SocoTokens.touch, SocoTokens.touch),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
    );
    // Post card: surface, hairline border, 22 radius, 12 gutters.
    return Container(
      key: ValueKey('feed-post-${post['id']}'),
      margin: const EdgeInsets.fromLTRB(
        SocoTokens.space3,
        SocoTokens.space2,
        SocoTokens.space3,
        SocoTokens.space1,
      ),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
        border: Border.all(color: context.sovo.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: ValueKey('feed-post-author-${post['id']}'),
            onTap: () => _openVisitor(post['author']?.toString() ?? ''),
            borderRadius: BorderRadius.circular(50),
            child: SizedBox.square(
              dimension: compactAuthor ? SocoTokens.touch : 40,
              child: Center(
                child: UserAvatar(
                  name: post['authorDisplayName']?.toString().isNotEmpty == true
                      ? post['authorDisplayName'].toString()
                      : post['author']?.toString() ?? '',
                  username: post['author']?.toString(),
                  size: compactAuthor ? 38 : 40,
                  circular: true,
                  showShadow: false,
                  fetchProfileImage: !widget.api.isDemo,
                ),
              ),
            ),
          ),
          SizedBox(width: compactAuthor ? 8 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PostPlaceLink(
                  api: widget.api,
                  post: post,
                  onOpenPost: (id) => _openOriginalPost({'id': id}),
                ),
                TopicLinks(post: post, onOpen: _openDiscovery),
                if (post['communityName'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      'Cộng đồng · ${post['communityName']}',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.sovo.text2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (post['repostKind'] == 'quick')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        AppIcon(
                          LucideIcons.repeat2,
                          size: SocoTokens.iconSm,
                          color: context.sovo.text2,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Đã đăng lại',
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: context.sovo.text2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FeedPostAuthorLine(
                            stacked: compactAuthor,
                            name:
                                post['authorDisplayName']
                                        ?.toString()
                                        .isNotEmpty ==
                                    true
                                ? post['authorDisplayName'].toString()
                                : post['author']?.toString() ?? '',
                            time: _feedRelativeTime(
                              post['createdAt'],
                            ).replaceFirst(' trước', ''),
                            visibility: post['visibility']?.toString(),
                            onAuthorTap: () =>
                                _openVisitor(post['author']?.toString() ?? ''),
                            onTimeTap: () => _openPostDetail(post),
                          ),
                          PublicPostLocationLink(post: post),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-options-${post['id']}'),
                      tooltip: tr(context, 'feed.postOptions'),
                      icon: AppIcon(
                        LucideIcons.ellipsis,
                        color: context.sovo.text2,
                        size: SocoTokens.iconMd,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: Size.square(
                          compactAuthor
                              ? SocoTokens.touch
                              : SocoTokens.controlMd,
                        ),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _showPostOptions(post),
                    ),
                  ],
                ),
                if (postContentWithoutLocation(post).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: EdgeInsets.zero,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(
                        (post['background']?.toString().isNotEmpty ?? false)
                            ? 20
                            : 0,
                      ),
                      decoration: _backgroundDecoration(
                        post['background']?.toString() ?? '',
                      ),
                      child: TranslatedPostText(
                        key: ValueKey('feed-translation-${post['id']}'),
                        text: postContentWithoutLocation(post),
                        api: widget.api,
                        cache: _postTranslationCache,
                        target:
                            ref
                                .watch(preferencesProvider)
                                .value
                                ?.targetLanguage ??
                            '',
                        onOpen: () => _openPostDetail(post),
                        colored:
                            post['background']?.toString().isNotEmpty ?? false,
                      ),
                    ),
                  ),
                ],
                if (media.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  FeedPostMedia(
                    items: media,
                    post: post,
                    onLike:
                        _pendingReactions.contains((post['id'] as num).toInt())
                        ? null
                        : () {
                            final current = _latestReactionPost(post);
                            return _like(
                              current,
                              emoji: togglePostReactionEmoji(current),
                            );
                          },
                    onAction: (action) async {
                      final current = _latestReactionPost(post);
                      switch (action) {
                        case 'comment':
                          await _openPostDetail(current);
                        case 'repost':
                          await _sharePost(current);
                        case 'share':
                          await _postAction(current, 'share');
                      }
                    },
                  ),
                ],
                if (original != null) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: EdgeInsets.zero,
                    child: InkWell(
                      key: ValueKey('feed-original-post-${post['id']}'),
                      onTap: () => _openOriginalPost(original),
                      borderRadius: BorderRadius.circular(13),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          border: Border.all(color: context.sovo.line),
                          borderRadius: BorderRadius.circular(13),
                          color: context.sovo.surface2,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              original['authorDisplayName']
                                          ?.toString()
                                          .isNotEmpty ==
                                      true
                                  ? original['authorDisplayName'].toString()
                                  : original['author']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              original['content']?.toString() ?? '',
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (objects(
                              original['attachments'],
                            ).isNotEmpty) ...[
                              const SizedBox(height: 7),
                              FeedPostMedia(
                                items: objects(original['attachments']),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 1,
                  children: [
                    if (post['repostKind'] != 'quick') ...[
                      GestureDetector(
                        onLongPress:
                            _pendingReactions.contains(
                              (post['id'] as num).toInt(),
                            )
                            ? null
                            : () async {
                                final emoji =
                                    await showModalBottomSheet<String>(
                                      context: context,
                                      builder: (ctx) => SafeArea(
                                        child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Wrap(
                                            alignment: WrapAlignment.center,
                                            children: [
                                              for (final emoji in [
                                                '👍',
                                                '❤️',
                                                '😂',
                                                '😮',
                                                '😢',
                                                '😡',
                                              ])
                                                TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(ctx, emoji),
                                                  child: Text(
                                                    emoji,
                                                    style: const TextStyle(
                                                      fontSize: 28,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                if (mounted && emoji != null) {
                                  await _like(post, emoji: emoji);
                                }
                              },
                        child: Tooltip(
                          message: tr(
                            context,
                            liked ? 'feed.unlike' : 'feed.like',
                          ),
                          child: TextButton.icon(
                            key: ValueKey('feed-post-like-${post['id']}'),
                            onPressed:
                                _pendingReactions.contains(
                                  (post['id'] as num).toInt(),
                                )
                                ? null
                                : () => _like(
                                    post,
                                    emoji:
                                        post['myReaction']
                                                ?.toString()
                                                .isNotEmpty ==
                                            true
                                        ? post['myReaction'].toString()
                                        : (liked ? '👍' : '❤️'),
                                  ),
                            style: engagementStyle,
                            icon: AppIcon(
                              LucideIcons.heart,
                              selected: liked || post['myReaction'] != null,
                              color: liked || post['myReaction'] != null
                                  ? context.sovo.like
                                  : context.sovo.text2,
                            ),
                            label: Text(likes > 0 ? _compactCount(likes) : ''),
                          ),
                        ),
                      ),
                      Tooltip(
                        message: tr(context, 'feed.comment'),
                        child: TextButton.icon(
                          key: ValueKey('feed-post-comment-${post['id']}'),
                          onPressed: () => _openPostDetail(post),
                          style: engagementStyle,
                          icon: const AppIcon(LucideIcons.messageCircle),
                          label: Text(
                            commentCount > 0 ? _compactCount(commentCount) : '',
                          ),
                        ),
                      ),
                    ],
                    Tooltip(
                      message: tr(context, 'feed.repost'),
                      child: TextButton.icon(
                        key: ValueKey('feed-post-share-${post['id']}'),
                        onPressed: () => _sharePost(post),
                        style: engagementStyle,
                        icon: const AppIcon(LucideIcons.repeat2),
                        label: Text(
                          ((post['repostCount'] as num?)?.toInt() ?? 0) > 0
                              ? _compactCount(
                                  (post['repostCount'] as num).toInt(),
                                )
                              : '',
                        ),
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-send-${post['id']}'),
                      tooltip: tr(context, 'feed.share'),
                      onPressed: () => _postAction(post, 'share'),
                      icon: AppIcon(LucideIcons.send, color: context.sovo.text2),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(
                          SocoTokens.touch,
                          SocoTokens.touch,
                        ),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    IconButton(
                      key: ValueKey('feed-post-save-${post['id']}'),
                      tooltip: tr(
                        context,
                        post['saved'] == true
                            ? 'feed.unsavePost'
                            : 'feed.savePost',
                      ),
                      onPressed: () => _postAction(post, 'save'),
                      icon: AppIcon(
                        LucideIcons.bookmark,
                        selected: post['saved'] == true,
                        color: context.sovo.text2,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(
                          SocoTokens.touch,
                          SocoTokens.touch,
                        ),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  BoxDecoration? _backgroundDecoration(String name) {
    const gradients = <String, List<Color>>{
      'violet': [Color(0xFF536BE9), Color(0xFFAD52D5)],
      'blue': [Color(0xFF1D70E9), Color(0xFF19BAD1)],
      'sunset': [Color(0xFFEC668F), Color(0xFFFEAE5E)],
      'mint': [Color(0xFF0D9488), Color(0xFF5BAA99)],
      'night': [Color(0xFF121D3D), Color(0xFF49527C)],
    };
    final colors = gradients[name];
    if (colors == null) return null;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      gradient: LinearGradient(colors: colors),
    );
  }

  String _feedRelativeTime(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '';
    final elapsed = DateTime.now().difference(date);
    if (elapsed.inMinutes < 1) return 'Vừa xong';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes} phút trước';
    if (elapsed.inDays < 1) return '${elapsed.inHours} giờ trước';
    if (elapsed.inDays < 7) return '${elapsed.inDays} ngày trước';
    return displayDateTime(value);
  }
}
