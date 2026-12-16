import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chat_mentions.dart';
import 'feed_post_links.dart';
import 'localization.dart';

/// Native Flutter equivalent of React's MessageMentionText.
/// Keeps mentions and links inline, selectable by touch, and accessible.
class ChatMentionText extends StatelessWidget {
  const ChatMentionText({
    super.key,
    required this.text,
    required this.members,
    required this.style,
    this.onMemberTap,
    this.onOpenPost,
  });

  final String text;
  final List<MentionCandidate> members;
  final TextStyle style;
  final ValueChanged<MentionCandidate>? onMemberTap;
  final ValueChanged<int>? onOpenPost;

  static final _urlPattern = RegExp(
    r'''(?:https?://|www\.)[^\s<>"']+|(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d{2,5})?(?:[/?#][^\s<>"']*)?''',
    caseSensitive: false,
  );
  static final _trailingPunctuation = RegExp(r'[),.!?;:\]}]+$');
  static final _urlPrefix = RegExp(r'^https?://', caseSensitive: false);
  static final _linkBoundary = RegExp(r'[\w@./-]');

  List<InlineSpan> _plainOrLinks(BuildContext context, String raw) {
    final children = <InlineSpan>[];
    var index = 0;
    for (final match in _urlPattern.allMatches(raw)) {
      if (match.start > 0 && _linkBoundary.hasMatch(raw[match.start - 1])) {
        continue;
      }
      if (match.start > index) {
        children.add(TextSpan(text: raw.substring(index, match.start)));
      }
      final matched = match.group(0)!;
      final url = matched.replaceFirst(_trailingPunctuation, '');
      if (url.isEmpty) {
        children.add(TextSpan(text: matched));
        index = match.end;
        continue;
      }
      children.add(
        _inlineAction(
          text: url,
          hint: '${tr(context, 'chat.openLink')} $url',
          onTap: () async {
            final uri = Uri.tryParse(
              _urlPrefix.hasMatch(url) ? url : 'https://$url',
            );
            if (uri == null ||
                !(uri.scheme == 'http' || uri.scheme == 'https')) {
              return;
            }
            final post = feedPostLinkFromUri(uri);
            if (post != null &&
                post.commentId == null &&
                !post.media &&
                onOpenPost != null) {
              onOpenPost!(post.postId);
              return;
            }
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          },
          underline: true,
        ),
      );
      if (url.length < matched.length) {
        children.add(TextSpan(text: matched.substring(url.length)));
      }
      index = match.end;
    }
    if (index < raw.length) {
      children.add(TextSpan(text: raw.substring(index)));
    }
    return children;
  }

  InlineSpan _inlineAction({
    required String text,
    required String hint,
    required VoidCallback onTap,
    bool underline = false,
  }) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Semantics(
        button: true,
        label: hint,
        child: GestureDetector(
          onTap: onTap,
          child: Text(
            text,
            style: style.copyWith(
              fontWeight: FontWeight.w700,
              color: style.color == Colors.white
                  ? Colors.white
                  : const Color(0xFF3164E8),
              decoration: underline
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: style.color == Colors.white
                  ? Colors.white
                  : const Color(0xFF3164E8),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final children = <InlineSpan>[];
    for (final part in splitMessageMentions(text, members)) {
      if (part.isMention) {
        final candidate = members.cast<MentionCandidate?>().firstWhere(
          (member) =>
              member?.username.toLowerCase() == part.username?.toLowerCase(),
          orElse: () => null,
        );
        if (part.all || candidate == null || onMemberTap == null) {
          children.add(
            TextSpan(
              text: part.text,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          );
        } else {
          children.add(
            _inlineAction(
              text: part.text,
              hint: '${tr(context, 'chat.viewProfile')} @${candidate.username}',
              onTap: () => onMemberTap!(candidate),
            ),
          );
        }
      } else {
        children.addAll(_plainOrLinks(context, part.text));
      }
    }
    return Text.rich(TextSpan(children: children), style: style);
  }
}
