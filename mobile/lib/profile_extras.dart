import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'feed_story_viewer.dart';
import 'theme.dart';
import 'localization.dart';
import 'core/theme/sovo_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sovo/sovo_empty_state.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';

class ProfileExtras extends StatefulWidget {
  const ProfileExtras({
    super.key,
    required this.api,
    required this.username,
    required this.refreshRequest,
    this.noteOnly = false,
    this.highlightsOnly = false,
    this.onCreateStory,
  });
  final Api api;
  final String username;
  final int refreshRequest;
  final bool noteOnly;
  final bool highlightsOnly;

  /// Opens story creation from the empty highlights state (own profile).
  final VoidCallback? onCreateStory;
  @override
  State<ProfileExtras> createState() => _ProfileExtrasState();
}

class _ProfileExtrasState extends State<ProfileExtras> {
  List<Json> highlights = [];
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
            final data = objects(
              await widget.api.request(
                'GET',
                '/api/stories/highlights?username=${Uri.encodeQueryComponent(widget.username)}',
              ),
            );
            if (mounted && request == revision) {
              setState(
                () => highlights = data
                    .where((story) => story['id'] is num)
                    .toList(),
              );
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

  Future<void> _view(int index) async {
    final items = List<Json>.of(highlights);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: items,
        initialIndex: index,
        highlightMode: true,
        onSeen: (_) {},
        onDelete: (_) {},
        onProfile: (_) {},
      ),
    );
  }

  /// Messenger-style thought bubble: soft rounded bubble with two trailing dots.
  Widget _noteButton() {
    final text = noteError.isNotEmpty
        ? 'Tải lại ghi chú'
        : note?['content']?.toString() ?? 'Chia sẻ suy nghĩ...';
    final empty = note == null || noteError.isNotEmpty;
    Widget dot(double d) => Container(
      width: d,
      height: d,
      decoration: const BoxDecoration(
        color: Color(0xFFEAF0FB),
        shape: BoxShape.circle,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          key: const ValueKey('profile-note'),
          color: const Color(0xFFEAF0FB),
          elevation: 0,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: loading || noteBusy ? null : _editNote,
            // At least one touch target tall; the bubble keeps its width.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: SovoSize.touch),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      fontWeight: empty ? FontWeight.w500 : FontWeight.w600,
                      color: empty ? socoMuted : socoNavy,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 18, top: 2),
          child: Row(children: [dot(9), const SizedBox(width: 3), dot(5)]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.noteOnly) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 210),
        child: _noteButton(),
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
              const Expanded(
                child: Text(
                  'Tin nổi bật',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                key: const ValueKey('profile-reload-highlights'),
                onPressed: loading || highlightBusy || noteBusy ? null : _load,
                icon: const Icon(Icons.refresh),
                tooltip: 'Làm mới',
              ),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          if (highlightError.isNotEmpty)
            SovoErrorState(
              key: const ValueKey('profile-highlights-error'),
              compact: true,
              title: highlightError,
              retryLabel: tr(context, 'common.retry'),
              onRetry: loading ? null : _load,
            )
          else if (!loading && highlights.isEmpty)
            SovoEmptyState(
              key: const ValueKey('profile-highlights-empty'),
              compact: true,
              icon: LucideIcons.sparkles,
              title: tr(context, 'profile.highlightsEmpty'),
              message: widget.onCreateStory == null
                  ? null
                  : tr(context, 'profile.highlightsHint'),
              actionLabel: widget.onCreateStory == null
                  ? null
                  : tr(context, 'profile.highlightsAdd'),
              onAction: widget.onCreateStory,
            )
          else if (highlights.isNotEmpty)
            SizedBox(
              height: 132,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: highlights.length,
                itemBuilder: (_, index) {
                  final story = highlights[index];
                  final media = story['attachment'] is Map
                      ? object(story['attachment'])
                      : <String, dynamic>{};
                  return SizedBox(
                    width: 100,
                    child: Column(
                      children: [
                        Expanded(
                          child: InkWell(
                            key: ValueKey("profile-highlight-${story['id']}"),
                            onTap: () => _view(index),
                            child: Container(
                              width: 90,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: socoSoftBlue,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child:
                                  media['kind'] == 'image' &&
                                      (media['url']?.toString().isNotEmpty ??
                                          false)
                                  ? FeedAttachmentImage(
                                      attachment: media,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                      ),
                                    )
                                  : Center(
                                      child: Text(
                                        story['text']?.toString() ?? '▶',
                                        maxLines: 4,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                story['title']?.toString() ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              onPressed: loading || highlightBusy
                                  ? null
                                  : () => _remove(story),
                              key: ValueKey(
                                "profile-highlight-remove-${story['id']}",
                              ),
                              tooltip: 'Gỡ Tin nổi bật',
                              icon: const Icon(Icons.close, size: 16),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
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
