import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// The machine's default `flask_port`.
const defaultPort = 5000;

/// Turns a typed address such as `192.168.1.20` into the machine's URL.
/// Returns null if it can't be one.
Uri? machineUri(String typed) {
  final text = typed.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : 'http://$text');
  if (uri == null || uri.scheme != 'http') return null;
  if (uri.host.isEmpty || uri.host.contains('%')) return null;
  return Uri(
    scheme: 'http',
    host: uri.host,
    port: uri.hasPort ? uri.port : defaultPort,
  );
}

/// One connection to the machine's `/video` and `/audio` feeds.
///
/// The formats are set by `src/machine/live_view/server.py`. A session is used
/// once: after [onLost] or [close], make a new one. [cameraId] selects
/// `/video?camera=ID`; omit it to keep the machine's default camera.
class LiveSession {
  LiveSession(
    this.machine, {
    required this.onFrame,
    this.onSound,
    required this.onLost,
    this.cameraId,
    this.decodeFrame,
    this.audioSource = 'both',
  });

  final Uri machine;

  /// Camera listed by `/cameras`, or null for `/video` with no query.
  final String? cameraId;

  /// A JPEG picture.
  final void Function(Uint8List jpeg) onFrame;

  /// A short piece of 16-bit mono sound. Null streams video only.
  final void Function(Uint8List pcm, int sampleRate)? onSound;

  /// Called once if the connection fails or drops, but not after [close].
  final void Function() onLost;

  /// Decode one JPEG before [onFrame]. Tests can pass a slow stub.
  final Future<void> Function(Uint8List jpeg)? decodeFrame;

  /// `mic`, `game`, or `both`.
  final String audioSource;

  /// Both feeds send several times a second, so a longer silence is a lost link.
  static const _patience = Duration(seconds: 5);

  final _http = HttpClient()..connectionTimeout = _patience;
  bool _closed = false;
  Uint8List? _pendingFrame;
  bool _showing = false;

  /// Keep reading, but show only the newest picture while one is decoding.
  void _offerFrame(Uint8List jpeg) {
    _pendingFrame = jpeg;
    if (_showing) return;
    _showing = true;
    unawaited(_flushFrames());
  }

  Future<void> _flushFrames() async {
    try {
      while (!_closed && _pendingFrame != null) {
        final jpeg = _pendingFrame!;
        _pendingFrame = null;
        final decode = decodeFrame;
        if (decode != null) {
          try {
            await decode(jpeg);
          } catch (_) {
            // A bad picture still goes to the viewer, which can skip it.
          }
        }
        if (!_closed) onFrame(jpeg);
      }
    } finally {
      _showing = false;
      if (!_closed && _pendingFrame != null) {
        _showing = true;
        unawaited(_flushFrames());
      }
    }
  }

  void start() {
    _run(_readVideo);
    if (onSound != null) _run(_readAudio);
  }

  void close() {
    _closed = true;
    _http.close(force: true);
  }

  Future<void> _run(Future<void> Function() read) async {
    try {
      await read();
    } on Exception {
      // Every failure is handled the same way: report it once, below.
    }
    if (_closed) return;
    close();
    onLost();
  }

  Future<HttpClientResponse> _open(String path) async {
    final request = await _http.getUrl(machine.resolve(path));
    final response = await request.close().timeout(_patience);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('$path returned ${response.statusCode}');
    }
    return response;
  }

  /// Each picture is a few header lines, an empty line, then the JPEG.
  Future<void> _readVideo() async {
    final cameraId = this.cameraId;
    final path = (cameraId == null || cameraId.isEmpty)
        ? '/video'
        : '/video?camera=${Uri.encodeQueryComponent(cameraId)}';
    final response = await _open(path);
    final reader = ByteReader(response.timeout(_patience));
    while (!_closed) {
      int? length;
      while (true) {
        final line = (await reader.line()).toLowerCase();
        if (line.startsWith('content-length:')) {
          length = int.parse(line.split(':').last.trim());
        }
        if (line.isEmpty && length != null) break;
      }
      final jpeg = await reader.take(length);
      if (!_closed) _offerFrame(jpeg);
    }
  }

  /// Each piece of sound is a 20-byte header, then the samples.
  Future<void> _readAudio() async {
    final source = audioSource.trim().isEmpty ? 'both' : audioSource.trim();
    final response = await _open('/audio?source=${Uri.encodeQueryComponent(source)}');
    final rate = int.parse(response.headers.value('X-Sample-Rate') ?? '16000');
    final reader = ByteReader(response.timeout(_patience));
    while (!_closed) {
      final header = ByteData.sublistView(await reader.take(20));
      if (header.getUint32(0) != 0x43464144) {
        throw const FormatException('Expected CFAD at the start of the sound');
      }
      final pcm = await reader.take(header.getUint32(16, Endian.little));
      if (!_closed) onSound?.call(pcm, rate);
    }
  }
}

/// Reads exact amounts from a stream that arrives in pieces of any size.
class ByteReader {
  ByteReader(Stream<List<int>> source) : _source = StreamIterator(source);

  final StreamIterator<List<int>> _source;
  List<int> _piece = const [];
  int _used = 0;

  /// The next [count] bytes, in a buffer of their own.
  Future<Uint8List> take(int count) async {
    final out = Uint8List(count);
    var filled = 0;
    while (filled < count) {
      if (_used == _piece.length) {
        if (!await _source.moveNext()) {
          throw const HttpException('The machine ended the stream');
        }
        _piece = _source.current;
        _used = 0;
      }
      final size = min(count - filled, _piece.length - _used);
      out.setRange(filled, filled + size, _piece, _used);
      filled += size;
      _used += size;
    }
    return out;
  }

  /// The next line of text, without its line ending.
  Future<String> line() async {
    final bytes = BytesBuilder(copy: false);
    while (true) {
      if (_used == _piece.length) {
        if (!await _source.moveNext()) {
          throw const HttpException('The machine ended the stream');
        }
        _piece = _source.current;
        _used = 0;
      }
      while (_used < _piece.length) {
        final byte = _piece[_used++];
        if (byte == 10) {
          return String.fromCharCodes(bytes.takeBytes()).trimRight();
        }
        bytes.addByte(byte);
      }
    }
  }
}
