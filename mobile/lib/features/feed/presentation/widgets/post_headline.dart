import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/utils/post_extras.dart';
import '../../../../localization.dart';
import '../../../../public_post_location.dart';

/// "Name is feeling happy with @a at Place": the author's name, tagged friends
/// and checked-in place stand out; the connecting words stay muted.
class PostHeadline extends StatefulWidget {
  const PostHeadline({
    super.key,
    required this.name,
    required this.extras,
    required this.onAuthorTap,
    required this.onUserTap,
  });

  final String name;
  final PostExtras extras;
  final VoidCallback onAuthorTap;
  final ValueChanged<String> onUserTap;

  static bool applies(PostExtras extras) =>
      extras.feelingId.isNotEmpty ||
      extras.taggedUsernames.isNotEmpty ||
      extras.location.isNotEmpty;

  @override
  State<PostHeadline> createState() => _PostHeadlineState();
}

class _PostHeadlineState extends State<PostHeadline> {
  final _taps = <TapGestureRecognizer>[];

  void _disposeTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _disposeTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeTaps();
    final scheme = Theme.of(context).colorScheme;
    final strong = TextStyle(
      color: scheme.onSurface,
      fontWeight: FontWeight.w700,
    );
    TextSpan link(String text, VoidCallback onTap) {
      final tap = TapGestureRecognizer()..onTap = onTap;
      _taps.add(tap);
      return TextSpan(text: text, style: strong, recognizer: tap);
    }

    List<InlineSpan> fill(String key, String token, List<InlineSpan> value) {
      final parts = tr(context, key).split(token);
      return [
        TextSpan(text: ' ${parts.first}'),
        ...value,
        TextSpan(text: parts.skip(1).join(token)),
      ];
    }

    final extras = widget.extras;
    final feeling = extras.feelingId;
    return Text.rich(
      key: const ValueKey('post-headline'),
      TextSpan(
        style: TextStyle(
          fontSize: SocoTokens.body,
          height: 1.35,
          color: scheme.onSurfaceVariant,
        ),
        children: [
          link(widget.name, widget.onAuthorTap),
          if (feeling.isNotEmpty) ...[
            ...fill('feed.postFeeling', '{feeling}', [
              TextSpan(text: tr(context, 'feed.feeling.$feeling')),
            ]),
            TextSpan(text: ' ${_emoji(feeling)}'),
          ],
          if (extras.taggedUsernames.isNotEmpty)
            ...fill('feed.postWithTags', '{names}', [
              for (final (index, user) in extras.taggedUsernames.indexed) ...[
                if (index > 0) const TextSpan(text: ', '),
                link('@$user', () => widget.onUserTap(user)),
              ],
            ]),
          if (extras.location.isNotEmpty)
            ...fill('feed.postAt', '{place}', [
              link(
                checkInDisplayName(extras.location),
                () => openPostMap(checkInMapQuery(extras.location)),
              ),
            ]),
        ],
      ),
    );
  }

  static String _emoji(String feelingId) => postFeelingLines.entries
      .firstWhere((entry) => entry.value == feelingId)
      .key
      .split(' ')
      .first;
}
