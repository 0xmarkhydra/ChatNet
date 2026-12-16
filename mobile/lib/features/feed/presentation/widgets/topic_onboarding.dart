import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../localization.dart';

class TopicOnboarding extends StatefulWidget {
  const TopicOnboarding({super.key, required this.api});
  final Api api;

  @override
  State<TopicOnboarding> createState() => _TopicOnboardingState();
}

class _TopicOnboardingState extends State<TopicOnboarding> {
  final selected = <String>{};
  List<Json> choices = [];
  bool busy = false, failed = false;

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

  Future<void> _finish(bool skip) async {
    if (busy) return;
    final api = widget.api;
    final account = api.user['id'];
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await api.request('PUT', '/api/feed/topics/onboarding', {
        'keys': skip ? <String>[] : selected.toList(),
      });
      if (api.user['id'] != account) return;
      if (mounted) setState(() => choices = []);
      if (!skip) api.topicRevision.value++;
    } catch (_) {
      if (mounted && api.user['id'] == account) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (choices.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'feed.interestTitle'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(tr(context, 'feed.interestHint')),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in choices)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(item['name'].toString()),
                      selected:
                          item['preference'] == 'follow' ||
                          selected.contains(item['key']),
                      onSelected:
                          busy ||
                              item['preference'] == 'follow' ||
                              (selected.length >= 12 &&
                                  !selected.contains(item['key']))
                          ? null
                          : (value) => setState(() {
                              if (value) {
                                selected.add(item['key'] as String);
                              } else {
                                selected.remove(item['key']);
                              }
                            }),
                    ),
                  ),
              ],
            ),
          ),
          if (failed) Text(tr(context, 'feed.topicError')),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: busy || selected.isEmpty
                    ? null
                    : () => _finish(false),
                child: Text(tr(context, 'feed.interestSave')),
              ),
              TextButton(
                onPressed: busy ? null : () => _finish(true),
                child: Text(tr(context, 'feed.interestSkip')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
