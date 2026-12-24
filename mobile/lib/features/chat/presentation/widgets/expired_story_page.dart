import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../../../core/theme/sovo_hues.dart';

/// UP-08 (SOC-005): opening an expired story from an old chat reply or a
/// deep link shows this card. Media never plays and there is no reply or
/// reaction box, because the story is gone.
Future<void> showExpiredStory(BuildContext context, {String? authorName}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ExpiredStoryPage(authorName: authorName),
      ),
    );

class ExpiredStoryPage extends StatelessWidget {
  const ExpiredStoryPage({super.key, this.authorName});

  final String? authorName;

  @override
  Widget build(BuildContext context) {
    final name = authorName?.trim() ?? '';
    final body = name.isEmpty
        ? tr(context, 'story.expired.bodyNoName')
        : tr(context, 'story.expired.body').replaceAll('{name}', name);
    return Scaffold(
      backgroundColor: SovoHues.nightPhoto,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Container(
                key: const ValueKey('expired-story-card'),
                padding: const EdgeInsets.fromLTRB(21, 25, 21, 21),
                decoration: BoxDecoration(
                  color: SovoHues.nightRaised,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: const BoxDecoration(
                          color: SovoHues.blue500,
                          shape: BoxShape.circle,
                        ),
                        child: const AppIcon(
                          LucideIcons.clock,
                          size: 24,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr(context, 'story.expired.title'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: SovoHues.canvas,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      body,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: SovoHues.inkOnNight,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const ValueKey('expired-story-close'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                        backgroundColor: SovoHues.blue600,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: Text(tr(context, 'story.expired.close')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
