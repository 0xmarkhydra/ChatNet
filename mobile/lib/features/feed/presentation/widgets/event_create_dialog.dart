import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../data/chatnet_repositories.dart';
import '../../../../localization.dart';
import '../../../../models/models.dart';

typedef EventDraft = ({
  String title,
  String location,
  String description,
  DateTime startsAt,
  bool private,
  List<int> inviteeIds,
});

class EventCreateDialog extends StatefulWidget {
  const EventCreateDialog({super.key, required this.api});

  final Api api;

  @override
  State<EventCreateDialog> createState() => _EventCreateDialogState();
}

class _EventCreateDialogState extends State<EventCreateDialog> {
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _description = TextEditingController();
  final _invitees = <int>{};
  Future<List<FriendConnection>>? _friends;
  DateTime? _startsAt;
  bool _private = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _startsAt ?? now.add(const Duration(days: 1)),
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(9999, 12, 31),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startsAt ?? now),
    );
    if (time == null || !mounted) return;
    setState(() {
      _startsAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _error = null;
    });
  }

  void _submit() {
    final title = _title.text.trim();
    final startsAt = _startsAt;
    if (title.isEmpty) {
      setState(() => _error = tr(context, 'events.fieldTitle'));
      return;
    }
    if (startsAt == null || !startsAt.isAfter(DateTime.now())) {
      setState(() => _error = tr(context, 'events.futureRequired'));
      return;
    }
    if (_private && _invitees.isEmpty) {
      setState(() => _error = tr(context, 'events.inviteRequired'));
      return;
    }
    Navigator.pop<EventDraft>(context, (
      title: title,
      location: _location.text.trim(),
      description: _description.text.trim(),
      startsAt: startsAt.toUtc(),
      private: _private,
      inviteeIds: _private ? _invitees.toList() : <int>[],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final startsAt = _startsAt;
    final localizations = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(tr(context, 'events.createTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _title,
              maxLength: 160,
              decoration: InputDecoration(
                labelText: tr(context, 'events.fieldTitle'),
              ),
            ),
            TextField(
              controller: _location,
              decoration: InputDecoration(
                labelText: tr(context, 'events.fieldLocation'),
              ),
            ),
            TextField(
              controller: _description,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: tr(context, 'events.fieldDesc'),
              ),
            ),
            const SizedBox(height: SocoTokens.space3),
            OutlinedButton(
              onPressed: _pickTime,
              child: Text(
                startsAt == null
                    ? tr(context, 'events.chooseDateTime')
                    : '${localizations.formatMediumDate(startsAt)} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(startsAt))}',
              ),
            ),
            const SizedBox(height: SocoTokens.space3),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(tr(context, 'events.visibilityPublic')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(tr(context, 'events.visibilityPrivate')),
                ),
              ],
              selected: {_private},
              onSelectionChanged: (value) => setState(() {
                _private = value.single;
                _error = null;
                if (_private)
                  _friends ??= ContactsRepository(widget.api).friends();
              }),
            ),
            if (_private) ...[
              const SizedBox(height: SocoTokens.space3),
              Text(tr(context, 'events.invitees')),
              FutureBuilder<List<FriendConnection>>(
                future: _friends,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return TextButton(
                      onPressed: () => setState(
                        () =>
                            _friends = ContactsRepository(widget.api).friends(),
                      ),
                      child: Text(tr(context, 'common.retry')),
                    );
                  }
                  final friends = snapshot.data ?? const <FriendConnection>[];
                  if (friends.isEmpty)
                    return Text(tr(context, 'newChat.noFriends'));
                  return SizedBox(
                    width: 320,
                    height: 200,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: friends.length,
                      itemBuilder: (context, index) {
                        final friend = friends[index];
                        final selected = _invitees.contains(friend.id);
                        return CheckboxListTile(
                          dense: true,
                          title: Text(friend.displayName),
                          value: selected,
                          onChanged: !selected && _invitees.length >= 100
                              ? null
                              : (value) => setState(() {
                                  if (value == true) {
                                    _invitees.add(friend.id);
                                  } else {
                                    _invitees.remove(friend.id);
                                  }
                                }),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr(context, 'common.cancel')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(tr(context, 'events.create')),
        ),
      ],
    );
  }
}
