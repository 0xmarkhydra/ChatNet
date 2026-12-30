import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/widgets/app_icon.dart';
import 'core/widgets/sky_scene.dart';
import 'localization.dart';
import 'theme.dart';
import 'widgets.dart';
import 'core/theme/sovo_hues.dart';

Future<void> showCallSurface(
  BuildContext context, {
  required Api api,
  required Json conversation,
  required bool video,
}) {
  if (!api.isDemo) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr(context, 'callUi.unsupported'))));
    return Future<void>.value();
  }
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    useSafeArea: false,
    builder: (context) =>
        _CallSurface(api: api, conversation: conversation, video: video),
  );
}

class _CallSurface extends StatefulWidget {
  const _CallSurface({
    required this.api,
    required this.conversation,
    required this.video,
  });

  final Api api;
  final Json conversation;
  final bool video;

  @override
  State<_CallSurface> createState() => _CallSurfaceState();
}

class _CallSurfaceState extends State<_CallSurface> {
  Timer? connectingTimer;
  Timer? durationTimer;
  int seconds = 0;
  bool connected = false;
  bool micOn = true;
  bool cameraOn = true;
  bool speakerOn = true;
  List<Json> members = const [];

  bool get _group => widget.conversation['type'] == 'group';

  Future<void> _loadMembers() async {
    try {
      final loaded = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${widget.conversation['id']}/members',
        ),
      );
      if (mounted) setState(() => members = loaded);
    } catch (_) {
      // Without the members the call still shows the group portrait.
    }
  }

  @override
  void initState() {
    super.initState();
    cameraOn = widget.video;
    if (_group) unawaited(_loadMembers());
    connectingTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      setState(() => connected = true);
      durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => seconds++);
      });
    });
  }

  @override
  void dispose() {
    connectingTimer?.cancel();
    durationTimer?.cancel();
    super.dispose();
  }

  String get duration {
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => tr(context, 'callUi.$key');
    final name = widget.conversation['name']?.toString() ?? t('conversation');
    final showVideo = widget.video && cameraOn;
    return Dialog.fullscreen(
      backgroundColor: SovoHues.skyDusk,
      child: Stack(
        children: [
          const Positioned.fill(
            child: SkyBackdrop(scene: SkyScene.explore, waveHeight: 0),
          ),
          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: SocoTokens.space3),
                _Pill(icon: LucideIcons.phone, label: t('preview')),
                Expanded(
                  child: _group && members.isNotEmpty
                      ? _GroupStage(
                          members: members,
                          title: name,
                          status: connected ? duration : t('connecting'),
                          fetchProfileImage: !widget.api.isDemo,
                        )
                      : Stack(
                          children: [
                            Center(
                              child: SingleChildScrollView(
                                child: _Portrait(
                                  name: name,
                                  username: widget.conversation['otherUsername']
                                      ?.toString(),
                                  group: _group,
                                  status: connected ? duration : t('calling'),
                                  fetchProfileImage: !widget.api.isDemo,
                                ),
                              ),
                            ),
                            if (showVideo)
                              Positioned(
                                top: SocoTokens.space3,
                                right: SocoTokens.space4,
                                child: _SelfTile(
                                  user: widget.api.user,
                                  label: t('you'),
                                  fetchProfileImage: !widget.api.isDemo,
                                ),
                              ),
                          ],
                        ),
                ),
                Padding(
                  key: const ValueKey('call-control-dock'),
                  padding: const EdgeInsets.fromLTRB(
                    SocoTokens.space3,
                    SocoTokens.space3,
                    SocoTokens.space3,
                    SocoTokens.space5,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CallButton(
                        label: t(micOn ? 'micOff' : 'micOn'),
                        icon: micOn ? LucideIcons.mic : LucideIcons.micOff,
                        active: !micOn,
                        onPressed: () => setState(() => micOn = !micOn),
                      ),
                      if (widget.video)
                        _CallButton(
                          label: t(cameraOn ? 'cameraOff' : 'cameraOn'),
                          icon: cameraOn
                              ? LucideIcons.video
                              : LucideIcons.videoOff,
                          active: !cameraOn,
                          onPressed: () => setState(() => cameraOn = !cameraOn),
                        ),
                      _CallButton(
                        label: t(speakerOn ? 'speakerOff' : 'speakerOn'),
                        icon: speakerOn
                            ? LucideIcons.volume2
                            : LucideIcons.volumeX,
                        active: !speakerOn,
                        onPressed: () => setState(() => speakerOn = !speakerOn),
                      ),
                      _CallButton(
                        key: const ValueKey('call-end'),
                        label: t('end'),
                        icon: LucideIcons.phoneOff,
                        danger: true,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: SkyColors.glassStrong,
      borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          AppIcon(icon!, size: 14, color: SkyColors.ink),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SkyColors.ink,
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Portrait extends StatelessWidget {
  const _Portrait({
    required this.name,
    required this.username,
    required this.group,
    required this.status,
    required this.fetchProfileImage,
  });

  final String name;
  final String? username;
  final bool group;
  final String status;
  final bool fetchProfileImage;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space6),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: SovoHues.whiteA26,
          ),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: SovoHues.whiteA33,
            ),
            child: UserAvatar(
              name: name,
              username: username,
              size: 128,
              group: group,
              circular: true,
              fetchProfileImage: fetchProfileImage,
            ),
          ),
        ),
        const SizedBox(height: SocoTokens.space5),
        Text(
          name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: SkyColors.ink,
            fontSize: SocoTokens.titleXl,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
        Text(
          status,
          style: const TextStyle(
            color: SkyColors.inkSoft,
            fontSize: SocoTokens.subtitle,
          ),
        ),
      ],
    ),
  );
}

class _SelfTile extends StatelessWidget {
  const _SelfTile({
    required this.user,
    required this.label,
    required this.fetchProfileImage,
  });

  final Json user;
  final String label;
  final bool fetchProfileImage;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 128,
    decoration: BoxDecoration(
      color: SkyColors.glassStrong,
      border: Border.all(color: Colors.white, width: 2),
      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        UserAvatar(
          name: user['displayName']?.toString() ?? '',
          username: user['username']?.toString(),
          size: 56,
          circular: true,
          fetchProfileImage: fetchProfileImage,
        ),
        const SizedBox(height: SocoTokens.space2),
        _Pill(label: label),
      ],
    ),
  );
}

/// Two columns of participants.
class _GroupStage extends StatelessWidget {
  const _GroupStage({
    required this.members,
    required this.title,
    required this.status,
    required this.fetchProfileImage,
  });

  final List<Json> members;
  final String title;
  final String status;
  final bool fetchProfileImage;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: SocoTokens.space3),
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: SkyColors.ink,
          fontSize: SocoTokens.page,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(status, style: const TextStyle(color: SkyColors.inkSoft)),
      Expanded(
        child: GridView.builder(
          padding: const EdgeInsets.all(SocoTokens.space4),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: SocoTokens.space2,
            crossAxisSpacing: SocoTokens.space2,
          ),
          itemCount: members.length,
          itemBuilder: (context, index) {
            final member = members[index];
            final name =
                (member['displayName'] ?? member['username'])?.toString() ?? '';
            return Container(
              padding: const EdgeInsets.all(SocoTokens.space2),
              decoration: BoxDecoration(
                color: SkyColors.glassStrong,
                border: Border.all(color: SkyColors.glassLine),
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  UserAvatar(
                    name: name,
                    username: member['username']?.toString(),
                    size: 72,
                    circular: true,
                    fetchProfileImage: fetchProfileImage,
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  _Pill(label: name),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.active = false,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// Something is switched off, so the button stands out in white.
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        IconButton(
          tooltip: label,
          onPressed: onPressed,
          icon: AppIcon(icon),
          style: IconButton.styleFrom(
            fixedSize: const Size.square(56),
            foregroundColor: active ? SovoHues.navy : Colors.white,
            backgroundColor: danger
                ? context.sovo.badge
                : active
                ? Colors.white
                : SovoHues.whiteA40,
            side: danger || active
                ? null
                : const BorderSide(color: SkyColors.glassLine),
            shape: const CircleBorder(),
          ),
        ),
        const SizedBox(height: SocoTokens.space1),
        ExcludeSemantics(
          child: Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SkyColors.ink,
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
