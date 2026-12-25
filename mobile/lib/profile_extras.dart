import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'core/theme/soco_dark_theme.dart';
import 'core/widgets/app_icon.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/sky_scene.dart';
import 'feed_story_viewer.dart';
import 'core/widgets/sovo_card.dart';
import 'localization.dart';
import 'theme.dart';
import 'features/feed/presentation/widgets/feed_attachment_image.dart';
import 'core/theme/sovo_hues.dart';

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
  bool _managing = false;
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
              setState(() => noteError = 'profile.noteReload');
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
              setState(() => highlightError = 'profile.highlightsFailed');
            }
          }
        }(),
    ]);
    if (mounted && request == revision) setState(() => loading = false);
  }

  void _error() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, 'profile.actionFailed'))),
    );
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
    } catch (_) {
      _error();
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
        title: Text(tr(ctx, 'profile.highlightRemove')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, 'profile.remove')),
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
    } catch (_) {
      _error();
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
    final borderColor = dark ? SocoDarkColors.line : SovoHues.coverLine;
    final text = noteError.isNotEmpty
        ? tr(context, noteError)
        : note?['content']?.toString() ?? tr(context, 'profile.noteHint');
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
          shadowColor: SovoHues.slate900A22,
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
                  fontSize: SocoTokens.label,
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
    final sovo = context.sovo;

    Widget storyPreviewMedia(Json story) {
      final media = story['attachment'] is Map
          ? object(story['attachment'])
          : <String, dynamic>{};
      if (media['kind'] == 'image' &&
          (media['url']?.toString().isNotEmpty ?? false)) {
        return FeedAttachmentImage(
          attachment: media,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => ColoredBox(
            color: sovo.surface2,
            child: Center(
              child: AppIcon(LucideIcons.imageOff, color: sovo.text3),
            ),
          ),
        );
      }
      final text = story['text']?.toString() ?? '';
      return Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [SovoHues.blue700, SovoHues.violet700],
          ),
        ),
        padding: const EdgeInsets.all(SocoTokens.space2),
        alignment: Alignment.center,
        child: text.isEmpty
            ? const AppIcon(LucideIcons.play, color: Colors.white)
            : Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: SocoTokens.caption,
                  fontWeight: FontWeight.w600,
                ),
              ),
      );
    }

    Widget circle({
      required Key key,
      required String label,
      required VoidCallback? onTap,
      required Widget child,
      bool ring = false,
      Widget? badge,
    }) => Padding(
      padding: const EdgeInsetsDirectional.only(end: SocoTokens.space3),
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Semantics(
                  button: true,
                  label: label,
                  child: InkWell(
                    key: key,
                    customBorder: const CircleBorder(),
                    onTap: onTap,
                    child: Container(
                      width: 68,
                      height: 68,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ring ? SovoTileColors.violet : sovo.line,
                          width: ring ? 2 : 1,
                        ),
                      ),
                      child: ClipOval(child: SizedBox.expand(child: child)),
                    ),
                  ),
                ),
                ?badge,
              ],
            ),
            const SizedBox(height: SocoTokens.space1),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: SocoTokens.caption,
                fontWeight: FontWeight.w600,
                color: sovo.text,
              ),
            ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.highlightsOnly) _noteButton(),
        if (!widget.highlightsOnly) const Divider(),
        Row(
          children: [
            Expanded(
              child: SovoSectionTitle(tr(context, 'profile.storiesTitle')),
            ),
            if (highlights.isNotEmpty)
              TextButton(
                key: const ValueKey('profile-highlights-manage'),
                onPressed: () => setState(() => _managing = !_managing),
                style: TextButton.styleFrom(foregroundColor: sovo.accent),
                child: Text(
                  tr(context, _managing ? 'profile.done' : 'profile.manage'),
                ),
              ),
          ],
        ),
        if (loading) const LinearProgressIndicator(),
        if (highlightError.isNotEmpty)
          Text(tr(context, highlightError), style: TextStyle(color: sovo.text2))
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.onCreateStory != null)
                  circle(
                    key: const ValueKey('profile-add-story-card'),
                    label: tr(context, 'contacts.addStory'),
                    onTap: widget.onCreateStory,
                    child: ColoredBox(
                      color: sovo.primarySoft,
                      child: Center(
                        child: AppIcon(LucideIcons.plus, color: sovo.accent),
                      ),
                    ),
                  ),
                if (activeStories.isNotEmpty)
                  circle(
                    key: const ValueKey('profile-active-story'),
                    label: tr(context, 'profile.storyToday'),
                    onTap: () => _view(0, highlightMode: false),
                    ring: true,
                    child: storyPreviewMedia(activeStories.first),
                  ),
                for (final (index, story) in highlights.indexed)
                  circle(
                    key: ValueKey("profile-highlight-${story['id']}"),
                    label: story['title']?.toString() ?? '',
                    onTap: () => _view(index),
                    child: storyPreviewMedia(story),
                    badge: !_managing
                        ? null
                        : PositionedDirectional(
                            top: 0,
                            end: 0,
                            child: IconButton(
                              key: ValueKey(
                                "profile-highlight-remove-${story['id']}",
                              ),
                              tooltip: tr(context, 'profile.remove'),
                              onPressed: loading || highlightBusy
                                  ? null
                                  : () => _remove(story),
                              constraints: const BoxConstraints.tightFor(
                                width: SocoTokens.touch,
                                height: SocoTokens.touch,
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                padding: EdgeInsets.zero,
                                alignment: AlignmentDirectional.topEnd,
                              ),
                              icon: Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                  color: SovoHues.nightScrimACC,
                                  shape: BoxShape.circle,
                                ),
                                child: const AppIcon(
                                  LucideIcons.x,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                  ),
                if (!loading && highlights.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(
                      tr(context, 'profile.highlightsEmpty'),
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        color: sovo.text2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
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
    title: Text(
      tr(
        context,
        widget.note == null ? 'profile.noteShare' : 'profile.noteTitle',
      ),
    ),
    content: SingleChildScrollView(
      child: widget.note != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.note!['content']?.toString() ?? ''),
                if (confirmDelete) Text(tr(context, 'profile.noteDeleteAsk')),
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
                  items: [
                    DropdownMenuItem(
                      value: 'friends',
                      child: Text(tr(context, 'feed.visibilityFriends')),
                    ),
                    DropdownMenuItem(
                      value: 'public',
                      child: Text(tr(context, 'feed.visibilityPublic')),
                    ),
                    DropdownMenuItem(
                      value: 'private',
                      child: Text(tr(context, 'feed.visibilityPrivate')),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => visibility = value);
                  },
                ),
                Text(tr(context, 'profile.noteDay')),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.close')),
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
          child: Text(
            tr(
              context,
              confirmDelete
                  ? 'profile.noteDeleteConfirm'
                  : 'profile.noteDelete',
            ),
          ),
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
          child: Text(tr(context, 'feed.publishShort')),
        ),
    ],
  );
}
