import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../theme.dart';
import '../../../../state/app_providers.dart';
import '../../../../widgets.dart';

/// Story tray geometry shared by the card and the tray height.
const feedStoryFrameSize = 50.0;
const feedStoryLabelGap = 3.0;
const feedStoryLabelSize = 11.0;
const feedStoryLabelLineHeight = 1.18;

/// One circle in the feed story tray: the create tile or an author's stories.
class FeedStoryCard extends StatelessWidget {
  const FeedStoryCard({
    super.key,
    required this.label,
    required this.onTap,
    required this.author,
    required this.displayName,
    this.create = false,
    this.busy = false,
    this.unseen = false,
    this.demo = false,
    this.attachment,
    this.text,
    this.background,
  });

  final String label, author, displayName;
  final VoidCallback? onTap;
  final bool create, busy, unseen, demo;
  final Json? attachment;
  final String? text, background;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: create ? 54 : feedStoryFrameSize,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (create)
                Container(
                  width: feedStoryFrameSize,
                  height: feedStoryFrameSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: socoSoftBlue,
                    border: Border.all(color: socoBlue.withValues(alpha: .45)),
                  ),
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const AppIcon(
                          LucideIcons.plus,
                          color: socoBlue,
                          size: 24,
                        ),
                )
              else
                SizedBox.square(
                  dimension: feedStoryFrameSize,
                  child: Center(
                    child: UserAvatar(
                      name: displayName,
                      username: author,
                      size: 40,
                      circular: true,
                      storyStatus: unseen
                          ? AvatarStoryStatus.unseen
                          : AvatarStoryStatus.seen,
                      fetchProfileImage: !demo,
                    ),
                  ),
                ),
              const SizedBox(height: feedStoryLabelGap),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: feedStoryLabelSize,
                  height: feedStoryLabelLineHeight,
                  fontWeight: create || unseen
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: create ? socoBlue : const Color(0xFF334155),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
