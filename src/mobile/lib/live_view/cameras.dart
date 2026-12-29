import 'dart:convert';
import 'dart:io';

/// One camera the machine listed at `GET /cameras`.
class MachineCamera {
  const MachineCamera({required this.id, required this.name});

  final String id;
  final String name;

  factory MachineCamera.fromJson(Map<String, dynamic> json) {
    return MachineCamera(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? json['id'] ?? ''}',
    );
  }
}

/// Cameras the machine can stream, and the default main view.
class CameraList {
  const CameraList({required this.cameras, required this.main});

  final List<MachineCamera> cameras;
  final String main;

  factory CameraList.fromJson(Map<String, dynamic> json) {
    final raw = json['cameras'];
    final cameras = <MachineCamera>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          cameras.add(MachineCamera.fromJson(item));
        } else if (item is Map) {
          cameras.add(MachineCamera.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final main = '${json['main'] ?? ''}';
    return CameraList(
      cameras: cameras.where((camera) => camera.id.isNotEmpty).toList(),
      main: main,
    );
  }
}

/// Loads `/cameras` from the machine at [machine].
Future<CameraList> fetchCameras(Uri machine) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.getUrl(machine.replace(path: '/cameras'));
    final response = await request.close().timeout(const Duration(seconds: 8));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('cameras returned ${response.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('cameras was not a JSON object');
    }
    return CameraList.fromJson(Map<String, dynamic>.from(decoded));
  } finally {
    client.close(force: true);
  }
}
