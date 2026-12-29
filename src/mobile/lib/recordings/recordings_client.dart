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

  Future<void> start() async {
    await _json('POST', '/recordings/start');
  }

  Future<void> stop() async {
    await _json('POST', '/recordings/stop');
  }

  Future<void> renameFolder(String folder, String name) async {
    await _json('POST', '/recordings/rename', {'folder': folder, 'name': name});
  }

  Future<void> renameFile(String folder, String file, String name) async {
    await _json('POST', '/recordings/rename_file', {
      'folder': folder,
      'file': file,
      'name': name,
    });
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
    Map<String, String>? body,
  ]) async {
    final request = await _client.openUrl(method, machine.resolve(path));
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(const Duration(seconds: 8));
    final text = await utf8.decodeStream(response);
    final payload = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    if (payload is! Map<String, dynamic>) {
      throw const HttpException('The machine sent a recording reply that is not JSON');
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
    final response = await request.close().timeout(const Duration(seconds: 8));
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
  });

  final String name;
  final String created;
  final String updated;
  final String mainStill;
  final List<RecordingFile> files;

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
      mainStill: json['main_still'] as String? ?? 'still.jpg',
      files: files,
    );
  }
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
