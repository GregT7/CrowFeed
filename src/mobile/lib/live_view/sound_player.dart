import 'package:flutter/foundation.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';

/// Plays the machine's microphone as it arrives, close behind the picture.
class SoundPlayer {
  /// Silence added before sound starts, so small network delays don't cut it.
  static const _cushionSeconds = 0.12;

  /// With more than this waiting, new sound is skipped until it catches up.
  static const _limitSeconds = 0.4;

  bool _started = false;
  bool _ready = false;
  int _waiting = 0;

  void play(Uint8List pcm, int sampleRate) {
    if (!_started) {
      _started = true;
      _attempt(_setUp(sampleRate));
    }
    if (!_ready || _waiting > _limitSeconds * sampleRate) return;

    final cushion = _waiting == 0 ? (_cushionSeconds * sampleRate).round() : 0;
    final bytes = Uint8List(cushion * 2 + pcm.length)..setAll(cushion * 2, pcm);
    _waiting += bytes.length ~/ 2;
    // feed() sends the whole buffer, so the buffer must hold nothing else.
    _attempt(
      FlutterPcmSound.feed(PcmArrayInt16(bytes: bytes.buffer.asByteData())),
    );
  }

  void stop() {
    if (!_started) return;
    _started = false;
    _ready = false;
    _waiting = 0;
    _attempt(FlutterPcmSound.release());
  }

  Future<void> _setUp(int sampleRate) async {
    await FlutterPcmSound.setLogLevel(LogLevel.error);
    await FlutterPcmSound.setup(sampleRate: sampleRate, channelCount: 1);
    // A huge threshold makes the player report what is waiting on every feed.
    await FlutterPcmSound.setFeedThreshold(sampleRate * 3600);
    FlutterPcmSound.setFeedCallback((waiting) => _waiting = waiting);
    _ready = _started;
  }

  /// Sound problems are logged but never stop the picture.
  void _attempt(Future<void> action) {
    action.catchError((Object error) => debugPrint('Sound: $error'));
  }
}
