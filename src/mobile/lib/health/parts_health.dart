import 'dart:convert';
import 'dart:io';

/// One machine part from `GET /health/parts`.
class PartHealth {
  const PartHealth({
    required this.name,
    required this.ok,
    required this.detail,
  });

  final String name;
  final bool ok;
  final String detail;

  factory PartHealth.fromJson(Map<String, dynamic> json) {
    return PartHealth(
      name: '${json['name'] ?? ''}',
      ok: json['ok'] == true,
      detail: '${json['detail'] ?? ''}',
    );
  }
}

/// The machine's per-part health report.
class PartsReport {
  const PartsReport({required this.ok, required this.parts});

  final bool ok;
  final List<PartHealth> parts;

  Map<String, dynamic> toJson() => {
    'ok': ok,
    'parts': [
      for (final part in parts)
        {'name': part.name, 'ok': part.ok, 'detail': part.detail},
    ],
  };

  factory PartsReport.fromJson(Map<String, dynamic> json) {
    final raw = json['parts'];
    final parts = <PartHealth>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          parts.add(PartHealth.fromJson(item));
        } else if (item is Map) {
          parts.add(PartHealth.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return PartsReport(ok: json['ok'] == true, parts: parts);
  }
}

/// Result of `POST /health/test`.
class PartTestResult {
  const PartTestResult({
    required this.name,
    required this.ok,
    required this.detail,
    this.warn = false,
    this.pin,
    this.wav,
    this.seconds,
  });

  final String name;
  final bool ok;
  final bool warn;
  final String detail;
  final String? pin;
  final List<int>? wav;
  final double? seconds;

  factory PartTestResult.fromJson(Map<String, dynamic> json) {
    List<int>? wav;
    final encoded = json['wav_b64'];
    if (encoded is String && encoded.isNotEmpty) {
      wav = base64Decode(encoded);
    }
    return PartTestResult(
      name: '${json['name'] ?? ''}',
      ok: json['ok'] == true,
      warn: json['warn'] == true,
      detail: '${json['detail'] ?? json['error'] ?? ''}',
      pin: json['pin'] == null ? null : '${json['pin']}',
      wav: wav,
      seconds: (json['seconds'] as num?)?.toDouble(),
    );
  }
}

/// Runs one interactive part test on the machine.
Future<PartTestResult> runPartTest(Uri machine, String part) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.postUrl(machine.replace(path: '/health/test'));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'part': part}));
    final response = await request.close().timeout(const Duration(seconds: 16));
    final body = await response.transform(utf8.decoder).join();
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('health/test was not a JSON object');
    }
    return PartTestResult.fromJson(Map<String, dynamic>.from(decoded));
  } finally {
    client.close(force: true);
  }
}

/// Loads `/health/parts` from the machine at [machine].
Future<PartsReport> fetchPartsHealth(Uri machine) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.getUrl(machine.replace(path: '/health/parts'));
    final response = await request.close().timeout(const Duration(seconds: 8));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('health/parts returned ${response.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('health/parts was not a JSON object');
    }
    return PartsReport.fromJson(Map<String, dynamic>.from(decoded));
  } finally {
    client.close(force: true);
  }
}
