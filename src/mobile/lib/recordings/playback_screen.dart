import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../live_view/sound_player.dart';
import '../theme.dart';
import 'recording_media.dart';
import 'recordings_client.dart';

/// Plays one recording folder: camera frames, plus mic audio when it is there.
///
/// Playback uses MJPEG frames from `camera.avi` and PCM from `mic.wav`.
/// Speaker and screen tracks are not recorded on this ticket.
class PlaybackScreen extends StatefulWidget {
  const PlaybackScreen({
    super.key,
    required this.client,
    required this.folder,
    this.recording,
  });

  final RecordingsClient client;
  final String folder;

  /// The listed recording, used to find media saved on the phone.
  final RecordingFolder? recording;

  @override
  State<PlaybackScreen> createState() => _PlaybackScreenState();
}

class _PlaybackScreenState extends State<PlaybackScreen> {
  final _sound = SoundPlayer();
  PlaybackInfo? _info;
  WavPcm? _wav;
  List<Uint8List> _frames = const [];
  Uint8List? _frame;
  String? _error;
  bool _busy = true;
  bool _playing = false;
  int _index = 0;
  int _pcmOffset = 0;
  Timer? _frameTimer;
  Timer? _audioTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _stopTimers();
    _sound.stop();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final client = widget.client;
      final cache = AppCache.instance;
      final recording = widget.recording;
      final info = await _playbackInfo(client, cache, recording);
      int sizeOf(String? name) {
        for (final file in recording?.files ?? const <RecordingFile>[]) {
          if (file.name == name) return file.size;
        }
        return 0;
      }

      Future<Uint8List> saved(
        String what,
        String? name,
        Future<Uint8List> Function() load,
      ) {
        if (recording == null) return load();
        return cache.media(
          client.machine,
          recording.mediaKey(what, sizeOf(name)),
          load,
          keepInMemory: false,
        );
      }

      WavPcm? wav;
      if (info.hasAudio) {
        try {
          wav = parseWav(
            await saved(
              'mic',
              info.mic,
              () => client.playbackAudio(widget.folder),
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
                'camera',
                camera,
                () => client.fetchFile(widget.folder, camera),
              ),
            );
          } on Exception {
            frames = const [];
          }
        }
        first = frames.isNotEmpty
            ? frames.first
            : await client.playbackFrame(widget.folder, 0);
      }
      if (!mounted) return;
      setState(() {
        _info = info;
        _frames = frames;
        _wav = wav;
        _frame = first;
        _busy = false;
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  Future<PlaybackInfo> _playbackInfo(
    RecordingsClient client,
    AppCache cache,
    RecordingFolder? recording,
  ) async {
    if (recording == null) return client.playback(widget.folder);
    final key = 'playback:${recording.created}:${recording.updated}';
    final known = await cache.read(client.machine, key, PlaybackInfo.fromJson);
    if (known != null) return known.value;
    final info = await client.playback(widget.folder);
    cache.write(client.machine, key, info.toJson());
    return info;
  }

  void _toggle() {
    if (_playing) {
      _pause();
    } else {
      _play();
    }
  }

  void _play() {
    final info = _info;
    if (info == null) return;
    if (_index >= info.frameCount && info.frameCount > 0) {
      _index = 0;
      _pcmOffset = 0;
    }
    setState(() => _playing = true);
    final fps = info.fps <= 0 ? 8.0 : info.fps;
    _frameTimer = Timer.periodic(
      Duration(milliseconds: (1000 / fps).round().clamp(20, 1000)),
      (_) => _advanceFrame(),
    );
    if (_wav != null) {
      _audioTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
        _feedAudio();
      });
      _feedAudio();
    }
  }

  void _pause() {
    _stopTimers();
    _sound.stop();
    if (mounted) setState(() => _playing = false);
  }

  void _stopTimers() {
    _frameTimer?.cancel();
    _audioTimer?.cancel();
    _frameTimer = null;
    _audioTimer = null;
  }

  Future<void> _advanceFrame() async {
    final info = _info;
    if (!_playing || info == null || !info.hasVideo) return;
    final next = _index + 1;
    if (next >= info.frameCount) {
      _pause();
      return;
    }
    try {
      final jpeg = next < _frames.length
          ? _frames[next]
          : await widget.client.playbackFrame(widget.folder, next);
      if (!mounted || !_playing) return;
      final old = _frame;
      if (old != null) MemoryImage(old).evict();
      setState(() {
        _index = next;
        _frame = jpeg;
      });
    } on Exception {
      _pause();
    }
  }

  void _feedAudio() {
    final wav = _wav;
    if (!_playing || wav == null) return;
    final bytesPerSample = wav.channels * wav.sampleWidth;
    if (bytesPerSample <= 0) return;
    final chunkSamples = (wav.sampleRate * 0.04).round().clamp(
      1,
      wav.sampleRate,
    );
    final chunkBytes = chunkSamples * bytesPerSample;
    if (_pcmOffset >= wav.pcm.length) return;
    final end = (_pcmOffset + chunkBytes).clamp(0, wav.pcm.length);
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
    final info = _info;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const WoodBar(),
        title: Text('Play ${widget.folder}'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(color: Colors.black, child: _picture()),
          ),
          const SizedBox(height: 16),
          if (_error != null) Text(_error!, textAlign: TextAlign.center),
          if (info != null) ...[
            Text(
              info.hasAudio
                  ? 'Camera frames with mic audio'
                  : 'Camera frames only; this folder has no mic audio',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Frame ${_index + 1} of ${info.frameCount}',
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy || info == null || (!info.hasVideo && _wav == null)
                ? null
                : _toggle,
            icon: PixelIcon(_playing ? Icons.pause : Icons.play_arrow),
            label: Text(_playing ? 'Pause' : 'Play'),
          ),
        ],
      ),
    );
  }

  Widget _picture() {
    final frame = _frame;
    if (frame != null) {
      return Image.memory(
        frame,
        gaplessPlayback: true,
        fit: BoxFit.contain,
        semanticLabel: 'Recorded picture from the machine',
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    final message = _busy
        ? 'Loading recording...'
        : (_error ?? 'This folder has no camera frames to play.');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
      ),
    );
  }
}
