import 'package:flutter/material.dart';
import '../../../api.dart';
import '../../../localization.dart';
import '../data/travel_community_repository.dart';
import 'widgets/hub_day.dart';
import 'widgets/hub_topic.dart';

Future<bool> hubConfirm(BuildContext context, String key) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(tr(ctx, key)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, 'common.confirm')),
          ),
        ],
      ),
    ) ==
    true;

class TravelCommunityDetail extends StatefulWidget {
  const TravelCommunityDetail({
    super.key,
    required this.repository,
    required this.entry,
    this.onOpenConversation,
  });
  final TravelCommunityRepository repository;
  final Json entry;
  final ValueChanged<Json>? onOpenConversation;
  @override
  State<TravelCommunityDetail> createState() => _TravelCommunityDetailState();
}

class _TravelCommunityDetailState extends State<TravelCommunityDetail> {
  late Json entry = {...widget.entry};
  late final epoch = widget.repository.api.generation;
  bool get current => mounted && epoch == widget.repository.api.generation;
  int get id => (entry['id'] as num).toInt();
  bool get question => entry['kind'] == 'question';
  bool get owner => entry['owner'] == true;
  bool get active =>
      entry['published'] == true &&
      entry['cancelled'] != true &&
      (entry['endDate'].toString().isEmpty ||
          entry['endDate'].toString().compareTo(
                DateTime.now().toIso8601String().substring(0, 10),
              ) >=
              0);
  final answer = TextEditingController();
  List<Json> rows = [];
  bool busy = false,
      loading = false,
      failed = false,
      more = false,
      changed = false;
  String? draftKey, draftBody;
  String t(String key) => tr(context, key);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    answer.dispose();
    super.dispose();
  }

  Future<void> load({bool append = false}) async {
    if (!current || loading || (!question && !owner)) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final result = question
          ? await widget.repository.answers(
              id,
              append && rows.isNotEmpty ? (rows.last['id'] as num).toInt() : 0,
            )
          : HubPage(await widget.repository.members(id), false);
      if (current) {
        setState(() {
          rows = [if (append) ...rows, ...result.items];
          more = result.more;
        });
      }
    } catch (_) {
      if (current) setState(() => failed = true);
    } finally {
      if (current) setState(() => loading = false);
    }
  }

  Future<void> act(
    Future<dynamic> Function() call, {
    bool close = false,
    VoidCallback? confirmed,
  }) async {
    if (!current || busy) return;
    setState(() => busy = true);
    try {
      await call();
      if (!mounted || !current) return;
      changed = true;
      confirmed?.call();
      if (close) {
        Navigator.pop(context, true);
      } else {
        await load();
      }
    } catch (_) {
      if (mounted && current) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(t('discover.placeFailure'))));
      }
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Future<void> chat(String username) async {
    if (widget.onOpenConversation == null) return;
    await act(() async {
      final c = await widget.repository.chat(username);
      if (mounted && current) {
        Navigator.pop(context, true);
        widget.onOpenConversation!(c);
      }
    });
  }

  Future<void> report(String type, int target) async {
    String input = '';
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'discover.hubReport')),
        content: TextField(
          onChanged: (value) => input = value,
          decoration: InputDecoration(labelText: tr(ctx, 'discover.hubReason')),
          maxLength: 500,
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(ctx, 'common.cancel')),
          ),
          TextButton(
            onPressed: () {
              if (input.trim().length >= 5) Navigator.pop(ctx, input.trim());
            },
            child: Text(tr(ctx, 'discover.hubReport')),
          ),
        ],
      ),
    );
    if (reason != null && current) {
      await act(
        () => widget.repository.report(type, target, reason),
        confirmed: () {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(t('discover.placeSent'))));
        },
      );
    }
  }

  Future<void> block(int user) async {
    if (await hubConfirm(context, 'discover.hubBlockConfirm') && current) {
      await act(() => widget.repository.block(user), close: true);
    }
  }

  Future<void> confirmAction(
    String key,
    Future<dynamic> Function() call, {
    bool close = false,
  }) async {
    if (await hubConfirm(context, key) && current) {
      await act(call, close: close);
    }
  }

  Widget button(String key, VoidCallback call) => OutlinedButton(
    onPressed: busy || loading ? null : call,
    child: Text(t(key)),
  );
  Widget row(Json item) {
    final user = (item['userId'] as num).toInt();
    final isMine = item['mine'] == true;
    final answerId = question ? (item['id'] as num).toInt() : 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '@${item['username']}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (question) ...[
              if (item['helpful'] == true)
                Text(
                  t('discover.hubHelpful'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              Text(item['body'].toString()),
            ] else
              Text(
                t(
                  item['accepted'] == true
                      ? 'discover.hubAccepted'
                      : 'discover.hubPending',
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (question) ...[
                  if (owner && !isMine && active)
                    button(
                      item['helpful'] == true
                          ? 'discover.hubUnhelpful'
                          : 'discover.hubMarkHelpful',
                      () => act(
                        () => widget.repository.entryAction(
                          item['helpful'] == true ? 'DELETE' : 'PUT',
                          id,
                          '/answer/$answerId/helpful',
                        ),
                      ),
                    ),
                  if (isMine)
                    button(
                      'discover.hubDelete',
                      () => confirmAction(
                        'discover.hubCancelConfirm',
                        () => widget.repository.entryAction(
                          'DELETE',
                          id,
                          '/answer/$answerId',
                        ),
                      ),
                    )
                  else
                    button(
                      'discover.hubReport',
                      () => report('travel_reply', answerId),
                    ),
                ] else ...[
                  if (item['accepted'] != true && active)
                    button(
                      'discover.hubAccept',
                      () => act(
                        () => widget.repository.entryAction(
                          'PUT',
                          id,
                          '/members/$user',
                        ),
                      ),
                    ),
                  if (item['accepted'] == true &&
                      active &&
                      widget.onOpenConversation != null)
                    button(
                      'chat.message',
                      () => chat(item['username'].toString()),
                    ),
                  button(
                    'discover.hubRemove',
                    () => confirmAction(
                      'discover.hubCancelConfirm',
                      () => widget.repository.entryAction(
                        'DELETE',
                        id,
                        '/members/$user',
                      ),
                    ),
                  ),
                ],
                if (!isMine) button('discover.hubBlock', () => block(user)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> send() async {
    if (answer.text.trim().isEmpty) return;
    draftKey ??= hubDraftId();
    draftBody ??= answer.text.trim();
    await act(
      () => widget.repository.entryAction('PUT', id, '/answers/$draftKey', {
        'body': draftBody,
      }),
      confirmed: () {
        setState(() {
          answer.clear();
          draftKey = null;
          draftBody = null;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !changed,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !busy) {
        setState(() => changed = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (current) Navigator.pop(context, true);
        });
      }
    },
    child: Scaffold(
      appBar: AppBar(title: Text(entry['title'].toString())),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              entry['title'].toString(),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              '${entry['placeName']} · #${hubTopicName(context, entry['topicKey'], entry['topic'])} · @${entry['username']}',
            ),
            Text(
              t(
                entry['cancelled'] == true
                    ? 'discover.hubCancelled'
                    : entry['published'] == true
                    ? 'discover.hubPublic'
                    : 'discover.hubPrivate',
              ),
            ),
            const SizedBox(height: 8),
            Text(entry['body'].toString()),
            if (!question) ...[
              Text(
                '${hubDay(context, entry['startDate'])} – ${hubDay(context, entry['endDate'])}',
              ),
              Text(
                '${t('discover.hubCapacity')}: ${entry['count']}/${entry['capacity']}',
              ),
              if (entry['joined'] == 'accepted' || entry['joined'] == 'pending')
                Text(
                  t(
                    entry['joined'] == 'accepted'
                        ? 'discover.hubAccepted'
                        : 'discover.hubPending',
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (owner && entry['cancelled'] != true) ...[
                  button(
                    entry['published'] == true
                        ? 'discover.hubHide'
                        : 'discover.hubPublish',
                    () => entry['published'] == true
                        ? confirmAction(
                            'discover.hubRevokeConfirm',
                            () => widget.repository.entryAction(
                              'PATCH',
                              id,
                              '',
                              {'published': false},
                            ),
                            close: true,
                          )
                        : act(
                            () => widget.repository.entryAction(
                              'PATCH',
                              id,
                              '',
                              {'published': true},
                            ),
                            close: true,
                          ),
                  ),
                  button(
                    'discover.hubCancel',
                    () => confirmAction(
                      'discover.hubCancelConfirm',
                      () => widget.repository.entryAction('DELETE', id),
                      close: true,
                    ),
                  ),
                ],
                if (!owner) ...[
                  if (!question &&
                      (active || entry['joined'].toString().isNotEmpty))
                    button(
                      entry['joined'].toString().isNotEmpty
                          ? 'discover.hubLeave'
                          : entry['kind'] == 'event'
                          ? 'discover.hubRegister'
                          : 'discover.hubRequest',
                      () => act(
                        () => widget.repository.entryAction(
                          entry['joined'].toString().isNotEmpty
                              ? 'DELETE'
                              : 'PUT',
                          id,
                          '/join',
                        ),
                        close: true,
                      ),
                    ),
                  if (active &&
                      entry['joined'] == 'accepted' &&
                      widget.onOpenConversation != null)
                    button(
                      'chat.message',
                      () => chat(entry['username'].toString()),
                    ),
                  button(
                    'discover.hubReport',
                    () => report('travel_entry', id),
                  ),
                  button(
                    'discover.hubBlock',
                    () => block((entry['userId'] as num).toInt()),
                  ),
                ],
              ],
            ),
            if (question || owner) ...[
              const Divider(),
              Text(
                t(question ? 'discover.hubAnswers' : 'discover.hubRoster'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (!question) Text(t('discover.hubRosterPrivacy')),
              if (loading || busy) const LinearProgressIndicator(),
              if (failed)
                OutlinedButton(
                  onPressed: () => load(append: false),
                  child: Text(t('common.retry')),
                ),
              if (!loading && !failed && rows.isEmpty)
                Text(t('discover.hubEmpty')),
              for (final item in rows) row(item),
              if (more && !loading && !failed)
                button('discover.hubMore', () => load(append: true)),
              if (question && active) ...[
                TextField(
                  controller: answer,
                  enabled: !busy && draftKey == null,
                  maxLength: 2000,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: t('discover.hubAnswer'),
                  ),
                ),
                FilledButton(
                  onPressed: busy ? null : send,
                  child: Text(
                    t(draftKey == null ? 'discover.hubAnswer' : 'common.retry'),
                  ),
                ),
                if (draftKey != null && !busy) ...[
                  Text(t('discover.hubRetryDraft')),
                  TextButton(
                    onPressed: () async {
                      if (await hubConfirm(context, 'discover.hubAbandon') &&
                          current) {
                        setState(() {
                          draftKey = null;
                          draftBody = null;
                        });
                      }
                    },
                    child: Text(t('discover.hubEditDraft')),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    ),
  );
}
