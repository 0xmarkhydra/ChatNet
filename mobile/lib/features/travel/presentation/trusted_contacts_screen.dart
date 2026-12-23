import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import '../../../widgets.dart';
import '../data/safety_records.dart';
import '../data/trip_records.dart' show asId;
import 'safety_location_sheet.dart';
import 'travel_widgets.dart';

String _name(Json person) {
  final name = '${person['displayName'] ?? ''}';
  return name.isEmpty ? '${person['username'] ?? ''}' : name;
}

/// Up to three friends who may get the user's safety news and position.
class TrustedContactsScreen extends StatefulWidget {
  const TrustedContactsScreen({super.key, required this.api});

  final Api api;

  @override
  State<TrustedContactsScreen> createState() => _TrustedContactsScreenState();
}

class _TrustedContactsScreenState extends State<TrustedContactsScreen> {
  late final _records = SafetyRecords(widget.api);
  List<Json>? _outgoing;
  List<Json> _incoming = [];
  bool _busy = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final contacts = await _records.contacts();
      if (!mounted) return;
      setState(() {
        _outgoing = contacts.outgoing;
        _incoming = contacts.incoming;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _write(Future<void> Function() write) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await write();
    } catch (_) {
      if (mounted) travelSnack(context, tr(context, 'travelHub.saveFailed'));
    }
    // The other person can change the same rows, so always show their state.
    if (mounted) await _load();
  }

  Future<void> _add() async {
    final taken = {for (final c in _outgoing!) asId(c['contactId'])};
    final choice = await showModalBottomSheet<(int, bool, bool)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.sovo.surface,
      builder: (_) => FractionallySizedBox(
        heightFactor: .8,
        child: _InviteSheet(api: widget.api, taken: taken),
      ),
    );
    if (choice == null || !mounted) return;
    final (id, safety, location) = choice;
    await _write(() => _records.invite(id, safety: safety, location: location));
  }

  Future<void> _remove(Json person, {required bool incoming}) async {
    final yes = await travelConfirm(
      context,
      title: tr(context, incoming ? 'safety.stopWatching' : 'safety.remove'),
      text: fill(
        tr(
          context,
          incoming ? 'safety.stopWatchingConfirm' : 'safety.removeConfirm',
        ),
        {'name': _name(person)},
      ),
      action: tr(context, incoming ? 'safety.stopWatching' : 'safety.remove'),
    );
    if (!yes || !mounted) return;
    await _write(
      () => incoming ? _records.decline(person) : _records.remove(person),
    );
  }

  String _rights(Json person, {required bool accepted}) => [
    if (person[accepted ? 'receiveEmergencyLocation' : 'requestedLocation'] ==
        true)
      tr(context, 'safety.canLocation'),
    if (person[accepted ? 'receiveSafety' : 'requestedSafety'] == true)
      tr(context, 'safety.canSafety'),
  ].join(' · ');

  Widget _avatar(Json person) => UserAvatar(
    name: _name(person),
    username: '${person['username']}',
    size: 42,
    fetchProfileImage: !widget.api.isDemo,
  );

  Widget _removeButton(Json person, {required bool incoming}) => IconButton(
    tooltip: tr(context, incoming ? 'safety.stopWatching' : 'safety.remove'),
    style: IconButton.styleFrom(backgroundColor: Colors.transparent),
    onPressed: _busy ? null : () => _remove(person, incoming: incoming),
    icon: AppIcon(
      LucideIcons.x,
      color: context.sovo.text3,
      size: SocoTokens.iconMd,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final outgoing = _outgoing;
    final invites = _incoming.where((c) => c['status'] != 'accepted');
    final watching = _incoming.where((c) => c['status'] == 'accepted');
    return Scaffold(
      key: const ValueKey('trusted-contacts-screen'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'safety.contacts'),
        subtitle: outgoing == null
            ? ''
            : fill(tr(context, 'safety.count'), {'n': outgoing.length}),
      ),
      bottomNavigationBar:
          outgoing == null || outgoing.length >= maxTrustedContacts
          ? null
          : SovoBottomBar(
              child: FilledButton.icon(
                key: const ValueKey('trusted-add'),
                onPressed: _busy ? null : _add,
                icon: const AppIcon(LucideIcons.plus, size: SocoTokens.iconSm),
                label: Text(tr(context, 'safety.add')),
              ),
            ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(SocoTokens.space4),
                children: [
                  Text(
                    tr(context, 'safety.intro'),
                    style: TextStyle(color: context.sovo.text2),
                  ),
                  if (_failed)
                    TravelNotice(
                      tr(context, 'travelHub.planFailed'),
                      onRetry: _load,
                    ),
                  for (final invite in invites) _invite(invite),
                  if (outgoing != null) ...[
                    SovoSectionTitle(tr(context, 'safety.people')),
                    if (outgoing.isEmpty)
                      TravelNotice(tr(context, 'safety.noContacts'))
                    else
                      SovoCard(
                        child: Column(
                          children: [
                            for (final person in outgoing)
                              SovoRow(
                                key: ValueKey('trusted-${person['contactId']}'),
                                leading: _avatar(person),
                                title: _name(person),
                                subtitle: person['status'] == 'accepted'
                                    ? _rights(person, accepted: true)
                                    : tr(context, 'safety.pending'),
                                trailing: _removeButton(
                                  person,
                                  incoming: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  if (watching.isNotEmpty) ...[
                    SovoSectionTitle(tr(context, 'safety.watching')),
                    SovoCard(
                      child: Column(
                        children: [
                          for (final person in watching)
                            SovoRow(
                              key: ValueKey('watching-${person['ownerId']}'),
                              leading: _avatar(person),
                              title: _name(person),
                              subtitle:
                                  person['receiveEmergencyLocation'] == true
                                  ? tr(context, 'safety.viewLocation')
                                  : _rights(person, accepted: true),
                              onTap: person['receiveEmergencyLocation'] != true
                                  ? null
                                  : () => showTrustedLocation(
                                      context,
                                      widget.api,
                                      ownerId: asId(person['ownerId']),
                                      name: _name(person),
                                    ),
                              trailing: _removeButton(person, incoming: true),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _invite(Json invite) => Padding(
    padding: const EdgeInsets.only(top: SocoTokens.space3),
    child: SovoCard(
      child: Column(
        children: [
          SovoRow(
            leading: _avatar(invite),
            title: fill(tr(context, 'safety.asks'), {'name': _name(invite)}),
            subtitle: _rights(invite, accepted: false),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SocoTokens.space3,
              0,
              SocoTokens.space3,
              SocoTokens.space3,
            ),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: ValueKey('trusted-accept-${invite['ownerId']}'),
                    onPressed: _busy
                        ? null
                        : () => _write(() => _records.accept(invite)),
                    child: Text(tr(context, 'safety.accept')),
                  ),
                ),
                const SizedBox(width: SocoTokens.space2),
                Expanded(
                  child: OutlinedButton(
                    key: ValueKey('trusted-decline-${invite['ownerId']}'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.sovo.accent,
                    ),
                    onPressed: _busy
                        ? null
                        : () => _write(() => _records.decline(invite)),
                    child: Text(tr(context, 'safety.decline')),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Picks a friend and what they may receive.
class _InviteSheet extends StatefulWidget {
  const _InviteSheet({required this.api, required this.taken});

  final Api api;
  final Set<int> taken;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  late Future<List<Json>> _friends = SafetyRecords(widget.api).friends();
  bool _safety = true, _location = true;
  int? _selected;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: FutureBuilder<List<Json>>(
          future: _friends,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final friends = snapshot.data
                ?.where((f) => !widget.taken.contains(asId(f['id'])))
                .toList();
            return ListView(
              padding: const EdgeInsets.all(SocoTokens.space4),
              children: [
                SovoCard(
                  child: Column(
                    children: [
                      SovoRow(
                        title: tr(context, 'safety.canLocation'),
                        onTap: () => setState(() => _location = !_location),
                        trailing: Switch(
                          value: _location,
                          onChanged: (v) => setState(() => _location = v),
                        ),
                      ),
                      SovoRow(
                        title: tr(context, 'safety.canSafety'),
                        onTap: () => setState(() => _safety = !_safety),
                        trailing: Switch(
                          value: _safety,
                          onChanged: (v) => setState(() => _safety = v),
                        ),
                      ),
                    ],
                  ),
                ),
                SovoSectionTitle(tr(context, 'newChat.friends')),
                if (friends == null)
                  TravelNotice(
                    tr(context, 'travelHub.planFailed'),
                    onRetry: () => setState(
                      () => _friends = SafetyRecords(widget.api).friends(),
                    ),
                  )
                else if (friends.isEmpty)
                  TravelNotice(tr(context, 'newChat.noFriends'))
                else
                  SovoCard(
                    child: Column(
                      children: [
                        for (final friend in friends)
                          SovoRow(
                            key: ValueKey('trusted-pick-${friend['id']}'),
                            leading: UserAvatar(
                              name: _name(friend),
                              username: '${friend['username']}',
                              size: 42,
                              fetchProfileImage: !widget.api.isDemo,
                            ),
                            title: _name(friend),
                            onTap: () =>
                                setState(() => _selected = asId(friend['id'])),
                            trailing: SovoCheckMark(
                              selected: _selected == asId(friend['id']),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      SovoBottomBar(
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('trusted-invite'),
            onPressed: _selected == null || !(_safety || _location)
                ? null
                : () =>
                      Navigator.pop(context, (_selected!, _safety, _location)),
            child: Text(tr(context, 'safety.invite')),
          ),
        ),
      ),
    ],
  );
}
