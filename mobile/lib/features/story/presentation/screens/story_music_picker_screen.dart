import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../data/story_music_source.dart';
import '../../state/story_audio_controller.dart';

class StoryMusicPickerScreen extends StatefulWidget {
  const StoryMusicPickerScreen({super.key});
  @override
  State<StoryMusicPickerScreen> createState() => _StoryMusicPickerScreenState();
}

class _StoryMusicPickerScreenState extends State<StoryMusicPickerScreen>
    with WidgetsBindingObserver {
  final _source = StoryMusicSource();
  final _query = TextEditingController();
  final _clock = Stopwatch();
  List<StoryMusicTrack> _tracks = [];
  StoryMusicTrack? _selected;
  StoryAudioController? _preview;
  Timer? _debounce, _timer;
  int _revision = 0;
  bool _loading = true, _failed = false, _playing = false;
  double _start = 0, _duration = 15;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _search();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _revision++;
    _debounce?.cancel();
    _timer?.cancel();
    _preview?.dispose();
    _source.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final revision = ++_revision;
    _stop();
    setState(() {
      _loading = true;
      _failed = false;
      _selected = null;
    });
    try {
      final tracks = await _source.search(_query.text);
      if (mounted && revision == _revision) setState(() => _tracks = tracks);
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() {
          _failed = true;
          _tracks = [];
        });
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _clock.stop();
    _preview?.dispose();
    _preview = null;
    if (mounted && _playing) setState(() => _playing = false);
  }

  void _select(StoryMusicTrack track) {
    _stop();
    setState(() {
      _selected = track;
      _start = 0;
      _duration = math.min(15, track.seconds);
    });
  }

  void _play() {
    if (_playing) {
      _stop();
      return;
    }
    final track = _selected;
    if (track == null) return;
    _clock.reset();
    _clock.start();
    final preview = StoryAudioController(
      track.segment(_start, _duration),
      _source,
      () {
        if (!mounted || _preview == null) return;
        if (_preview!.failed || _preview!.ended) _stop();
      },
    );
    _preview = preview;
    setState(() => _playing = true);
    preview.update(playing: true, elapsed: Duration.zero);
    unawaited(preview.prepare());
    _timer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!mounted || _preview != preview) return;
      if (_clock.elapsed >= preview.duration) {
        _stop();
        return;
      }
      preview.update(playing: true, elapsed: _clock.elapsed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'story.music'))),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _query,
                decoration: InputDecoration(
                  prefixIcon: const AppIcon(LucideIcons.search),
                  hintText: tr(context, 'story.searchMusic'),
                ),
                onChanged: (_) {
                  _revision++;
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), _search);
                },
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _failed
                  ? Center(
                      child: TextButton(
                        onPressed: _search,
                        child: Text(tr(context, 'common.retry')),
                      ),
                    )
                  : _tracks.isEmpty
                  ? Center(child: Text(tr(context, 'story.noMusic')))
                  : ListView.builder(
                      itemCount: _tracks.length,
                      itemBuilder: (_, i) {
                        final track = _tracks[i];
                        return ListTile(
                          leading: const AppIcon(LucideIcons.music2),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text('${track.artist} · ${track.license}'),
                          selected: selected?.id == track.id,
                          onTap: () => _select(track),
                        );
                      },
                    ),
            ),
            if (selected != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      selected.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${tr(context, 'story.musicStart')}: ${_start.toStringAsFixed(1)} s',
                    ),
                    Slider(
                      value: _start,
                      max: math.max(
                        0,
                        math.min(86400, selected.seconds) - _duration,
                      ),
                      onChanged: math.min(86400, selected.seconds) > _duration
                          ? (value) {
                              _stop();
                              setState(() => _start = value);
                            }
                          : null,
                    ),
                    Text(
                      '${tr(context, 'story.musicDuration')}: ${_duration.toStringAsFixed(1)} s',
                    ),
                    Slider(
                      value: _duration,
                      min: 5,
                      max: math.min(15, selected.seconds),
                      onChanged: selected.seconds > 5
                          ? (value) {
                              _stop();
                              setState(() {
                                _duration = value;
                                _start = math.min(
                                  _start,
                                  math.min(86400, selected.seconds) - _duration,
                                );
                              });
                            }
                          : null,
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: tr(context, 'story.previewMusic'),
                          onPressed: _play,
                          icon: AppIcon(
                            _playing ? LucideIcons.pause : LucideIcons.play,
                          ),
                        ),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.pop(
                              context,
                              selected.segment(_start, _duration),
                            ),
                            child: Text(tr(context, 'common.save')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
