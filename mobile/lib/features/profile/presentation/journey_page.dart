import 'package:flutter/material.dart';
import 'package:soco/core/theme/sovo_font.dart';

import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/mobile_page_header.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../api.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../public_post_location.dart';
import '../models/travel_badge_level.dart';
import 'journey_data.dart';
import 'journey_visuals.dart';
import 'journey_widgets.dart';
import 'travel_badge_gallery.dart';
import 'trip_cover_art.dart';

part 'journey_page/journey_page_overview.dart';
part 'journey_page/journey_page_dashboard.dart';

const _tabs = [
  ('Overview', LucideIcons.compass),
  ('Map', LucideIcons.map),
  ('Trips', LucideIcons.route),
  ('Collections', LucideIcons.bookmark),
  ('Memories', LucideIcons.images),
  ('Journal', LucideIcons.notebookPen),
  ('Badges', LucideIcons.award),
  ('Year', LucideIcons.calendarDays),
  ('Invitations', LucideIcons.mail),
  ('Card', LucideIcons.bookOpen),
];

class JourneyPage extends StatefulWidget {
  const JourneyPage({
    super.key,
    required this.api,
    required this.section,
    this.tripsSection,
    this.onOpenPost,
    this.onCheckIn,
    this.onOpenTrip,
    this.onCreateTrip,
    this.showInvitations = false,
  });
  final Api api;
  final Widget Function(String) section;
  final Widget Function(int revision, String? coverTripId, String? coverUrl)?
  tripsSection;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onCheckIn;
  final Future<void> Function(BuildContext, Json, Object?)? onOpenTrip;
  final Future<bool> Function(BuildContext)? onCreateTrip;

  /// Starts on the trip invitations instead of the overview.
  final bool showInvitations;
  @override
  State<JourneyPage> createState() => _JourneyPageState();
}

class _JourneyPageState extends State<JourneyPage> {
  /// Part files extend this state; they rebuild through here because
  /// setState is protected.
  void _rebuild(VoidCallback fn) => setState(fn);

  late final data = JourneyData(widget.api);
  final search = TextEditingController();

  final keys = List.generate(_tabs.length, (_) => GlobalKey());
  late int index = widget.showInvitations ? 8 : 0;
  int tripRevision = 0;
  bool loading = false, saving = false, searching = false;
  String query = '';

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final secondary = !primary.contains(index);
    final tripTab = index == 2 && widget.tripsSection != null && query.isEmpty;
    final section = {
      2: 'trips',
      3: 'collections',
      5: 'notes',
      8: 'invitations',
    }[index];
    final narrow = MediaQuery.sizeOf(context).width < 420;
    final actions = <Widget>[
      if (!tripTab && !secondary)
        IconButton(
          key: const ValueKey('journey-header-search'),
          tooltip: t('Search'),
          onPressed: toggleSearch,
          isSelected: searching,
          icon: AppIcon(searching ? LucideIcons.x : LucideIcons.search),
        ),
      if (tripTab)
        Padding(
          padding: EdgeInsetsDirectional.only(end: compact ? 0 : 12),
          child: FilledButton.icon(
            onPressed: () => createTrip(context),
            style: journeyPillButton(context),
            icon: const AppIcon(LucideIcons.plus, size: 17),
            label: Text(t('CreateTripShort')),
          ),
        ),
      if (!tripTab)
        IconButton(
          key: const ValueKey('journey-header-card'),
          tooltip: t('Card'),
          onPressed: () => go(9),
          icon: const AppIcon(LucideIcons.bookOpen),
        ),
      if (!tripTab && widget.onCheckIn != null)
        narrow
            ? IconButton(
                tooltip: t('CheckIn'),
                style: MobilePageHeader.actionStyle(context, primary: true),
                onPressed: widget.onCheckIn,
                icon: const AppIcon(LucideIcons.mapPinPlus),
              )
            : Padding(
                padding: EdgeInsetsDirectional.only(end: compact ? 0 : 12),
                child: FilledButton.icon(
                  onPressed: widget.onCheckIn,
                  style: journeyPillButton(context),
                  icon: const AppIcon(LucideIcons.mapPinPlus, size: 18),
                  label: Text(t('CheckIn')),
                ),
              ),
    ];
    final title = t(secondary ? _tabs[index].$1 : 'Journey');
    final searchField = searching && !tripTab
        ? TextField(
            key: const ValueKey('journey-search-field'),
            controller: search,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            style: TextStyle(fontSize: 15, color: s.text),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: s.surface,
              hintText: t('Search'),
              hintStyle: TextStyle(color: s.text3),
              prefixIcon: AppIcon(LucideIcons.search, color: s.text3),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: s.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: s.line),
              ),
            ),
          )
        : null;
    return Scaffold(
      backgroundColor: s.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: title,
        onBack: secondary ? () => go(0) : null,
        actions: actions,
        bodyHeight: searchField == null
            ? 0
            : SocoTokens.touch + SocoTokens.space2,
        body: searchField,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (!secondary)
              SingleChildScrollView(
                key: const ValueKey('journey-tabs'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: SocoTokens.space4,
                ),
                child: Row(
                  spacing: SocoTokens.space2,
                  children: [
                    for (final i in primary)
                      KeyedSubtree(
                        key: keys[i],
                        child: ChoiceChip(
                          key: ValueKey('journey-tab-$i'),
                          label: Text(t(_tabs[i].$1)),
                          selected: index == i && query.isEmpty,
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          onSelected: (_) => go(i),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: tripTab
                  ? widget.tripsSection!(
                      tripRevision,
                      data.stagesTrip,
                      _tripStagePhoto(data.stages),
                    )
                  : section != null && query.isEmpty
                  ? widget.section(section)
                  : query.isEmpty && index == 0
                  ? overview(context)
                  : dashboard(context),
            ),
          ],
        ),
      ),
    );
  }
}

const primary = [0, 2, 1, 4];

String? _tripStagePhoto(List<Json> stages) => stages
    .expand((stage) => objects(stage['photos']))
    .where((photo) => photo['kind'] == 'image' && photo['url'] is String)
    .map((photo) => (photo['url'] as String).trim())
    .where((url) => url.isNotEmpty)
    .firstOrNull;
