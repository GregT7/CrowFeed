import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// How long a saved list stays fresh before the app asks the machine again.
const cacheFreshness = Duration(minutes: 1);

/// Data saved on the phone, kept apart for each machine address.
class AppCache {
  AppCache({this.maxBytes = 500 * 1024 * 1024, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static AppCache instance = AppCache();

  final int maxBytes;
  final DateTime Function() _now;
  final _values = <String, _Entry>{};
  final _media = <String, Uint8List>{};
  final _loading = <String, Future<Uint8List>>{};
  Directory? _dir;

  /// Starts saving to the phone's cache folder.
  Future<void> openDisk([Directory? directory]) async {
    try {
      final root = directory ?? await getApplicationCacheDirectory();
      _dir = await Directory('${root.path}/crowfeed').create(recursive: true);
    } catch (_) {
      _dir = null;
    }
  }

  String _key(Uri machine, String name) => '$machine|$name';

  File? _file(String key, String extension) {
    final dir = _dir;
    if (dir == null) return null;
    final safe = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    final name = safe.length <= 180
        ? safe
        : '${safe.substring(0, 160)}_${_hash(key)}';
    return File('${dir.path}/$name.$extension');
  }

  static String _hash(String text) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(text)) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }

  /// The saved value for [name], or null.
  Future<Cached<T>?> read<T>(
    Uri machine,
    String name,
    T Function(Map<String, dynamic>) parse,
  ) async {
    final key = _key(machine, name);
    var entry = _values[key];
    if (entry == null) {
      final file = _file(key, 'json');
      if (file == null) return null;
      try {
        if (!await file.exists()) return null;
        final saved = jsonDecode(await file.readAsString()) as Map;
        entry = _Entry(
          Map<String, dynamic>.from(saved['value'] as Map),
          DateTime.fromMillisecondsSinceEpoch(saved['at'] as int),
        );
        _values[key] = entry;
      } catch (_) {
        return null;
      }
    }
    try {
      final value = parse(entry.json);
      return Cached(value, _now().difference(entry.at) < cacheFreshness);
    } catch (_) {
      return null;
    }
  }

  void write(Uri machine, String name, Map<String, dynamic> json) {
    final key = _key(machine, name);
    final entry = _Entry(json, _now());
    _values[key] = entry;
    final file = _file(key, 'json');
    if (file != null) {
      unawaited(
        _quietly(
          () => file.writeAsString(
            jsonEncode({'at': entry.at.millisecondsSinceEpoch, 'value': json}),
          ),
        ),
      );
    }
  }

  /// Drop every saved value, including other machines.
  Future<void> clear() async {
    _values.clear();
    _media.clear();
    _loading.clear();
    final dir = _dir;
    if (dir == null) return;
    try {
      if (await dir.exists()) {
        await for (final item in dir.list()) {
          try {
            await item.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Marks a saved value stale so the next read asks the machine.
  void expire(Uri machine, String name) {
    final key = _key(machine, name);
    final entry = _values[key];
    if (entry != null) {
      _values[key] = _Entry(entry.json, DateTime.fromMillisecondsSinceEpoch(0));
    }
    final file = _file(key, 'json');
    if (file != null) unawaited(_quietly(file.delete));
  }

  /// Media saved under [name], downloading it with [load] the first time.
  Future<Uint8List> media(
    Uri machine,
    String name,
    Future<Uint8List> Function() load, {
    bool keepInMemory = true,
  }) {
    final key = _key(machine, name);
    final known = _media[key];
    if (known != null) return Future.value(known);
    return _loading[key] ??= _loadMedia(key, load, keepInMemory).whenComplete(
      () {
        _loading.remove(key);
      },
    );
  }

  Future<Uint8List> _loadMedia(
    String key,
    Future<Uint8List> Function() load,
    bool keepInMemory,
  ) async {
    final file = _file(key, 'bin');
    Uint8List? bytes;
    if (file != null) {
      try {
        if (await file.exists()) {
          bytes = await file.readAsBytes();
          unawaited(_quietly(() => file.setLastModified(_now())));
        }
      } catch (_) {
        bytes = null;
      }
    }
    if (bytes == null) {
      bytes = await load();
      if (file != null && bytes.isNotEmpty) {
        final saved = bytes;
        await _quietly(() async {
          final temp = File('${file.path}.part');
          await temp.writeAsBytes(saved, flush: true);
          await temp.rename(file.path);
          await _trim();
        });
      }
    }
    if (keepInMemory || _dir == null) _media[key] = bytes;
    return bytes;
  }

  Future<void> _trim() async {
    final dir = _dir;
    if (dir == null) return;
    final files = <(File, FileStat)>[];
    var total = 0;
    await for (final item in dir.list()) {
      if (item is File && item.path.endsWith('.bin')) {
        final stat = await item.stat();
        files.add((item, stat));
        total += stat.size;
      }
    }
    if (total <= maxBytes) return;
    files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final (file, stat) in files) {
      if (total <= maxBytes) break;
      await file.delete();
      total -= stat.size;
    }
  }

  static Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }
}

class Cached<T> {
  const Cached(this.value, this.fresh);

  final T value;
  final bool fresh;
}

class _Entry {
  const _Entry(this.json, this.at);

  final Map<String, dynamic> json;
  final DateTime at;
}
