import 'package:flutter/material.dart';

import '../../../../widgets.dart';

/// Small portraits of the people whose latest read message is the one above.
class SeenAvatars extends StatelessWidget {
  const SeenAvatars({
    super.key,
    required this.readers,
    required this.label,
    required this.fetchImages,
  });

  final List<({String name, String? username})> readers;
  final String label;
  final bool fetchImages;

  static const _max = 5;

  @override
  Widget build(BuildContext context) {
    final hidden = readers.length - _max;
    return Semantics(
      container: true,
      label: '$label: ${readers.map((reader) => reader.name).join(', ')}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            for (final reader in readers.take(_max))
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: UserAvatar(
                  name: reader.name,
                  username: reader.username,
                  size: 16,
                  circular: true,
                  showShadow: false,
                  fetchProfileImage: fetchImages,
                ),
              ),
            if (hidden > 0)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  '+$hidden',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
