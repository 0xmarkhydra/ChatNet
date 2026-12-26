import 'package:flutter/material.dart';
import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../data/travel_community_repository.dart';
import 'travel_community_editor.dart';
import 'travel_community_detail.dart';
import 'widgets/community_card.dart';
import 'widgets/companion_card.dart';
import 'widgets/hub_day.dart';
import 'widgets/hub_topic.dart';

const _tabs = {
  'groups': 'discover.hubGroups',
  'question': 'discover.hubQuestions',
  'event': 'discover.hubEvents',
  'companion': 'discover.hubCompanions',
  'locals': 'discover.hubLocals',
};

class TravelCommunityScreen extends StatefulWidget {
  const TravelCommunityScreen({
    super.key,
    required this.api,
    this.onOpenConversation,
    this.onOpenPost,
    this.initialPlace = '',
    this.initialTopic = '',
    this.only = '',
  });
  final Api api;
  final ValueChanged<Json>? onOpenConversation;
  final ValueChanged<int>? onOpenPost;
  final String initialPlace, initialTopic;

  /// 'companion' or 'groups' shows only that list, on its own scene.
  final String only;
  @override
  State<TravelCommunityScreen> createState() => _TravelCommunityScreenState();
}

class _TravelCommunityScreenState extends State<TravelCommunityScreen> {
  late final repository = TravelCommunityRepository(widget.api);
  late final epoch = widget.api.generation;
  bool get current => mounted && epoch == widget.api.generation;
  final search = TextEditingController();
  late String kind = widget.only.isEmpty ? 'question' : widget.only;
  String q = '', from = '', to = '';
  late String place = widget.initialPlace, topic = widget.initialTopic;
  HubOptions? options;
  List<String> groupTopics = const [];
  List<Json> items = [];
  bool mine = false,
      loading = false,
      failed = false,
      more = false,
      mutating = false,
      filtersOpen = false;
  bool? localPreference;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String t(String key) => tr(context, key);
  Future<void> _initialize() async {
    setState(() => loading = true);
    try {
      final data = await repository.options();
      if (!current) return;
      setState(() => options = data);
      await load();
    } catch (_) {
      if (current) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }

  Future<void> load({bool append = false}) async {
    if (!current || append && (loading || !more)) return;
    final token = ++revision;
    final before = append && items.isNotEmpty
        ? (items.last[kind == 'locals' ? 'userId' : 'id'] as num).toInt()
        : 0;
    final activeKind = kind;
    final filter = {
      'place': place,
      'topic': topic,
      'q': q,
      'from': kind == 'question' ? '' : from,
      'to': kind == 'question' ? '' : to,
      'mine': mine ? '1' : '0',
    };
    setState(() {
      loading = true;
      failed = false;
      if (!append) {
        items = [];
        more = false;
      }
      if (kind == 'locals') localPreference = null;
    });
    try {
      final preference = activeKind == 'locals'
          ? await repository.preference()
          : null;
      final page = activeKind == 'locals' && filter['place']!.isEmpty
          ? const HubPage([], false)
          : await repository.page(activeKind, filter, before);
      if (!current || token != revision) return;
      setState(() {
        items = [if (append) ...items, ...page.items];
        more = page.more;
        if (page.topics.isNotEmpty) groupTopics = page.topics;
        localPreference = preference;
      });
    } catch (_) {
      if (current && token == revision) setState(() => failed = true);
    } finally {
      if (current && token == revision) setState(() => loading = false);
    }
  }

  Future<void> action(
    Future<dynamic> Function() call, {
    bool refresh = true,
  }) async {
    if (mutating || !current) return;
    setState(() => mutating = true);
    try {
      await call();
      if (current && refresh) await load();
    } catch (_) {
      if (mounted && current) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(t('discover.placeFailure'))));
      }
    } finally {
      if (current) setState(() => mutating = false);
    }
  }

  Future<void> create() async {
    if (options == null || mutating || !current) return;
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => TravelCommunityEditor(
          repository: repository,
          options: options!,
          kind: kind,
          place: place,
          topic: topic,
        ),
      ),
    );
    if (result == null || !mounted || !current) return;
    if (kind == 'groups') {
      if (widget.onOpenConversation != null) {
        openConversation(result);
      } else {
        await load();
      }
      return;
    }
    setState(() {
      mine = true;
      place = '';
      topic = '';
      q = '';
      search.clear();
      from = '';
      to = '';
    });
    await load();
  }

  void openConversation(Json data) {
    if (widget.onOpenConversation == null) return;
    Navigator.pop(context);
    widget.onOpenConversation!(data);
  }

  void openPost(int id) {
    if (widget.onOpenPost == null) return;
    Navigator.pop(context);
    widget.onOpenPost!(id);
  }

  Future<void> date(bool first) async {
    final today = DateTime.now();
    final value = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(first ? from : to) ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3),
    );
    if (value == null || !current) return;
    setState(() {
      final text = value.toIso8601String().substring(0, 10);
      if (first) {
        from = text;
        if (to.isNotEmpty && to.compareTo(from) < 0) to = from;
      } else {
        to = text;
        if (from.isNotEmpty && from.compareTo(to) > 0) from = to;
      }
    });
    await load();
  }

  Widget select(
    String label,
    String value,
    List<Json> data,
    String key,
    ValueChanged<String> changed,
  ) => Padding(
    padding: const EdgeInsets.only(top: SocoTokens.space3),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label:$value'),
      initialValue: data.any((r) => r[key] == value) ? value : '',
      isExpanded: true,
      decoration: InputDecoration(labelText: t(label)),
      items: [
        DropdownMenuItem(value: '', child: Text(t('common.all'))),
        for (final r in data)
          DropdownMenuItem(
            value: r[key].toString(),
            child: Text(
              hubTopicName(context, r['key'], r['name']),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: mutating
          ? null
          : (v) {
              setState(() => changed(v ?? ''));
              load();
            },
    ),
  );
  Future<void> groupJoin(Json row) async {
    final id = (row['id'] as num).toInt();
    await action(() async {
      if (row['membership'] == 'member') {
        final result = await repository.conversation(id);
        if (current) openConversation(result);
        return;
      }
      final result = await repository.joinGroup(id);
      if (result['status'] == 'member' &&
          current &&
          widget.onOpenConversation != null) {
        final c = await repository.conversation(id);
        if (current) openConversation(c);
      }
    });
  }

  Future<void> openOnly(String kind) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => TravelCommunityScreen(
        api: widget.api,
        only: kind,
        initialPlace: place,
        initialTopic: kind == 'groups' ? '' : topic,
        onOpenConversation: widget.onOpenConversation == null
            ? null
            : openConversation,
      ),
    ),
  );

  Future<void> detail(Json row) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => TravelCommunityDetail(
          repository: repository,
          entry: row,
          onOpenConversation: widget.onOpenConversation == null
              ? null
              : (data) {
                  if (current) openConversation(data);
                },
        ),
      ),
    );
    if (current && changed == true) await load();
  }

  Widget card(Json row) {
    if (kind == 'groups') {
      return Padding(
        padding: const EdgeInsets.only(top: SocoTokens.space3),
        child: CommunityCard(
          group: row,
          onOpen: mutating || row['membership'] == 'pending'
              ? null
              : () => groupJoin(row),
        ),
      );
    }
    if (kind == 'locals') {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '@${row['username']}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('${t('discover.hubEvidence')}: ${row['posts']}'),
              Wrap(
                spacing: 8,
                children: [
                  if (widget.onOpenPost != null)
                    TextButton(
                      onPressed: () =>
                          openPost((row['examplePost'] as num).toInt()),
                      child: Text(t('discover.hubViewPost')),
                    ),
                  TextButton(
                    onPressed: mutating
                        ? null
                        : () async {
                            if (await hubConfirm(
                                  context,
                                  'discover.hubBlockConfirm',
                                ) &&
                                current) {
                              await action(
                                () => repository.block(
                                  (row['userId'] as num).toInt(),
                                ),
                              );
                            }
                          },
                    child: Text(t('discover.hubBlock')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    if (kind == 'companion') {
      final id = (row['id'] as num).toInt();
      final joined = row['joined']?.toString() ?? '';
      final open =
          !mutating &&
          row['owner'] != true &&
          row['published'] == true &&
          row['cancelled'] != true;
      return Padding(
        padding: const EdgeInsets.only(top: SocoTokens.space3),
        child: CompanionCard(
          entry: row,
          onDetails: () => detail(row),
          onJoin: open && joined.isEmpty
              ? () => action(() => repository.entryAction('PUT', id, '/join'))
              : null,
          onMessage:
              open && joined == 'accepted' && widget.onOpenConversation != null
              ? () => action(() async {
                  final chat = await repository.chat(
                    row['username'].toString(),
                  );
                  if (current) openConversation(chat);
                }, refresh: false)
              : null,
        ),
      );
    }
    return Card(
      child: ListTile(
        title: Text(row['title'].toString()),
        subtitle: Text(
          '${row['placeName']} · #${hubTopicName(context, row['topicKey'], row['topic'])}\n@${row['username']} · ${t(row['cancelled'] == true
              ? 'discover.hubCancelled'
              : row['published'] == true
              ? 'discover.hubPublic'
              : 'discover.hubPrivate')}\n${row['body']}',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => detail(row),
      ),
    );
  }

  bool get dated => kind == 'event' || kind == 'companion';

  Widget placeFilter() =>
      select('discover.places', place, options!.places, 'id', (v) => place = v);

  List<Widget> searchFilters() => [
    const SizedBox(height: SocoTokens.space3),
    TextField(
      controller: search,
      maxLength: 100,
      decoration: InputDecoration(labelText: t('discover.hubSearch')),
      onSubmitted: (v) {
        setState(() => q = v.trim());
        load();
      },
    ),
    if (dated)
      Wrap(
        spacing: 6,
        children: [
          OutlinedButton(
            onPressed: () => date(true),
            child: Text('${t('discover.hubFrom')}: ${hubDay(context, from)}'),
          ),
          OutlinedButton(
            onPressed: () => date(false),
            child: Text('${t('discover.hubTo')}: ${hubDay(context, to)}'),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                from = '';
                to = '';
              });
              load();
            },
            child: Text(t('common.all')),
          ),
        ],
      ),
    if (dated) const SizedBox(height: SocoTokens.space3),
    OutlinedButton(
      onPressed: () {
        setState(() => q = search.text.trim());
        load();
      },
      child: Text(t('discover.hubApply')),
    ),
    if (kind != 'groups')
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t('discover.hubMine')),
        value: mine,
        onChanged: mutating
            ? null
            : (v) {
                setState(() => mine = v);
                load();
              },
      ),
  ];

  Widget createButton() => FilledButton(
    onPressed: mutating ? null : create,
    child: Text(
      t(kind == 'groups' ? 'discover.hubGroupCreate' : 'discover.hubCreate'),
    ),
  );

  List<Widget> results() => [
    const SizedBox(height: 8),
    if (loading || mutating) const LinearProgressIndicator(),
    if (failed)
      OutlinedButton(
        onPressed: options == null
            ? _initialize
            : () => load(append: items.isNotEmpty),
        child: Text(t('common.retry')),
      ),
    if (!loading &&
        !failed &&
        items.isEmpty &&
        !(kind == 'locals' && place.isEmpty))
      Text(t('discover.hubEmpty')),
    for (final row in items) card(row),
    if (more && !loading && !failed)
      OutlinedButton(
        onPressed: () => load(append: true),
        child: Text(t('discover.hubMore')),
      ),
  ];

  Widget topicChips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
    child: Row(
      spacing: SocoTokens.space2,
      children: [
        for (final (key, name)
            in kind == 'groups'
                ? [
                    ('', t('common.all')),
                    for (final name in groupTopics) (name, name),
                  ]
                : [
                    for (final row in options!.topics)
                      (
                        row['key'].toString(),
                        hubTopicName(context, row['key'], row['name']),
                      ),
                  ])
          ChoiceChip(
            label: Text(name),
            selected: topic == key,
            onSelected: mutating
                ? null
                : (on) {
                    setState(() => topic = on ? key : '');
                    load();
                  },
          ),
      ],
    ),
  );

  Widget onlyOne() {
    final groups = kind == 'groups';
    final places = options?.places.where((row) => row['id'] == place);
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: groups ? SkyScene.feed : SkyScene.companions,
        title: t(groups ? 'discover.hubGroups' : 'discover.hubCompanions'),
        actions: [
          IconButton(
            key: const ValueKey('hub-filters'),
            tooltip: t(groups ? 'common.search' : 'discover.hubFilters'),
            isSelected: filtersOpen,
            onPressed: options == null
                ? null
                : () => setState(() => filtersOpen = !filtersOpen),
            icon: AppIcon(
              filtersOpen
                  ? LucideIcons.x
                  : groups
                  ? LucideIcons.search
                  : LucideIcons.settings2,
            ),
          ),
        ],
        bodyHeight: groups ? 0 : CompanionHeadline.height(context),
        body: groups
            ? null
            : CompanionHeadline(
                place: places == null || places.isEmpty
                    ? ''
                    : places.first['name'].toString(),
                from: from,
                to: to,
              ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: SocoTokens.space2),
          children: [
            if (options != null) topicChips(),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space4,
                vertical: SocoTokens.space3,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (filtersOpen && options != null) ...[
                    placeFilter(),
                    ...searchFilters(),
                    const SizedBox(height: SocoTokens.space3),
                  ],
                  SovoCard(
                    padding: const EdgeInsets.all(SocoTokens.space3),
                    child: Text(t('discover.hubSafety')),
                  ),
                  ...results(),
                  if (options != null) ...[
                    const SizedBox(height: SocoTokens.space3),
                    createButton(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.only.isEmpty ? hub() : onlyOne();

  Widget hub() => Scaffold(
    appBar: AppBar(title: Text(t('discover.hubNav'))),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            t('discover.hubHint'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tab in _tabs.entries)
                ChoiceChip(
                  label: Text(t(tab.value)),
                  selected: kind == tab.key,
                  onSelected: mutating
                      ? null
                      : (_) {
                          if (tab.key == 'companion' || tab.key == 'groups') {
                            openOnly(tab.key);
                            return;
                          }
                          setState(() => kind = tab.key);
                          load();
                        },
                ),
            ],
          ),
          const SizedBox(height: 12),
          SovoCard(
            padding: const EdgeInsets.all(SocoTokens.space3),
            child: Text(t('discover.hubSafety')),
          ),
          if (options != null) ...[
            placeFilter(),
            if (kind == 'question' || kind == 'event')
              select(
                'feed.topicDestination',
                topic,
                options!.topics,
                'key',
                (v) => topic = v,
              ),
            if (kind != 'locals') ...[
              ...searchFilters(),
              createButton(),
            ] else ...[
              Text(t('discover.hubExperienceHint')),
              if (localPreference != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('discover.hubLocalConsent')),
                  value: localPreference!,
                  onChanged: mutating
                      ? null
                      : (v) => action(() => repository.setPreference(v)),
                ),
              if (place.isEmpty) Text(t('discover.hubNoPlace')),
            ],
          ],
          ...results(),
        ],
      ),
    ),
  );
}
