import 'dart:io';
import 'dart:typed_data';

import 'package:crowfeed/cache.dart';
import 'package:crowfeed/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats local times and labels', () {
    expect(formatDateTime(DateTime(2026, 12, 29, 9)), 'Tue 12/29/2026 9:00 AM');
    expect(
      formatDateTime(DateTime(2026, 12, 30, 23, 32)),
      'Wed 12/30/2026 11:32 PM',
    );
    expect(formatTimestamp('nope'), 'nope');
    expect(formatClockTime(DateTime(2026, 12, 29, 9)), '12/29/2026 9:00 AM');
    expect(
      formatAgo('2026-12-29T09:00:00', DateTime(2026, 12, 29, 9, 10)),
      '10 mins ago',
    );
    expect(formatBytes(2048), '2.0 KB');
    expect(formatDuration(65), '1:05');
    expect(titleCase('session_start'), 'Session Start');
  });

  test('cache keeps data per machine and expires it', () async {
    var now = DateTime(2026);
    final cache = AppCache(now: () => now);
    final a = Uri.parse('http://10.0.0.1:5000');
    final b = Uri.parse('http://10.0.0.2:5000');
    cache.write(a, 'x', {'v': 1});
    expect((await cache.read(a, 'x', (j) => j['v']))?.fresh, isTrue);
    expect(await cache.read(b, 'x', (j) => j['v']), isNull);
    now = now.add(const Duration(minutes: 2));
    expect((await cache.read(a, 'x', (j) => j['v']))?.fresh, isFalse);
  });

  test('media survives a restart from disk', () async {
    final dir = await Directory.systemTemp.createTemp('crowfeed');
    addTearDown(() => dir.delete(recursive: true));
    final machine = Uri.parse('http://10.0.0.1:5000');
    final first = AppCache();
    await first.openDisk(dir);
    await first.media(machine, 'm', () async => Uint8List.fromList([1, 2]));
    final second = AppCache();
    await second.openDisk(dir);
    final bytes = await second.media(
      machine,
      'm',
      () async => throw StateError('downloaded again'),
    );
    expect(bytes, [1, 2]);
  });
}
