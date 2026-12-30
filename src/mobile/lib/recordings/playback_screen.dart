import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../live_view/sound_player.dart';
import '../theme.dart';
import 'recording_media.dart';
import 'recordings_client.dart';

/// A clock such as `1:05`.
String formatClock(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final hours = total ~/ 3600;
  final minutes = total % 3600 ~/ 60;
  final rest = (total % 60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
  }
  return '$minutes:$rest';
}

/// Plays a recording, or one video or audio [file] in it.
///
/// Frames come from `main_camera.avi` and sound from `microphone.wav` unless
/// [file] names another video or WAV. AVI files play without sound.
class RecordingPlayer extends StatefulWidget {
  const RecordingPlayer({
    super.key,
    required this.client,
    required this.folder,
    this.recording,
    this.file,
    this.title = 'Recording',
    this.pauses,
  });

  /// Pauses playback whenever this notifies.
  final Listenable? pauses;

  final RecordingsClient client;
  final String folder;

  /// The listed recording, used to find media saved on the phone.
  final RecordingFolder? recording;
  final String? file;
  final String title;

  @override
  State<RecordingPlayer> createState() => _RecordingPlayerState();
}

class _RecordingPlayerState extends State<RecordingPlayer> {
  Duration get _tick {
    final fps = _fps;
    final micros = (1000000 / fps).round().clamp(1000, 1000000);
    return Duration(microseconds: micros);
  }

  final _sound = SoundPlayer();
  PlaybackInfo? _info;
  WavPcm? _wav;
  List<Uint8List> _frames = const [];
  Uint8List? _frame;
  String? _error;
  bool _busy = true;
  bool _playing = false;
  bool _muted = false;
  bool _scrubbing = false;
  bool _resume = false;
  bool _controls = true;
  Timer? _hide;
  double _position = 0;
  int _index = -1;
  int _pcmOffset = 0;
  Timer? _timer;

  double get _fps {
    final fps = _info?.fps ?? 20;
    return fps <= 0 ? 20 : fps;
  }

  bool get _hasVideo {
    final info = _info;
    return info != null && info.hasVideo && info.frameCount > 0;
  }

  double get _duration {
    final info = _info;
    if (info == null) return 0;
    final video = _hasVideo ? info.frameCount / _fps : 0.0;
    final wav = _wav;
    var audio = 0.0;
    if (wav != null) {
      final rate = wav.sampleRate * wav.channels * wav.sampleWidth;
      if (rate > 0) audio = wav.pcm.length / rate;
    }
    final longest = math.max(video, audio);
    if (longest > 0) return longest;
    return _hasVideo || wav != null ? info.duration : 0;
  }

  @override
  void initState() {
    super.initState();
    widget.pauses?.addListener(pause);
    _load();
  }

  @override
  void dispose() {
    widget.pauses?.removeListener(pause);
    _timer?.cancel();
    _hide?.cancel();
    _sound.stop();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final client = widget.client;
      final cache = AppCache.instance;
      final recording = widget.recording;
      final file = widget.file;
      final info = await _playbackInfo(client, cache, recording);
      int sizeOf(String? name) {
        for (final item in recording?.files ?? const <RecordingFile>[]) {
          if (item.name == name) return item.size;
        }
        return 0;
      }

      Future<Uint8List> saved(
        String what,
        String? name,
        Future<Uint8List> Function() load,
      ) {
        if (recording == null) return load();
        // A combined video can be rebuilt at the same size.
        final version = info.decoded ? ':${recording.updated}' : '';
        return cache.media(
          client.machine,
          recording.mediaKey('$what:${name ?? ''}$version', sizeOf(name)),
          load,
          keepInMemory: false,
        );
      }

      WavPcm? wav;
      if (info.hasAudio) {
        try {
          wav = parseWav(
            await saved(
              info.decoded ? 'decoded-audio' : 'audio',
              info.mic,
              () => client.playbackAudio(widget.folder, file: file),
            ),
          );
        } on Exception {
          wav = null;
        }
      }
      Uint8List? first;
      var frames = const <Uint8List>[];
      if (info.hasVideo && info.frameCount > 0) {
        final camera = info.camera;
        if (camera != null) {
          try {
            frames = parseAviFrames(
              await saved(
                info.decoded ? 'decoded-video' : 'video',
                camera,
                () => client.playbackFrames(widget.folder, file: file),
              ),
            );
          } on Exception {
            frames = const [];
          }
          if (frames.isEmpty && !info.decoded) {
            try {
              frames = parseAviFrames(
                await saved(
                  'video-file',
                  camera,
                  () => client.fetchFile(widget.folder, camera),
                ),
              );
            } on Exception {
              frames = const [];
            }
          }
        }
        first = frames.isNotEmpty ? frames.first : null;
      }
      if (!mounted) return;
      setState(() {
        _info = info;
        _frames = frames;
        _wav = wav;
        _frame = first;
        _index = first == null ? -1 : 0;
        _busy = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is HttpException
            ? error.message
            : "Couldn't load this recording.";
      });
    }
  }

  Future<PlaybackInfo> _playbackInfo(
    RecordingsClient client,
    AppCache cache,
    RecordingFolder? recording,
  ) async {
    final file = widget.file;
    if (recording == null) return client.playback(widget.folder, file: file);
    final key =
        'playback:${recording.created}:${recording.updated}'
        '${file == null ? '' : ':file:$file'}';
    final known = await cache.read(client.machine, key, PlaybackInfo.fromJson);
    if (known != null) return known.value;
    final info = await client.playback(widget.folder, file: file);
    cache.write(client.machine, key, info.toJson());
    return info;
  }

  void _toggle() {
    if (_playing) {
      pause();
    } else {
      _play();
    }
    _showControls();
  }

  void _showControls() {
    _hide?.cancel();
    if (mounted) setState(() => _controls = true);
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && !_scrubbing) setState(() => _controls = false);
    });
  }

  void _tapPicture() {
    if (!_controls) {
      if (!_playing) _play();
      _showControls();
      return;
    }
    if (_playing) {
      pause();
      _showControls();
      return;
    }
    _play();
    _showControls();
  }

  void _play() {
    if (_info == null || _duration <= 0) return;
    if (_position >= _duration) _seek(0);
    _syncAudio();
    setState(() => _playing = true);
    _timer?.cancel();
    _timer = Timer.periodic(_tick, (_) => _advance());
  }

  /// Stops playback where it is.
  void pause() {
    _timer?.cancel();
    _timer = null;
    _resume = false;
    _sound.stop();
    if (mounted && _playing) setState(() => _playing = false);
  }

  void _advance() {
    if (!_playing || !mounted) return;
    final end = _duration;
    final next = math.min(end, _position + _tick.inMicroseconds / 1000000);
    _seek(next);
    if (next >= end) {
      pause();
      return;
    }
    _feedAudio();
  }

  void _seek(double seconds) {
    setState(() => _position = seconds.clamp(0.0, _duration));
    if (!_hasVideo) return;
    final index = (_position * _fps).floor().clamp(0, _info!.frameCount - 1);
    if (index < _frames.length) {
      _show(index, _frames[index]);
    }
  }

  void _show(int index, Uint8List jpeg) {
    if (index == _index) return;
    final old = _frame;
    if (old != null) MemoryImage(old).evict();
    setState(() {
      _index = index;
      _frame = jpeg;
    });
  }

  void _startScrub(double _) {
    final wasPlaying = _playing;
    pause();
    _resume = wasPlaying;
    setState(() => _scrubbing = true);
    _showControls();
  }

  void _endScrub(double value) {
    _seek(value);
    setState(() => _scrubbing = false);
    if (_resume && _position < _duration) _play();
    _resume = false;
    _showControls();
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    if (_muted) {
      _sound.stop();
    } else {
      _syncAudio();
    }
  }

  int _offsetAt(double seconds) {
    final wav = _wav!;
    final frame = wav.channels * wav.sampleWidth;
    return ((seconds * wav.sampleRate).floor() * frame).clamp(
      0,
      wav.pcm.length,
    );
  }

  void _syncAudio() {
    if (_wav != null) _pcmOffset = _offsetAt(_position);
  }

  void _feedAudio() {
    final wav = _wav;
    if (!_playing || _muted || wav == null || wav.channels <= 0) return;
    final end = _offsetAt(_position + 0.08);
    if (end <= _pcmOffset) return;
    var slice = wav.pcm.sublist(_pcmOffset, end);
    _pcmOffset = end;
    if (wav.channels > 1) {
      slice = _mono(slice, wav.channels, wav.sampleWidth);
    }
    _sound.play(slice, wav.sampleRate);
  }

  Uint8List _mono(Uint8List pcm, int channels, int sampleWidth) {
    if (channels <= 1 || sampleWidth != 2) return pcm;
    final frames = pcm.length ~/ (channels * sampleWidth);
    final out = Uint8List(frames * 2);
    final input = ByteData.sublistView(pcm);
    final output = ByteData.sublistView(out);
    for (var i = 0; i < frames; i++) {
      output.setInt16(
        i * 2,
        input.getInt16(i * channels * 2, Endian.little),
        Endian.little,
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final duration = _duration;
    final ready = !_busy && duration > 0;
    final info = _info;
    final audioOnly = info != null && !_hasVideo && _wav != null;
    final ratio = audioOnly
        ? 3.0
        : info != null && info.width > 0 && info.height > 0
        ? (info.width / info.height).clamp(4 / 3, 16 / 9)
        : 4 / 3;
    return PixelPanel(
      title: widget.title,
      accent: Pixel.gold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            key: const Key('player-picture'),
            behavior: HitTestBehavior.opaque,
            onTap: ready ? _tapPicture : null,
            child: AspectRatio(
              aspectRatio: ratio,
              child: ColoredBox(
                color: Pixel.ink,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _picture(audioOnly),
                    if (!_playing)
                      const Center(
                        child: PixelIcon(
                          Icons.play_arrow,
                          size: 56,
                          color: Pixel.cream,
                        ),
                      ),
                    if (_controls)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: ColoredBox(
                          key: const Key('scrub-overlay'),
                          color: const Color(0x99000000),
                          child: Row(
                            children: [
                              IconButton(
                                key: const Key('play-pause'),
                                tooltip: _playing ? 'Pause' : 'Play',
                                onPressed: ready ? _toggle : null,
                                icon: PixelIcon(
                                  _playing ? Icons.pause : Icons.play_arrow,
                                  color: _playing ? Pixel.orange : Pixel.green,
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: _scrubbing ? 10 : 6,
                                    activeTrackColor: Pixel.red,
                                    inactiveTrackColor: Pixel.ink,
                                    thumbColor: Pixel.red,
                                  ),
                                  child: Slider(
                                    key: const Key('scrub-bar'),
                                    value: duration > 0
                                        ? _position.clamp(0.0, duration)
                                        : 0,
                                    max: duration > 0 ? duration : 1,
                                    semanticFormatterCallback: (value) =>
                                        formatClock(value),
                                    onChangeStart: ready ? _startScrub : null,
                                    onChanged: ready ? _seek : null,
                                    onChangeEnd: ready ? _endScrub : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (_controls)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatClock(_position)} / ${formatClock(duration)}',
                    key: const Key('playback-time'),
                    style: const TextStyle(
                      fontFamily: pixelFont,
                      fontSize: 18,
                      color: Pixel.cream,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('mute'),
                  tooltip: _muted ? 'Unmute' : 'Mute',
                  onPressed: _wav == null ? null : _toggleMute,
                  icon: PixelIcon(
                    _muted || _wav == null ? Icons.volume_off : Icons.volume_up,
                    color: _wav == null
                        ? Pixel.border
                        : _muted
                        ? Pixel.red
                        : Pixel.teal,
                  ),
                ),
              ],
            )
          else
            const SizedBox(key: Key('playback-time'), height: 0),
        ],
      ),
    );
  }

  Widget _picture(bool audioOnly) {
    final frame = _frame;
    if (frame != null) {
      return Image.memory(
        frame,
        key: Key('playback-frame-$_index'),
        gaplessPlayback: true,
        fit: BoxFit.contain,
        semanticLabel: 'Recorded picture from the machine',
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    if (audioOnly) {
      return const Center(
        child: PixelIcon(Icons.music_note, size: 48, color: Pixel.teal),
      );
    }
    final message = _busy
        ? 'Loading recording...'
        : (_error ?? 'This recording has no video or audio to play.');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Pixel.cream),
        ),
      ),
    );
  }
}
