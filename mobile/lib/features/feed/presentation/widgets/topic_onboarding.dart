import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

class TopicOnboarding extends StatefulWidget {
  const TopicOnboarding({super.key, required this.api});
  final Api api;

  @override
  State<TopicOnboarding> createState() => _TopicOnboardingState();
}

class _TopicOnboardingState extends State<TopicOnboarding> {
  List<Json> choices = [];

  @override
  void initState() {
    super.initState();
    if (!widget.api.isDemo) _load();
  }

  Future<void> _load() async {
    final account = widget.api.user['id'];
    try {
      final data = object(
        await widget.api.request('GET', '/api/feed/topics/onboarding'),
      );
      if (!mounted ||
          widget.api.user['id'] != account ||
          data['completed'] == true) {
        return;
      }
      setState(() {
        choices = objects(data['choices'])
            .where(
              (item) => item['key'] is String && item['preference'] != 'mute',
            )
            .toList();
      });
    } catch (_) {
      // The optional prompt must never block the feed.
    }
  }

  Future<void> _open() async {
    final api = widget.api;
    final account = api.user['id'];
    final completed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _InterestDialog(choices: choices, api: api, account: account),
    );
    if (mounted && completed == true && api.user['id'] == account) {
      setState(() => choices = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (choices.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: OutlinedButton.icon(
        key: const ValueKey('feed-interests-open'),
        onPressed: _open,
        icon: const AppIcon(LucideIcons.heart, size: SocoTokens.iconMd),
        label: Text(tr(context, 'feed.interestTitle')),
      ),
    );
  }
}

class _InterestDialog extends StatefulWidget {
  const _InterestDialog({
    required this.api,
    required this.account,
    required this.choices,
  });

  final Api api;
  final Object? account;
  final List<Json> choices;

  @override
  State<_InterestDialog> createState() => _InterestDialogState();
}

class _InterestDialogState extends State<_InterestDialog> {
  final selected = <String>{};
  bool busy = false, failed = false;

  Future<void> _finish(bool skip) async {
    final api = widget.api;
    if (busy || api.user['id'] != widget.account) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await api.request('PUT', '/api/feed/topics/onboarding', {
        'keys': skip ? <String>[] : selected.toList(),
      });
      if (mounted) Navigator.of(context).pop(true);
      if (!skip && api.user['id'] == widget.account) api.topicRevision.value++;
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  Widget _choice(Json item) {
    final key = item['key'] as String;
    final followed = item['preference'] == 'follow';
    final active = selected.contains(key);
    return FilterChip(
      label: Text(item['name'].toString(), overflow: TextOverflow.ellipsis),
      selected: followed || active,
      shape: const StadiumBorder(),
      onSelected: busy || followed || (!active && selected.length >= 12)
          ? null
          : (value) => setState(() {
              if (value) {
                selected.add(key);
              } else {
                selected.remove(key);
              }
            }),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
      title: Row(
        children: [
          Expanded(
            child: Text(
              tr(context, 'feed.interestTitle'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: busy ? null : () => Navigator.pop(context),
            icon: const AppIcon(LucideIcons.x, size: SocoTokens.iconMd),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(context, 'feed.interestHint')),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: widget.choices.map(_choice).toList(),
          ),
        ],
      ),
      actions: [
        if (failed)
          Text(
            tr(context, 'feed.topicError'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        TextButton(
          onPressed: busy ? null : () => _finish(true),
          child: Text(tr(context, 'feed.interestSkip')),
        ),
        FilledButton(
          onPressed: busy || selected.isEmpty ? null : () => _finish(false),
          child: Text(tr(context, 'feed.interestSave')),
        ),
      ],
    ),
  );
}
