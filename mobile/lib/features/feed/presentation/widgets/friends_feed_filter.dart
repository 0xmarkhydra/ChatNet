import 'package:flutter/material.dart';

/// Switches the timeline between its existing scope and accepted friends.
/// Labels are provided by the caller's localization catalogue.
class FriendsFeedFilter extends StatelessWidget {
  const FriendsFeedFilter({
    super.key,
    required this.friendsOnly,
    required this.allLabel,
    required this.friendsLabel,
    required this.onChanged,
  });

  final bool friendsOnly;
  final String allLabel;
  final String friendsLabel;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      _choice(false, allLabel, const ValueKey('feed-scope-all')),
      _choice(true, friendsLabel, const ValueKey('feed-scope-friends')),
    ],
  );

  Widget _choice(bool scope, String label, Key key) => ChoiceChip(
    key: key,
    label: Text(label),
    selected: friendsOnly == scope,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    onSelected: (selected) {
      if (selected && scope != friendsOnly) onChanged(scope);
    },
  );
}
