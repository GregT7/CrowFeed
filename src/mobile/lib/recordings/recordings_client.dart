import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Talks to the machine recording endpoints in `src/machine/live_view/server.py`.
class RecordingsClient {
  RecordingsClient(this.machine);

  final Uri machine;
  HttpClient? _http;

  HttpClient get _client =>
      _http ??= HttpClient()..connectionTimeout = const Duration(seconds: 5);

  void close() => _http?.close(force: true);

  Future<RecordingList> list() async {
    final payload = await _json('GET', '/recordings');
    return RecordingList.fromJson(payload);
  }

  /// Starts recording every view. [defaultView] picks the preview and playback.
  Future<void> start({String? defaultView}) async {
    await _json(
      'POST',
      '/recordings/start',
      defaultView == null ? null : {'default_view': defaultView},
    );
  }

  Future<void> stop() async {
    await _json('POST', '/recordings/stop');
  }

  Future<void> renameFolder(String folder, String name) async {
    await _json('POST', '/recordings/rename', {'folder': folder, 'name': name});
  }

  Future<void> deleteFolder(String folder) async {
    await _json('POST', '/recordings/delete', {'folder': folder});
  }

  Future<void> renameFile(String folder, String file, String name) async {
    await _json('POST', '/recordings/rename_file', {
      'folder': folder,
      'file': file,
      'name': name,
    });
  }

  String _playbackPath(String folder, String part, String? file) {
    final path = '/recordings/${Uri.encodeComponent(folder)}/playback$part';
    return file == null ? path : '$path?file=${Uri.encodeQueryComponent(file)}';
  }

  /// Playback details for the recording, or for one [file] in it.
  Future<PlaybackInfo> playback(String folder, {String? file}) async {
    final payload = await _json(
      'GET',
      _playbackPath(folder, '', file),
      null,
      // The machine decodes an MP4 before it answers.
      file == null ? const Duration(seconds: 8) : const Duration(minutes: 5),
    );
    return PlaybackInfo.fromJson(payload);
  }

  Future<Uint8List> playbackFrame(String folder, int index, {String? file}) {
    return _bytes(_playbackPath(folder, '/frame/$index', file));
  }

  /// Every frame of a playback as an MJPEG AVI.
  Future<Uint8List> playbackFrames(String folder, {String? file}) {
    return _bytes(_playbackPath(folder, '/frames', file));
  }

  Future<Uint8List> playbackAudio(String folder, {String? file}) {
    return _bytes(_playbackPath(folder, '/audio', file));
  }

  Future<CombineStatus> combine(String folder, List<String> sources) async {
    final payload = await _json('POST', '/recordings/combine', {
      'folder': folder,
      'sources': sources,
    });
    return CombineStatus.fromJson(payload);
  }

  Future<CombineStatus> combineStatus(String folder) async {
    final payload = await _json(
      'GET',
      '/recordings/${Uri.encodeComponent(folder)}/combine',
    );
    return CombineStatus.fromJson(payload);
  }

  Future<AutoCombine> autoCombine() async =>
      AutoCombine.fromJson(await _json('GET', '/recordings/combine/settings'));

  Future<AutoCombine> saveAutoCombine(AutoCombine settings) async =>
      AutoCombine.fromJson(
        await _json('PUT', '/recordings/combine/settings', settings.toJson()),
      );

  /// Streams one recording file to [dest] without holding it in memory.
  Future<void> download(String folder, String file, File dest) => _download(
    '/recordings/${Uri.encodeComponent(folder)}/files/${Uri.encodeComponent(file)}',
    dest,
  );

  Future<void> downloadCombined(String folder, File dest) => _download(
    '/recordings/${Uri.encodeComponent(folder)}/combine/file',
    dest,
  );

  Future<void> _download(String path, File dest) async {
    final request = await _client.getUrl(machine.resolve(path));
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('$path returned ${response.statusCode}');
    }
    final sink = dest.openWrite();
    try {
      await sink.addStream(response.timeout(const Duration(seconds: 30)));
    } finally {
      await sink.close();
    }
  }

  Future<Uint8List> preview(String folder, [String? file]) async {
    final path = file == null
        ? '/recordings/${Uri.encodeComponent(folder)}/preview'
        : '/recordings/${Uri.encodeComponent(folder)}/files/${Uri.encodeComponent(file)}/preview';
    return _bytes(path);
  }

  Future<Uint8List> fetchFile(String folder, String file) {
    return _bytes(
      '/recordings/${Uri.encodeComponent(folder)}/files/${Uri.encodeComponent(file)}',
    );
  }

  Future<Map<String, dynamic>> _json(
    String method,
    String path, [
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 8),
  ]) async {
    final request = await _client.openUrl(method, machine.resolve(path));
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(timeout);
    final text = await utf8.decodeStream(response);
    final payload = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (payload is! Map<String, dynamic>) {
      throw const HttpException(
        'The machine sent a recording reply that is not JSON',
      );
    }
    if (response.statusCode != HttpStatus.ok || payload['ok'] == false) {
      throw HttpException(
        payload['error']?.toString() ?? '$path returned ${response.statusCode}',
      );
    }
    return payload;
  }

  Future<Uint8List> _bytes(String path) async {
    final request = await _client.getUrl(machine.resolve(path));
    final response = await request.close().timeout(const Duration(seconds: 20));
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('$path returned ${response.statusCode}');
    }
    return builder.takeBytes();
  }
}

class RecordingList {
  RecordingList({
    required this.recording,
    required this.current,
    required this.folders,
  });

  final bool recording;
  final String? current;
  final List<RecordingFolder> folders;

  Map<String, dynamic> toJson() => {
    'recording': recording,
    'current': current,
    'folders': [for (final folder in folders) folder.toJson()],
  };

  factory RecordingList.fromJson(Map<String, dynamic> json) {
    final folders = <RecordingFolder>[];
    for (final item in json['folders'] as List? ?? const []) {
      if (item is Map<String, dynamic>) {
        folders.add(RecordingFolder.fromJson(item));
      } else if (item is Map) {
        folders.add(RecordingFolder.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return RecordingList(
      recording: json['recording'] == true,
      current: json['current'] as String?,
      folders: folders,
    );
  }
}

class RecordingFolder {
  RecordingFolder({
    required this.name,
    required this.created,
    required this.updated,
    required this.mainStill,
    required this.files,
    this.sources,
    this.duration = 0,
    this.rolls = 0,
    this.wins = 0,
    this.foodDispensed = 0,
  });

  final String name;
  final String created;
  final String updated;
  final String mainStill;
  final List<RecordingFile> files;

  /// Tracks that can be combined, or null from an older machine.
  final List<String>? sources;
  final double duration;
  final int rolls;
  final int wins;
  final int foodDispensed;

  int get fileCount => files.length;

  int get memory => files.fold(0, (sum, file) => sum + file.size);

  List<String> get combinable => [
    for (final source in combineSources)
      if (sources?.contains(source) ??
          files.any((file) {
            final name = file.name.toLowerCase();
            return name.startsWith('$source.') || name == combineFiles[source];
          }))
        source,
  ];

  /// Identifies saved media for this recording, even after a rename.
  String mediaKey(String what, [int size = 0]) => 'media:$created:$what:$size';

  Map<String, dynamic> toJson() => {
    'name': name,
    'created': created,
    'updated': updated,
    'main_still': mainStill,
    if (sources != null) 'sources': sources,
    'files': [
      for (final file in files)
        {'name': file.name, 'kind': file.kind, 'size': file.size},
    ],
    'duration': duration,
    'rolls': rolls,
    'wins': wins,
    'food_dispensed': foodDispensed,
  };

  factory RecordingFolder.fromJson(Map<String, dynamic> json) {
    final files = <RecordingFile>[];
    for (final item in json['files'] as List? ?? const []) {
      if (item is Map<String, dynamic>) {
        files.add(RecordingFile.fromJson(item));
      } else if (item is Map) {
        files.add(RecordingFile.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return RecordingFolder(
      name: json['name'] as String? ?? '',
      created: json['created'] as String? ?? '',
      updated: json['updated'] as String? ?? '',
      mainStill:
          json['main_still'] as String? ??
          (files.any((file) => file.name == 'still.jpg')
              ? 'still.jpg'
              : 'main_camera_still.jpg'),
      files: files,
      sources: json['sources'] is List ? _strings(json['sources']) : null,
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      rolls: (json['rolls'] as num?)?.toInt() ?? 0,
      wins: (json['wins'] as num?)?.toInt() ?? 0,
      foodDispensed: (json['food_dispensed'] as num?)?.toInt() ?? 0,
    );
  }
}

const combineSources = ['camera', 'screen', 'mic', 'speaker'];
const videoSources = {'camera', 'screen'};

/// File names the machine gives each combinable track.
const combineFiles = {
  'camera': 'main_camera.avi',
  'screen': 'game_display.avi',
  'mic': 'microphone.wav',
  'speaker': 'speaker_audio.wav',
};

List<String> _strings(Object? value) => [
  for (final item in value is List ? value : const []) item.toString(),
];

class CombineStatus {
  const CombineStatus({
    required this.state,
    this.sources = const [],
    this.file,
    this.error = '',
  });

  /// none, working, done, or failed.
  final String state;
  final List<String> sources;
  final String? file;
  final String error;

  factory CombineStatus.fromJson(Map<String, dynamic> json) => CombineStatus(
    state: json['state'] as String? ?? 'none',
    sources: _strings(json['sources']),
    file: json['file'] as String?,
    error: json['error'] as String? ?? '',
  );
}

class AutoCombine {
  const AutoCombine({this.enabled = false, this.sources = combineSources});

  final bool enabled;
  final List<String> sources;

  Map<String, dynamic> toJson() => {'enabled': enabled, 'sources': sources};

  factory AutoCombine.fromJson(Map<String, dynamic> json) => AutoCombine(
    enabled: json['enabled'] == true,
    sources: _strings(json['sources']),
  );
}

class RecordingFile {
  RecordingFile({required this.name, required this.kind, required this.size});

  final String name;
  final String kind;
  final int size;

  factory RecordingFile.fromJson(Map<String, dynamic> json) {
    return RecordingFile(
      name: json['name'] as String? ?? '',
      kind: json['kind'] as String? ?? 'file',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class PlaybackInfo {
  PlaybackInfo({
    required this.folder,
    required this.fps,
    required this.frameCount,
    required this.duration,
    required this.sampleRate,
    required this.channels,
    required this.sampleWidth,
    required this.videoStart,
    required this.audioStart,
    required this.hasVideo,
    required this.hasAudio,
    this.camera,
    this.mic,
    this.logs,
    this.decoded = false,
    this.width = 0,
    this.height = 0,
  });

  /// True when the machine decoded the video, such as an MP4, into frames.
  final bool decoded;
  final int width;
  final int height;

  final String folder;
  final double fps;
  final int frameCount;
  final double duration;
  final int sampleRate;
  final int channels;
  final int sampleWidth;
  final double videoStart;
  final double audioStart;
  final bool hasVideo;
  final bool hasAudio;
  final String? camera;
  final String? mic;
  final String? logs;

  Map<String, dynamic> toJson() => {
    'folder': folder,
    'fps': fps,
    'frame_count': frameCount,
    'duration': duration,
    'sample_rate': sampleRate,
    'channels': channels,
    'sample_width': sampleWidth,
    'video_start': videoStart,
    'audio_start': audioStart,
    'has_video': hasVideo,
    'has_audio': hasAudio,
    'camera': camera,
    'mic': mic,
    'logs': logs,
    'decoded': decoded,
    'width': width,
    'height': height,
  };

  factory PlaybackInfo.fromJson(Map<String, dynamic> json) {
    return PlaybackInfo(
      folder: json['folder'] as String? ?? '',
      fps: (json['fps'] as num?)?.toDouble() ?? 8,
      frameCount: (json['frame_count'] as num?)?.toInt() ?? 0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      sampleRate: (json['sample_rate'] as num?)?.toInt() ?? 16000,
      channels: (json['channels'] as num?)?.toInt() ?? 1,
      sampleWidth: (json['sample_width'] as num?)?.toInt() ?? 2,
      videoStart: (json['video_start'] as num?)?.toDouble() ?? 0,
      audioStart: (json['audio_start'] as num?)?.toDouble() ?? 0,
      hasVideo: json['has_video'] == true,
      hasAudio: json['has_audio'] == true,
      camera: json['camera'] as String?,
      mic: json['mic'] as String?,
      logs: json['logs'] as String?,
      decoded: json['decoded'] == true,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
    );
  }
}

enum RecordingSortField { created, updated }

enum RecordingSortOrder { ascending, descending }

List<RecordingFolder> sortFolders(
  List<RecordingFolder> folders,
  RecordingSortField field,
  RecordingSortOrder order,
) {
  final sorted = [...folders];
  sorted.sort((a, b) {
    final left = field == RecordingSortField.created ? a.created : a.updated;
    final right = field == RecordingSortField.created ? b.created : b.updated;
    final compared = left.compareTo(right);
    return order == RecordingSortOrder.ascending ? compared : -compared;
  });
  return sorted;
}
