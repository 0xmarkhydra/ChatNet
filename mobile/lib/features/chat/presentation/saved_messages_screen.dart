import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../data/chat_local_state.dart';
import '../../../localization.dart';
import '../../../media_viewer.dart';
import '../data/chat_records.dart';
import 'widgets/chat_load_state.dart';

/// Where a saved copy came from.
typedef SavedSource = ({int conversationId, int messageId});

/// Private notes and copies of messages, kept on the server for all devices.
/// Pops with a [SavedSource] when the user opens the original message.
class SavedMessagesScreen extends StatefulWidget {
  const SavedMessagesScreen({super.key, required this.api});

  final Api api;

  @override
  State<SavedMessagesScreen> createState() => _SavedMessagesScreenState();
}

class _SavedMessagesScreenState extends State<SavedMessagesScreen> {
  static const _kinds = ['', 'note', 'file', 'location', 'translation'];

  late final records = ChatRecords(widget.api);
  final input = TextEditingController();
  Object? roomId;
  List<Json> rows = [];
  String kind = '';
  bool loading = true, failed = false, more = false, busy = false;
  int _request = 0;
  ({String text, String id})? _unsent;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      roomId = (await records.savedRoom())['id'];
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
      return;
    }
    try {
      await records.importDeviceNotes();
    } catch (_) {
      // The notes stay on the device; the next visit tries again.
      if (mounted) _say('chatx.importFailed');
    }
    if (mounted) await _load();
  }

  Future<void> _load({bool older = false}) async {
    final request = ++_request;
    try {
      final page = await records.savedMessages(
        roomId!,
        kind: kind,
        before: older ? rows.last['id'] : null,
      );
      if (!mounted || request != _request) return;
      page.sort((a, b) => (b['id'] as num).compareTo(a['id'] as num));
      setState(() {
        rows = [
          if (older) ...rows,
          for (final row in page)
            if (row['deleted'] != true) row,
        ];
        more = page.length == 50;
        loading = false;
        failed = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      if (older) return _say('groupAdmin.loadFailed');
      setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  void _say(String key) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr(context, key))));

  Future<void> _add() async {
    final text = input.text.trim();
    if (text.isEmpty || busy || roomId == null) return;
    // The same id on a retry keeps the server from storing the note twice.
    if (_unsent?.text != text) {
      _unsent = (text: text, id: ChatLocalState.clientId());
    }
    setState(() => busy = true);
    try {
      await records.addNote(roomId!, text, _unsent!.id);
      _unsent = null;
      if (!mounted) return;
      if (input.text.trim() == text) input.clear();
      if (kind.isNotEmpty && kind != 'note') kind = '';
      await _load();
    } catch (_) {
      if (mounted) _say('chatx.saveFailed');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _remove(Json row) async {
    try {
      await records.deleteMessage(row['id']);
      if (mounted) setState(() => rows.remove(row));
    } catch (_) {
      if (mounted) _say('chatx.removeFailed');
    }
  }

  Future<void> _openSource(Json row) async {
    try {
      final source = await records.savedSource(row['id']);
      if (!mounted) return;
      if (source == null) return _say('chatx.sourceGone');
      Navigator.pop<SavedSource>(context, (
        conversationId: (source['conversationId'] as num).toInt(),
        messageId: (source['messageId'] as num).toInt(),
      ));
    } catch (_) {
      if (mounted) _say('groupAdmin.loadFailed');
    }
  }

  Widget _row(Json row) {
    final files = objects(row['attachments']);
    final text = '${row['text'] ?? ''}'.trim();
    final when = DateTime.tryParse('${row['createdAt']}')?.toLocal();
    final saved = '${row['savedKind'] ?? ''}';
    return Padding(
      key: ValueKey('saved-row-${row['id']}'),
      padding: const EdgeInsets.only(bottom: SocoTokens.space2),
      child: SovoCard(
        padding: const EdgeInsets.fromLTRB(
          SocoTokens.space3,
          SocoTokens.space2,
          SocoTokens.space1,
          SocoTokens.space2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (text.isNotEmpty)
                    SelectableText(
                      // A saved position has only a fixed server text.
                      saved == 'location' && row['savedSourceId'] != null
                          ? tr(context, 'chatx.currentLocation')
                          : text,
                      style: TextStyle(color: context.sovo.text),
                    ),
                  for (final file in files)
                    InkWell(
                      onTap: () => openAttachment(context, file),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: SocoTokens.touch,
                        ),
                        child: Row(
                          spacing: SocoTokens.space2,
                          children: [
                            AppIcon(
                              LucideIcons.fileText,
                              size: SocoTokens.iconMd,
                              color: context.sovo.accent,
                            ),
                            Expanded(
                              child: Text(
                                '${file['name'] ?? ''}',
                                style: TextStyle(color: context.sovo.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (_kinds.contains(saved) && saved.isNotEmpty)
                        tr(context, 'chatx.saved.$saved'),
                      if (when != null)
                        '${MaterialLocalizations.of(context).formatShortDate(when)}, ${TimeOfDay.fromDateTime(when).format(context)}',
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      color: context.sovo.text2,
                    ),
                  ),
                ],
              ),
            ),
            if (row['savedSourceId'] != null)
              IconButton(
                key: ValueKey('saved-source-${row['id']}'),
                tooltip: tr(context, 'chatx.openSource'),
                onPressed: () => _openSource(row),
                icon: const AppIcon(LucideIcons.externalLink, size: 20),
              ),
            IconButton(
              tooltip: tr(context, 'chat.removeNote'),
              onPressed: () => _remove(row),
              icon: const AppIcon(LucideIcons.trash2, size: 20),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    key: const ValueKey('saved-messages-screen'),
    backgroundColor: context.sovo.bg,
    appBar: SkyAppBar(
      title: tr(context, 'chat.savedTitle'),
      subtitle: tr(context, 'chatx.savedPrivate'),
    ),
    bottomNavigationBar: roomId == null
        ? null
        : SovoBottomBar(
            child: TextField(
              key: const ValueKey('saved-note-field'),
              controller: input,
              minLines: 1,
              maxLines: 4,
              maxLength: 4000,
              decoration: InputDecoration(
                hintText: tr(context, 'chatx.quickNote'),
                counterText: '',
                suffixIcon: IconButton(
                  key: const ValueKey('saved-add'),
                  tooltip: tr(context, 'chat.saveText'),
                  onPressed: busy ? null : _add,
                  icon: const AppIcon(LucideIcons.plus),
                ),
              ),
            ),
          ),
    body: failed
        ? ChatLoadState(tr(context, 'groupAdmin.loadFailed'), onRetry: _open)
        : Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: SocoTokens.space4,
                  vertical: SocoTokens.space2,
                ),
                child: Row(
                  spacing: SocoTokens.space2,
                  children: [
                    for (final value in _kinds)
                      ChoiceChip(
                        key: ValueKey('saved-kind-$value'),
                        label: Text(
                          tr(
                            context,
                            'chatx.saved.${value.isEmpty ? 'all' : value}',
                          ),
                        ),
                        selected: kind == value,
                        showCheckmark: false,
                        onSelected: roomId == null
                            ? null
                            : (_) {
                                setState(() {
                                  kind = value;
                                  rows = [];
                                  loading = true;
                                });
                                _load();
                              },
                      ),
                  ],
                ),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : rows.isEmpty
                    ? ChatLoadState(tr(context, 'chatx.savedEmpty'))
                    : ListView(
                        padding: const EdgeInsets.all(SocoTokens.space4),
                        children: [
                          for (final row in rows) _row(row),
                          if (more)
                            TextButton(
                              onPressed: () => _load(older: true),
                              child: Text(tr(context, 'chat.find.loadMore')),
                            ),
                        ],
                      ),
              ),
            ],
          ),
  );
}
