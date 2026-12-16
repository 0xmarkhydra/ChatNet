import 'dart:async';
import 'package:flutter/material.dart';
import '../api.dart';
import '../localization.dart';
import '../core/widgets/app_icon.dart';

class PostTopicPicker extends StatefulWidget {
  const PostTopicPicker({
    super.key,
    required this.api,
    required this.selected,
    required this.disabled,
    required this.onChanged,
  });
  final Api api;
  final List<String> selected;
  final bool disabled;
  final ValueChanged<List<String>> onChanged;
  @override
  State<PostTopicPicker> createState() => _PostTopicPickerState();
}

class _PostTopicPickerState extends State<PostTopicPicker> {
  final controller = TextEditingController();
  Timer? timer;
  int revision = 0;
  bool loading = false;
  List<Json> suggestions = [];
  String clean(String text) => text
      .trim()
      .replaceFirst(RegExp(r'^#+\s*'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  String key(String text) => clean(text).toLowerCase();
  bool contains(String name) =>
      widget.selected.any((item) => key(item) == key(name));

  @override
  void initState() {
    super.initState();
  }

  @override
  void didUpdateWidget(covariant PostTopicPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disabled || widget.selected.length >= 5) {
      timer?.cancel();
      revision++;
      loading = false;
      suggestions = [];
    }
  }

  void search() {
    timer?.cancel();
    final current = ++revision;
    if (widget.disabled || widget.selected.length >= 5) return;
    final term = clean(controller.text);
    setState(() {
      loading = true;
      suggestions = [];
    });
    timer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final result = objects(
          await widget.api.request(
            'GET',
            '/api/feed/topics?suggest=1&limit=10&q=${Uri.encodeQueryComponent(term)}',
          ),
        );
        if (!mounted || current != revision) return;
        setState(() => suggestions = result);
      } catch (_) {
        // New topics can still be entered when the suggestion service fails.
      } finally {
        if (mounted && current == revision) setState(() => loading = false);
      }
    });
  }

  void add(String name) {
    final value = clean(name);
    if (widget.disabled ||
        widget.selected.length >= 5 ||
        value.isEmpty ||
        value.runes.length > 80 ||
        contains(value)) {
      return;
    }
    widget.onChanged([...widget.selected, value]);
    controller.clear();
    timer?.cancel();
    revision++;
    setState(() {
      suggestions = [];
      loading = false;
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    revision++;
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final term = clean(controller.text);
    final available = suggestions
        .where((item) => !contains(item['name']?.toString() ?? ''))
        .toList();
    final canCreate =
        term.isNotEmpty &&
        term.runes.length <= 80 &&
        !contains(term) &&
        !available.any(
          (item) => key(item['name']?.toString() ?? '') == key(term),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final name in widget.selected)
              InputChip(
                label: Text('# $name'),
                onDeleted: widget.disabled
                    ? null
                    : () => widget.onChanged(
                        widget.selected
                            .where((item) => key(item) != key(name))
                            .toList(),
                      ),
              ),
          ],
        ),
        if (!widget.disabled && widget.selected.length < 5) ...[
          TextField(
            controller: controller,
            maxLength: 80,
            onTap: search,
            decoration: InputDecoration(
              border: const UnderlineInputBorder(),
              prefixIcon: const AppIcon(LucideIcons.hash),
              hintText: tr(context, 'feed.topicPlaceholder'),
              counterText: '',
            ),
            onChanged: (_) => search(),
            onSubmitted: add,
            textInputAction: TextInputAction.done,
          ),
          if (loading || available.isNotEmpty || canCreate)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (loading)
                    const Center(
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  for (final item in available)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text('# ${item['name']}'),
                        onPressed: () => add(item['name'].toString()),
                      ),
                    ),
                  if (!loading && canCreate)
                    ActionChip(
                      label: Text(
                        tr(
                          context,
                          'feed.topicCreate',
                        ).replaceAll('{name}', term),
                      ),
                      onPressed: () => add(term),
                    ),
                ],
              ),
            ),
        ],
        Text(
          "${tr(context, 'feed.topicSelectionCount').replaceAll('{count}', widget.selected.length.toString())} · ${tr(context, 'feed.topicHint')}",
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
