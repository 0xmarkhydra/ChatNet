import 'package:flutter/material.dart';

import 'package:soco/localization.dart';

enum VoiceRecorderFailure {
  permission,
  unsupported,
  interrupted,
  recording,
  playback,
}

/// Presentation only: building these controls never requests microphone access.
class SocoVoiceRecorderControls extends StatelessWidget {
  const SocoVoiceRecorderControls({
    super.key,
    required this.recording,
    required this.busy,
    required this.playing,
    required this.hasRecording,
    required this.seconds,
    required this.failure,
    required this.statusIcon,
    required this.startIcon,
    required this.stopIcon,
    required this.onStart,
    required this.onStop,
    required this.onPreview,
    required this.onAttach,
    required this.onRetake,
    required this.onCancel,
  });

  final bool recording;
  final bool busy;
  final bool playing;
  final bool hasRecording;
  final int seconds;
  final VoiceRecorderFailure? failure;
  final Widget statusIcon;
  final Widget startIcon;
  final Widget stopIcon;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onPreview;
  final VoidCallback onAttach;
  final VoidCallback onRetake;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    String label(String key) => tr(context, 'chat.voiceRecord.$key');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label('title'),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            statusIcon,
            Text(
              '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
            ),
            Text(label('consent')),
            if (failure case final error?)
              Text(
                label(error.name),
                style: const TextStyle(color: Colors.red),
              ),
            if (recording)
              FilledButton.icon(
                onPressed: busy ? null : onStop,
                icon: stopIcon,
                label: Text(label('stop')),
              )
            else if (!hasRecording)
              FilledButton.icon(
                onPressed: busy ? null : onStart,
                icon: startIcon,
                label: Text(label('start')),
              )
            else ...[
              OutlinedButton(
                onPressed: onPreview,
                child: Text(label(playing ? 'stopPreview' : 'preview')),
              ),
              FilledButton(
                onPressed: busy ? null : onAttach,
                child: Text(label('attach')),
              ),
              TextButton(
                onPressed: busy ? null : onRetake,
                child: Text(label('retake')),
              ),
            ],
            TextButton(
              onPressed: recording || busy ? null : onCancel,
              child: Text(label('cancel')),
            ),
          ],
        ),
      ),
    );
  }
}
