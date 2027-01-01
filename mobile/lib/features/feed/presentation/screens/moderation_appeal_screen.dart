part of '../../../../notification_sheet.dart';

/// Shows the author's decision and accepts one review request before its deadline.
class ModerationAppealScreen extends StatefulWidget {
  const ModerationAppealScreen({
    super.key,
    required this.api,
    required this.decisionId,
  });

  final Api api;
  final int decisionId;

  @override
  State<ModerationAppealScreen> createState() => _ModerationAppealScreenState();
}

class _ModerationAppealScreenState extends State<ModerationAppealScreen> {
  final _reason = TextEditingController();
  late final _generation = widget.api.generation;
  Json? _decision;
  bool _loading = true;
  bool _sending = false;
  bool _failed = false;

  bool get _current => mounted && _generation == widget.api.generation;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final decision = object(
        await widget.api.request(
          'GET',
          '/api/feed/moderation/decisions/${widget.decisionId}',
        ),
      );
      if (decision['id'] != widget.decisionId) {
        throw const ApiError('Decision unavailable');
      }
      if (!_current) return;
      setState(() {
        _decision = decision;
        _loading = false;
      });
    } catch (_) {
      if (!_current) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  DateTime? get _deadline =>
      DateTime.tryParse(_decision?['appealDeadline']?.toString() ?? '');

  bool get _open =>
      _decision != null &&
      _decision!['appealAt'] == null &&
      _decision!['restoredAt'] == null &&
      _deadline != null &&
      DateTime.now().isBefore(_deadline!);

  Future<void> _submit() async {
    final reason = _reason.text.trim();
    if (!_current || !_open || _sending || reason.isEmpty) return;
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      final decision = object(
        await widget.api.request(
          'POST',
          '/api/feed/moderation/decisions/${widget.decisionId}/appeal',
          {'reason': reason},
        ),
      );
      if (decision['id'] != widget.decisionId || decision['appealAt'] == null) {
        throw const ApiError('Appeal unavailable');
      }
      if (!mounted || _generation != widget.api.generation) return;
      FocusScope.of(context).unfocus();
      setState(() {
        _decision = decision;
        _sending = false;
      });
    } catch (_) {
      if (!_current) return;
      // A timed-out submission may have reached the server.
      await _load();
      if (!_current) return;
      setState(() {
        _sending = false;
        _failed = _decision?['appealAt'] == null;
      });
    }
  }

  void _suggest(String text) {
    if (_sending) return;
    final previous = _reason.text.trim();
    final value = previous.isEmpty ? text : '$previous. $text';
    if (value.characters.length > 500) return;
    _reason.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.sovo;
    final decision = _decision;
    final days = _deadline == null
        ? 0
        : (_deadline!.difference(DateTime.now()).inSeconds / 86400).ceil();
    String label(String key) => tr(context, 'notifications.$key');
    final state = decision?['appealState'];
    return Scaffold(
      backgroundColor: colors.bg,
      appBar: SkyAppBar(
        scene: SkyScene.feed,
        title: label('appealTitle'),
        subtitle: label(
          'appealCase',
        ).replaceAll('{id}', '${widget.decisionId}'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : decision == null
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: Text(tr(context, 'common.retry')),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(SocoTokens.space4),
              children: [
                SovoCard(
                  padding: const EdgeInsets.all(SocoTokens.space4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const SovoIconTile(
                            LucideIcons.shieldAlert,
                            color: SovoTileColors.orange,
                          ),
                          const SizedBox(width: SocoTokens.space3),
                          Expanded(
                            child: Text(
                              label(
                                decision['targetType'] == 'post'
                                    ? 'appealPostHidden'
                                    : 'appealRemoved',
                              ),
                              style: TextStyle(
                                color: colors.text,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: SocoTokens.space3),
                      Text(
                        '${decision['reason'] ?? ''}',
                        style: TextStyle(color: colors.text2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: SocoTokens.space4),
                if (_open) ...[
                  SovoSectionTitle(label('appealReason')),
                  Wrap(
                    spacing: SocoTokens.space2,
                    children: [
                      for (final key in ['appealMistake', 'appealLinkRemoved'])
                        ActionChip(
                          label: Text(label(key)),
                          onPressed: () => _suggest(label(key)),
                        ),
                    ],
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  TextField(
                    key: const ValueKey('moderation-appeal-reason'),
                    controller: _reason,
                    minLines: 4,
                    maxLines: 8,
                    maxLength: 500,
                    enabled: !_sending,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(hintText: label('appealHint')),
                  ),
                  Text(
                    label('appealDays').replaceAll('{days}', '$days'),
                    style: TextStyle(color: colors.text2),
                  ),
                ] else
                  Text(
                    label(
                      decision['restoredAt'] != null
                          ? 'appealRestored'
                          : state == 'pending'
                          ? 'appealPending'
                          : state != null
                          ? 'appealReviewed'
                          : 'appealExpired',
                    ),
                    style: TextStyle(color: colors.text2),
                  ),
                if (_failed)
                  Padding(
                    padding: const EdgeInsets.only(top: SocoTokens.space3),
                    child: Text(
                      label('appealFailed'),
                      style: TextStyle(color: colors.danger),
                    ),
                  ),
              ],
            ),
      bottomNavigationBar: !_loading && _open
          ? Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(SocoTokens.space4),
                  child: FilledButton(
                    onPressed: _sending || _reason.text.trim().isEmpty
                        ? null
                        : _submit,
                    child: Text(label('appealSubmit')),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
