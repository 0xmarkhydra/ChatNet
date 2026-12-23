import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A conversation row in the phone inbox. The stories strip above the inbox
/// can show the same name, so a plain text finder may hit a story instead.
Finder inboxRoom(String name) => find
    .descendant(
      of: find.byKey(const ValueKey('mobile-avatar-rail')),
      matching: find.text(name),
    )
    .first;
