import 'package:flutter/material.dart';
import '../../../api.dart';
import '../../../localization.dart';
import '../data/travel_community_repository.dart';
import 'widgets/hub_day.dart';
import 'widgets/hub_topic.dart';

class TravelCommunityEditor extends StatefulWidget {
  const TravelCommunityEditor({
    super.key,
    required this.repository,
    required this.options,
    required this.kind,
    this.place = '',
    this.topic = '',
  });
  final TravelCommunityRepository repository;
  final HubOptions options;
  final String kind, place, topic;
  @override
  State<TravelCommunityEditor> createState() => _TravelCommunityEditorState();
}

class _TravelCommunityEditorState extends State<TravelCommunityEditor> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(),
      body = TextEditingController(),
      capacity = TextEditingController(text: '4');
  late String place = widget.options.places.any((p) => p['id'] == widget.place)
      ? widget.place
      : '';
  late String topic = widget.options.topics.any((p) => p['key'] == widget.topic)
      ? widget.topic
      : '';
  String trip = '', start = '', end = '';
  bool published = false, busy = false, failed = false;
  String? draftId;
  Json? draft;
  late final int epoch = widget.repository.api.generation;
  bool get current => mounted && epoch == widget.repository.api.generation;
  bool get locked => busy || draft != null;
  bool get dated => widget.kind == 'event' || widget.kind == 'companion';
  bool get group => widget.kind == 'groups';
  @override
  void dispose() {
    title.dispose();
    body.dispose();
    capacity.dispose();
    super.dispose();
  }

  String t(String key) => tr(context, key);
  Widget field(
    TextEditingController controller,
    String label,
    int limit, {
    bool required = true,
    int lines = 1,
    TextInputType? keyboard,
  }) => TextFormField(
    controller: controller,
    enabled: !locked,
    maxLength: limit,
    maxLines: lines,
    keyboardType: keyboard,
    decoration: InputDecoration(labelText: t(label)),
    validator: (v) =>
        required && (v ?? '').trim().isEmpty ? t('discover.hubChoose') : null,
  );
  Widget select(
    String label,
    String value,
    List<Json> items,
    String key,
    String name,
    ValueChanged<String> changed, {
    bool required = true,
    bool disabled = false,
  }) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: t(label)),
    items: [
      DropdownMenuItem(
        value: '',
        child: Text(t(required ? 'discover.hubChoose' : 'discover.hubNoTrip')),
      ),
      for (final row in items)
        DropdownMenuItem(
          value: row[key].toString(),
          child: Text(
            hubTopicName(context, row['key'], row[name]),
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    validator: (v) =>
        required && (v ?? '').isEmpty ? t('discover.hubChoose') : null,
    onChanged: locked || disabled
        ? null
        : (v) => setState(() => changed(v ?? '')),
  );
  Future<void> date(bool first) async {
    final today = DateTime.now();
    final chosen = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(first ? start : end) ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3),
    );
    if (chosen != null && current) {
      setState(() {
        final text = chosen.toIso8601String().substring(0, 10);
        if (first) {
          start = text;
          if (end.compareTo(start) < 0) end = start;
        } else {
          end = text;
        }
      });
    }
  }

  Future<void> save() async {
    if (busy || !current) return;
    if (draft == null) {
      if (!form.currentState!.validate() || place.isEmpty || topic.isEmpty) {
        return;
      }
      final n = int.tryParse(capacity.text) ?? 0;
      if (dated &&
          (start.isEmpty ||
              end.isEmpty ||
              end.compareTo(start) < 0 ||
              n < 1 ||
              n > 30)) {
        setState(() => failed = true);
        return;
      }
      final topicName = widget.options.topics.firstWhere(
        (v) => v['key'] == topic,
      )['name'];
      draftId = hubDraftId();
      draft = group
          ? {
              'name': title.text.trim(),
              'description': body.text.trim(),
              'topic': topicName,
              'placeId': place,
              'visibility': published ? 'public' : 'private',
            }
          : {
              'kind': widget.kind,
              'title': title.text.trim(),
              'body': body.text.trim(),
              'placeId': place,
              'topicKey': topic,
              'startDate': dated ? start : '',
              'endDate': dated ? end : '',
              'capacity': dated ? n : 0,
              'published': published,
              if (trip.isNotEmpty) 'tripId': trip,
            };
    }
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final result = group
          ? await widget.repository.createGroup(draft!)
          : await widget.repository.create(draftId!, draft!);
      if (mounted && current) Navigator.pop(context, object(result));
    } catch (_) {
      if (current) setState(() => failed = true);
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Future<void> abandon(bool close) async {
    if (busy) return;
    if (draft != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(t('discover.hubAbandon')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('common.cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('common.confirm')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || !current) return;
    }
    if (close) {
      setState(() {
        draft = null;
        draftId = null;
      });
      Navigator.pop(context);
    } else {
      setState(() {
        draft = null;
        draftId = null;
        failed = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && draft == null,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !busy) abandon(true);
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          t(group ? 'discover.hubGroupCreate' : 'discover.hubCreate'),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field(
                  title,
                  group ? 'discover.hubGroupName' : 'discover.hubTitle',
                  group ? 60 : 120,
                ),
                field(
                  body,
                  'discover.hubBody',
                  group ? 500 : 2000,
                  required: !group,
                  lines: 4,
                ),
                select(
                  'discover.places',
                  place,
                  widget.options.places,
                  'id',
                  'name',
                  (v) => place = v,
                ),
                const SizedBox(height: 12),
                select(
                  'feed.topicDestination',
                  topic,
                  widget.options.topics,
                  'key',
                  'name',
                  (v) => topic = v,
                ),
                if (widget.kind == 'companion') ...[
                  const SizedBox(height: 12),
                  select(
                    'discover.hubTrip',
                    trip,
                    widget.options.trips,
                    'id',
                    'title',
                    (v) {
                      trip = v;
                      if (v.isNotEmpty) {
                        final row = widget.options.trips.firstWhere(
                          (r) => r['id'] == v,
                        );
                        start = row['startDate'].toString();
                        end = row['endDate'].toString();
                      }
                    },
                    required: false,
                  ),
                ],
                if (dated) ...[
                  OutlinedButton(
                    onPressed: locked || trip.isNotEmpty
                        ? null
                        : () => date(true),
                    child: Text(
                      '${t('discover.hubFrom')}: ${hubDay(context, start)}',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: locked || trip.isNotEmpty
                        ? null
                        : () => date(false),
                    child: Text(
                      '${t('discover.hubTo')}: ${hubDay(context, end)}',
                    ),
                  ),
                  field(
                    capacity,
                    'discover.hubCapacity',
                    2,
                    keyboard: TextInputType.number,
                  ),
                ],
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('discover.hubPublish')),
                  value: published,
                  onChanged: locked
                      ? null
                      : (v) => setState(() => published = v == true),
                ),
                Text(t('discover.hubPrivacy')),
                if (failed) ...[
                  const SizedBox(height: 8),
                  Text(
                    t(
                      draft == null
                          ? 'discover.placeFailure'
                          : group
                          ? 'discover.hubGroupRetry'
                          : 'discover.hubRetryDraft',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: busy ? null : save,
                  child: Text(
                    t(
                      draft != null
                          ? 'common.retry'
                          : group
                          ? 'discover.hubGroupCreate'
                          : 'discover.hubCreate',
                    ),
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                if (draft != null && failed)
                  OutlinedButton(
                    onPressed: () => abandon(false),
                    child: Text(t('discover.hubEditDraft')),
                  ),
                TextButton(
                  onPressed: busy ? null : () => abandon(true),
                  child: Text(t('common.cancel')),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
