import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/widgets/app_icon.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/sky_scene.dart';
import 'feed_story_viewer.dart';
import 'theme.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';

class ProfileExtras extends StatefulWidget {
  const ProfileExtras({
    super.key,
    required this.api,
    required this.username,
    required this.refreshRequest,
    this.noteOnly = false,
    this.highlightsOnly = false,
    this.onScene = false,
    this.onCreateStory,
  });
  final Api api;
  final String username;
  final int refreshRequest;
  final bool noteOnly;
  final bool highlightsOnly;

  /// Shows the note as a glass label on the profile scene.
  final bool onScene;
  final VoidCallback? onCreateStory;
  @override
  State<ProfileExtras> createState() => _ProfileExtrasState();
}

class _ProfileExtrasState extends State<ProfileExtras> {
  List<Json> highlights = [];
  List<Json> activeStories = [];
  Json? note;
  bool loading = true, noteBusy = false, highlightBusy = false;
  String noteError = '', highlightError = '';
  int revision = 0;
  Timer? expiration;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant ProfileExtras oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.username != widget.username ||
        oldWidget.refreshRequest != widget.refreshRequest) {
      if (oldWidget.username != widget.username) {
        note = null;
        highlights = [];
        activeStories = [];
      }
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    expiration?.cancel();
    super.dispose();
  }

  void _setNote(Json? value) {
    expiration?.cancel();
    final expiry = DateTime.tryParse(value?['expiresAt']?.toString() ?? '');
    note = expiry != null && expiry.isAfter(DateTime.now()) ? value : null;
    if (note != null && expiry != null) {
      expiration = Timer(expiry.difference(DateTime.now()), () {
        if (mounted) setState(() => note = null);
      });
    }
  }

  Future<void> _load() async {
    final request = ++revision;
    setState(() {
      loading = true;
      noteError = '';
      highlightError = '';
    });
    await Future.wait([
      if (!widget.highlightsOnly)
        () async {
          try {
            final result = object(
              await widget.api.request('GET', '/api/profile/note'),
            );
            if (mounted && request == revision) {
              setState(
                () => _setNote(
                  result['note'] is Map ? object(result['note']) : null,
                ),
              );
            }
          } catch (_) {
            if (mounted && request == revision) {
              setState(() => noteError = 'Không tải được ghi chú.');
            }
          }
        }(),
      if (!widget.noteOnly)
        () async {
          try {
            final results = await Future.wait([
              widget.api.request(
                'GET',
                '/api/stories/highlights?username=${Uri.encodeQueryComponent(widget.username)}',
              ),
              widget.api
                  .request('GET', '/api/stories')
                  .catchError((_) => <dynamic>[]),
            ]);
            final data = objects(results[0]);
            final allStories = objects(results[1]);
            final myUsername = widget.username.trim().toLowerCase();
            final myDisplay = (widget.api.user['displayName']?.toString() ?? '')
                .trim()
                .toLowerCase();
            final ownActive = allStories.where((story) {
              if (story['id'] is! num) return false;
              final author = (story['author']?.toString() ?? '')
                  .trim()
                  .toLowerCase();
              return author == myUsername ||
                  (myDisplay.isNotEmpty && author == myDisplay);
            }).toList();
            if (mounted && request == revision) {
              setState(() {
                highlights = data.where((story) => story['id'] is num).toList();
                activeStories = ownActive;
              });
            }
          } catch (_) {
            if (mounted && request == revision) {
              setState(() => highlightError = 'Không tải được Tin nổi bật.');
            }
          }
        }(),
    ]);
    if (mounted && request == revision) setState(() => loading = false);
  }

  void _error(Object error) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _editNote() async {
    if (noteBusy || loading) return;
    if (noteError.isNotEmpty) {
      await _load();
      return;
    }
    final old = note;
    final data = await showDialog<Json>(
      context: context,
      builder: (_) => _NoteDialog(note: old),
    );
    if (!mounted || data == null || noteBusy) return;
    setState(() => noteBusy = true);
    revision++;
    try {
      final deleting = data['delete'] == true;
      final result = object(
        await widget.api.request(
          deleting ? 'DELETE' : 'POST',
          '/api/profile/note',
          deleting ? {'version': old?['version']} : data,
        ),
      );
      if (mounted) {
        setState(
          () => _setNote(result['note'] is Map ? object(result['note']) : null),
        );
      }
    } catch (error) {
      _error(error);
    } finally {
      if (mounted) {
        setState(() => noteBusy = false);
        unawaited(_load());
      }
    }
  }

  Future<void> _remove(Json story) async {
    if (highlightBusy || loading) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gỡ Tin nổi bật?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Gỡ'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => highlightBusy = true);
    try {
      await widget.api.request(
        'DELETE',
        "/api/stories/${story['id']}/highlight",
      );
    } catch (error) {
      _error(error);
    } finally {
      if (mounted) {
        setState(() => highlightBusy = false);
        await _load();
      }
    }
  }

  Future<void> _view(int index, {bool highlightMode = true}) async {
    final items = List<Json>.of(highlightMode ? highlights : activeStories);
    if (items.isEmpty) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: items,
        initialIndex: index,
        highlightMode: highlightMode,
        onSeen: (_) {},
        onDelete: (_) {},
        onProfile: (_) {},
      ),
    );
  }

  /// Messenger-style thought bubble: soft rounded bubble with two trailing dots.
  Widget _noteButton() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bubbleColor = dark
        ? SocoDarkColors.surfaceSoft
        : const Color(0xFFEAF0FB);
    final borderColor = dark ? SocoDarkColors.line : const Color(0xFFDCE5F4);
    final text = noteError.isNotEmpty
        ? 'Tải lại ghi chú'
        : note?['content']?.toString() ?? 'Chia sẻ suy nghĩ...';
    if (widget.onScene) {
      return InkWell(
        key: const ValueKey('profile-note'),
        borderRadius: BorderRadius.circular(SocoTokens.touch / 2),
        onTap: loading || noteBusy ? null : _editNote,
        child: SizedBox(
          height: SocoTokens.touch,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            child: GlassPill(text, icon: LucideIcons.messageCircle),
          ),
        ),
      );
    }
    final empty = note == null || noteError.isNotEmpty;
    Widget dot(double d) => Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        color: bubbleColor,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 1),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          key: const ValueKey('profile-note'),
          color: bubbleColor,
          elevation: dark ? 0 : 2,
          shadowColor: const Color(0x220F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: loading || noteBusy ? null : _editNote,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.25,
                  fontWeight: empty ? FontWeight.w500 : FontWeight.w600,
                  color: dark
                      ? (empty ? SocoDarkColors.muted : SocoDarkColors.ink)
                      : (empty ? socoMuted : socoNavy),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 18, top: 2),
          child: Row(children: [dot(8), const SizedBox(width: 3), dot(5)]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.noteOnly) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.onScene ? 320 : 210),
        child: _noteButton(),
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? SocoDarkColors.ink : socoNavy;
    final muted = dark ? SocoDarkColors.muted : socoMuted;
    final cardSurface = dark ? SocoDarkColors.surface : socoSoftBlue;
    final borderColor = dark ? SocoDarkColors.line : socoLine;

    Widget storyPreviewMedia(Json story) {
      final media = story['attachment'] is Map
          ? object(story['attachment'])
          : <String, dynamic>{};
      if (media['kind'] == 'image' &&
          (media['url']?.toString().isNotEmpty ?? false)) {
        return FeedAttachmentImage(
          attachment: media,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              Icon(Icons.broken_image_outlined, color: muted),
        );
      }
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1D4ED8), Color(0xFF6D28D9)],
          ),
        ),
        padding: const EdgeInsets.all(8),
        alignment: Alignment.center,
        child: Text(
          story['text']?.toString() ?? '▶',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.highlightsOnly) _noteButton(),
          if (!widget.highlightsOnly) const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tin & Tin nổi bật',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              if (activeStories.isNotEmpty)
                TextButton(
                  key: const ValueKey('profile-view-stories'),
                  onPressed: () => _view(0, highlightMode: false),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    'Xem tin (${activeStories.length})',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: dark ? SocoDarkColors.accentText : socoBlue,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (loading) const LinearProgressIndicator(),
          if (highlightError.isNotEmpty)
            Text(highlightError, style: TextStyle(color: muted))
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (activeStories.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 88,
                        child: Column(
                          children: [
                            InkWell(
                              key: const ValueKey('profile-active-story'),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _view(0, highlightMode: false),
                              child: Container(
                                width: 88,
                                height: 116,
                                padding: const EdgeInsets.all(2.5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(15),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFF38BDF8),
                                      Color(0xFF2563EB),
                                      Color(0xFF7C3AED),
                                    ],
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: storyPreviewMedia(activeStories.first),
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Tin 24h',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (widget.onCreateStory != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 88,
                        child: Column(
                          children: [
                            InkWell(
                              key: const ValueKey('profile-add-story-card'),
                              borderRadius: BorderRadius.circular(14),
                              onTap: widget.onCreateStory,
                              child: Container(
                                width: 88,
                                height: 116,
                                decoration: BoxDecoration(
                                  color: cardSurface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    AppIcon(
                                      LucideIcons.plus,
                                      size: 24,
                                      color: dark
                                          ? SocoDarkColors.accentText
                                          : socoBlue,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Thêm tin',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: ink,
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
                  for (var index = 0; index < highlights.length; index++)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 88,
                        child: Column(
                          children: [
                            Stack(
                              children: [
                                InkWell(
                                  key: ValueKey(
                                    "profile-highlight-${highlights[index]['id']}",
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => _view(index),
                                  child: Container(
                                    width: 88,
                                    height: 116,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: cardSurface,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: storyPreviewMedia(highlights[index]),
                                  ),
                                ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: Material(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    shape: const CircleBorder(),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      key: ValueKey(
                                        "profile-highlight-remove-${highlights[index]['id']}",
                                      ),
                                      onTap: loading || highlightBusy
                                          ? null
                                          : () => _remove(highlights[index]),
                                      child: const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              highlights[index]['title']?.toString() ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (!loading && highlights.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 44, left: 4),
                      child: Text(
                        'Chưa có Tin nổi bật.',
                        style: TextStyle(fontSize: 13, color: muted),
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

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({this.note});
  final Json? note;
  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final controller = TextEditingController();
  String visibility = 'friends';
  bool confirmDelete = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.note == null ? 'Chia sẻ suy nghĩ' : 'Ghi chú'),
    content: SingleChildScrollView(
      child: widget.note != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.note!['content']?.toString() ?? ''),
                if (confirmDelete) const Text('Xóa ghi chú này?'),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const ValueKey('profile-note-input'),
                  controller: controller,
                  maxLength: 60,
                  maxLines: 3,
                  onChanged: (_) => setState(() {}),
                ),
                DropdownButton<String>(
                  value: visibility,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'friends', child: Text('Bạn bè')),
                    DropdownMenuItem(value: 'public', child: Text('Công khai')),
                    DropdownMenuItem(
                      value: 'private',
                      child: Text('Chỉ mình tôi'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => visibility = value);
                  },
                ),
                const Text('Ghi chú hiển thị trong 24 giờ.'),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Đóng'),
      ),
      if (widget.note != null)
        FilledButton(
          onPressed: () {
            if (confirmDelete) {
              Navigator.pop(context, {'delete': true});
            } else {
              setState(() => confirmDelete = true);
            }
          },
          child: Text(confirmDelete ? 'Xác nhận xóa' : 'Xóa ghi chú'),
        )
      else
        FilledButton(
          onPressed:
              controller.text.trim().isEmpty ||
                  controller.text.trim().runes.length > 60
              ? null
              : () => Navigator.pop(context, {
                  'content': controller.text.trim(),
                  'visibility': visibility,
                }),
          child: const Text('Đăng'),
        ),
    ],
  );
}
