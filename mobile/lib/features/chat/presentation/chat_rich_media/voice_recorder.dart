part of '../../../../presentation/chat_rich_media.dart';

/// Wrap PCM16 mono at 16 kHz into a portable WAV container.
Uint8List pcmVoiceWav(Uint8List pcm) {
  if (pcm.isEmpty || pcm.length.isOdd || pcm.length > 16000 * 2 * 120) {
    throw ArgumentError('Bản ghi không hợp lệ');
  }
  final bytes = Uint8List(44 + pcm.length);
  final data = ByteData.sublistView(bytes);
  void tag(int offset, String value) =>
      bytes.setRange(offset, offset + value.length, ascii.encode(value));
  tag(0, 'RIFF');
  data.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 16000, Endian.little);
  data.setUint32(28, 32000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, pcm.length, Endian.little);
  bytes.setRange(44, bytes.length, pcm);
  return bytes;
}

Future<Uint8List?> showVoiceRecorder(BuildContext context) =>
    showModalBottomSheet<Uint8List>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: false,
      builder: (_) => const _VoiceRecorder(),
    );

class _VoiceRecorder extends StatefulWidget {
  const _VoiceRecorder();
  @override
  State<_VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<_VoiceRecorder>
    with WidgetsBindingObserver {
  final recorder = AudioRecorder();
  final player = AudioPlayer();
  final bytes = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? subscription;
  StreamSubscription<void>? previewComplete;
  Timer? clock;
  int seconds = 0;
  bool recording = false, busy = false, playing = false;
  Uint8List? wav;
  VoiceRecorderFailure? failure;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    previewComplete = player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => playing = false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && recording) unawaited(_stop());
  }

  Future<void> _start() async {
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      if (!await recorder.hasPermission()) {
        if (mounted) {
          setState(() => failure = VoiceRecorderFailure.permission);
        }
        return;
      }
      if (!mounted) return;
      if (!await recorder.isEncoderSupported(AudioEncoder.pcm16bits)) {
        if (mounted) {
          setState(() => failure = VoiceRecorderFailure.unsupported);
        }
        return;
      }
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      if (!mounted) {
        await recorder.stop();
        return;
      }
      bytes.clear();
      seconds = 0;
      subscription = stream.listen(
        (chunk) {
          if (bytes.length + chunk.length <= 16000 * 2 * 120) {
            bytes.add(chunk);
          } else {
            unawaited(_stop());
          }
        },
        onError: (Object e) {
          if (mounted) {
            setState(() => failure = VoiceRecorderFailure.interrupted);
          }
          unawaited(_stop());
        },
      );
      setState(() {
        recording = true;
        wav = null;
      });
      clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => seconds++);
        if (seconds >= 120) unawaited(_stop());
      });
    } catch (_) {
      if (mounted) {
        setState(() => failure = VoiceRecorderFailure.recording);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _stop() async {
    if (!recording || busy) return;
    setState(() => busy = true);
    clock?.cancel();
    try {
      await recorder.stop();
      await subscription?.cancel();
      subscription = null;
      final pcm = bytes.takeBytes();
      if (mounted) setState(() => wav = pcmVoiceWav(pcm));
    } catch (_) {
      if (mounted) {
        setState(() => failure = VoiceRecorderFailure.recording);
      }
    } finally {
      if (mounted) {
        setState(() {
          recording = false;
          busy = false;
        });
      }
    }
  }

  Future<void> _preview() async {
    try {
      if (playing) {
        await player.stop();
        if (mounted) setState(() => playing = false);
        return;
      }
      final data = wav;
      if (data == null) return;
      await player.play(BytesSource(data, mimeType: 'audio/wav'));
      if (mounted) setState(() => playing = true);
    } catch (_) {
      if (mounted) {
        setState(() => failure = VoiceRecorderFailure.playback);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(previewComplete?.cancel() ?? Future<void>.value());
    clock?.cancel();
    unawaited(subscription?.cancel() ?? Future<void>.value());
    unawaited(recorder.dispose());
    unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !recording && !busy,
    child: SocoVoiceRecorderControls(
      recording: recording,
      busy: busy,
      playing: playing,
      hasRecording: wav != null,
      seconds: seconds,
      failure: failure,
      statusIcon: AppIcon(
        recording ? LucideIcons.mic : LucideIcons.audioLines,
        size: 48,
        color: recording ? Colors.red : context.sovo.accent,
      ),
      startIcon: const AppIcon(LucideIcons.mic),
      stopIcon: const AppIcon(LucideIcons.circleStop),
      onStart: _start,
      onStop: _stop,
      onPreview: _preview,
      onAttach: () => Navigator.pop(context, wav),
      onRetake: () async {
        await player.stop();
        if (mounted) {
          setState(() {
            wav = null;
            playing = false;
            seconds = 0;
          });
        }
      },
      onCancel: () => Navigator.pop(context),
    ),
  );
}
