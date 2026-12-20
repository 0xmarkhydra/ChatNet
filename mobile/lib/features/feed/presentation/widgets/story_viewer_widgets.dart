part of '../../../../feed_story_viewer.dart';

// Reaction, highlight title, viewers and report pieces of the story viewer.
class _StoryReactionButton extends StatefulWidget {
  const _StoryReactionButton({
    super.key,
    required this.emoji,
    required this.selected,
    required this.onPressed,
  });
  final String emoji;
  final bool selected;
  final VoidCallback? onPressed;
  @override
  State<_StoryReactionButton> createState() => _StoryReactionButtonState();
}

class _StoryReactionButtonState extends State<_StoryReactionButton> {
  bool pressed = false;
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : SocoTokens.motionFast;
    final labelKey = switch (widget.emoji) {
      '👍' => 'story.reactionLike',
      '❤️' => 'story.reactionLove',
      '😂' => 'story.reactionLaugh',
      '😮' => 'story.reactionWow',
      '😢' => 'story.reactionSad',
      '😡' => 'story.reactionAngry',
      _ => null,
    };
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      selected: widget.selected,
      label: labelKey == null ? widget.emoji : tr(context, labelKey),
      enabled: widget.onPressed != null,
      onTap: widget.onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onPressed == null
            ? null
            : (_) => setState(() => pressed = true),
        onTapCancel: () => setState(() => pressed = false),
        onTapUp: (_) => setState(() => pressed = false),
        onTap: widget.onPressed,
        child: SizedBox(
          height: 48,
          child: Center(
            child: AnimatedScale(
              scale: pressed
                  ? .82
                  : widget.selected
                  ? 1.14
                  : 1,
              duration: duration,
              curve: Curves.easeOutBack,
              child: AnimatedContainer(
                duration: duration,
                width: SocoTokens.touch,
                height: SocoTokens.touch,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.selected
                      ? Colors.white24
                      : const Color(0x990b1222),
                ),
                child: Text(widget.emoji, style: const TextStyle(fontSize: 25)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HighlightTitle extends StatefulWidget {
  const _HighlightTitle();
  @override
  State<_HighlightTitle> createState() => _HighlightTitleState();
}

class _HighlightTitleState extends State<_HighlightTitle> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'story.highlightAdd')),
    content: TextField(
      controller: controller,
      maxLength: 80,
      decoration: InputDecoration(
        hintText: tr(context, 'story.highlightTitle'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: () {
          if (controller.text.trim().isNotEmpty) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: Text(tr(context, 'story.highlightSave')),
      ),
    ],
  );
}

class _StoryViews extends StatefulWidget {
  const _StoryViews({required this.api, required this.id});
  final Api api;
  final int id;
  @override
  State<_StoryViews> createState() => _StoryViewsState();
}

class _StoryViewsState extends State<_StoryViews> {
  List<Json> viewers = [];
  int total = 0;
  int? next;
  bool loading = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = object(
        await widget.api.request(
          'GET',
          '/api/stories/${widget.id}/views${append && next != null ? '?after=$next' : ''}',
        ),
      );
      if (!mounted) return;
      final seen = append ? viewers.map((v) => v['id']).toSet() : <Object?>{};
      setState(() {
        viewers = [
          ...(append ? viewers : <Json>[]),
          ...objects(result['viewers']).where((v) => seen.add(v['id'])),
        ];
        total = (result['total'] as num?)?.toInt() ?? viewers.length;
        final cursor = (result['next'] as num?)?.toInt();
        next = cursor == next ? null : cursor;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Không thể tải lượt xem.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .6,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '$total người đã xem',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          for (final viewer in viewers)
            ListTile(
              title: Text(
                viewer['displayName']?.toString() ??
                    viewer['username'].toString(),
              ),
              subtitle: Text('@${viewer['username']}'),
              trailing: Text(viewer['emoji']?.toString() ?? ''),
            ),
          if (loading) const Center(child: CircularProgressIndicator()),
          if (error.isNotEmpty)
            TextButton(
              onPressed: () => _load(append: viewers.isNotEmpty),
              child: Text('$error ${tr(context, 'common.retry')}'),
            ),
          if (next != null && !loading && error.isEmpty)
            TextButton(
              onPressed: () => _load(append: true),
              child: Text(tr(context, 'story.viewersLoadMore')),
            ),
        ],
      ),
    ),
  );
}

class _StoryReportDialog extends StatefulWidget {
  const _StoryReportDialog();
  @override
  State<_StoryReportDialog> createState() => _StoryReportDialogState();
}

class _StoryReportDialogState extends State<_StoryReportDialog> {
  final controller = TextEditingController();
  bool get valid =>
      controller.text.trim().runes.length >= 5 &&
      controller.text.trim().runes.length <= 500;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'story.reportTitle')),
    content: TextField(
      controller: controller,
      minLines: 3,
      maxLines: 5,
      maxLength: 500,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: tr(context, 'story.reportReasonHint'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'common.cancel')),
      ),
      FilledButton(
        onPressed: valid
            ? () => Navigator.pop(context, controller.text.trim())
            : null,
        child: Text(tr(context, 'story.reportSubmit')),
      ),
    ],
  );
}
