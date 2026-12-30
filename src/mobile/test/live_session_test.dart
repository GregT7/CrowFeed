import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowfeed/live_view/live_session.dart';
import 'package:flutter_test/flutter_test.dart';

/// The same bytes `src/machine/live_view/server.py` sends.
List<int> videoPart(List<int> jpeg) => [
  ...'--crowfeedframe\r\nContent-Type: image/jpeg\r\n'.codeUnits,
  ...'Content-Length: ${jpeg.length}\r\nX-Timestamp: 1.5\r\n\r\n'.codeUnits,
  ...jpeg,
  ...'\r\n'.codeUnits,
];

List<int> audioPart(List<int> pcm) {
  final header = ByteData(20)
    ..setUint32(0, 0x43464144) // CFAD
    ..setUint32(4, 1, Endian.little)
    ..setFloat64(8, 1.5, Endian.little)
    ..setUint32(16, pcm.length, Endian.little);
  return [...header.buffer.asUint8List(), ...pcm];
}

void main() {
  test('typed addresses become the machine URL', () {
    expect(machineUri(' 192.168.1.20 '), Uri.parse('http://192.168.1.20:5000'));
    expect(machineUri('10.0.0.5:8080'), Uri.parse('http://10.0.0.5:8080'));
    expect(
      machineUri('http://crowfeed.local:5000/'),
      Uri.parse('http://crowfeed.local:5000'),
    );
    for (final bad in ['', '  ', 'two words', 'https://10.0.0.5', 'http://']) {
      expect(machineUri(bad), isNull, reason: '"$bad"');
    }
  });

  group('with a server', () {
    late HttpServer server;
    late List<List<int>> frames;
    late List<List<int>> sounds;
    late int rate;
    late Completer<void> lost;
    late LiveSession session;

    /// Sends [video] and [audio] a few bytes at a time, then hangs up if asked.
    Future<void> serve(
      List<int> video,
      List<int> audio, {
      bool hangUp = false,
      int status = 200,
    }) async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final isVideo = request.uri.path == '/video';
        final body = isVideo ? video : audio;
        final response = request.response
          ..statusCode = status
          ..bufferOutput = false
          ..headers.set('X-Sample-Rate', '8000');
        for (var at = 0; at < body.length; at += 7) {
          response.add(body.skip(at).take(7).toList());
          await response.flush();
        }
        if (hangUp || status != 200) await response.close();
      });
      frames = [];
      sounds = [];
      lost = Completer();
      session = LiveSession(
        Uri.parse('http://127.0.0.1:${server.port}'),
        onFrame: frames.add,
        onSound: (pcm, sampleRate) {
          sounds.add(pcm);
          rate = sampleRate;
        },
        onLost: lost.complete, // Fails the test if it is called twice.
      )..start();
    }

    tearDown(() async {
      session.close();
      await server.close(force: true);
    });

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(done(), isTrue);
    }

    test('reads pictures and sound that arrive in small pieces', () async {
      // The first picture has line endings inside it, as real JPEGs can.
      final first = [0xff, 0xd8, 13, 10, 13, 10, 0xff, 0xd9];
      final second = List.generate(300, (i) => i % 256);
      await serve(
        [...videoPart(first), ...videoPart(second)],
        [
          ...audioPart([1, 2, 3, 4]),
          ...audioPart([5, 6]),
        ],
      );
      await until(() => frames.length == 2 && sounds.length == 2);
      expect(frames, [first, second]);
      expect(sounds, [
        [1, 2, 3, 4],
        [5, 6],
      ]);
      expect(rate, 8000);
      expect(lost.isCompleted, isFalse);
    });

    test('reports a dropped connection once', () async {
      await serve(videoPart([1]), audioPart([1, 2]), hangUp: true);
      await lost.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });

    test('reports a server that is not CrowFeed', () async {
      await serve('nope'.codeUnits, 'nope'.codeUnits, status: 404);
      await lost.future.timeout(const Duration(seconds: 3));
      expect(frames, isEmpty);
    });

    test('stays quiet after being closed', () async {
      await serve(videoPart([1]), audioPart([1, 2]));
      await until(() => frames.isNotEmpty && sounds.isNotEmpty);
      session.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(lost.isCompleted, isFalse);
    });

    test('keeps only the latest frame while one is decoding', () async {
      final first = [0xff, 0xd8, 1, 0xff, 0xd9];
      final middle = [0xff, 0xd8, 2, 0xff, 0xd9];
      final last = [0xff, 0xd8, 3, 0xff, 0xd9];
      final hold = Completer<void>();
      var decoding = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final isVideo = request.uri.path == '/video';
        final body = isVideo
            ? [...videoPart(first), ...videoPart(middle), ...videoPart(last)]
            : audioPart([1, 2]);
        final response = request.response
          ..statusCode = 200
          ..bufferOutput = false
          ..headers.set('X-Sample-Rate', '8000');
        response.add(body);
        await response.flush();
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      frames = [];
      sounds = [];
      lost = Completer();
      session = LiveSession(
        Uri.parse('http://127.0.0.1:${server.port}'),
        onFrame: frames.add,
        onSound: (pcm, sampleRate) {
          sounds.add(pcm);
          rate = sampleRate;
        },
        onLost: lost.complete,
        decodeFrame: (_) async {
          decoding += 1;
          if (decoding == 1) await hold.future;
        },
      )..start();
      await until(() => decoding == 1);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      hold.complete();
      await until(
        () => frames.any((frame) => frame.length == last.length && frame[2] == 3),
      );
      expect(frames.first, first);
      expect(
        frames.any((frame) => frame.length == middle.length && frame[2] == 2),
        isFalse,
      );
      expect(frames.last, last);
    });

    test('asks for the chosen camera', () async {
      String? seen;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.uri.path == '/video') {
          seen = request.uri.queryParameters['camera'];
        }
        final isVideo = request.uri.path == '/video';
        final body = isVideo ? videoPart([1, 2, 3]) : audioPart([1, 2]);
        final response = request.response
          ..statusCode = 200
          ..bufferOutput = false
          ..headers.set('X-Sample-Rate', '8000');
        response.add(body);
        await response.flush();
      });
      frames = [];
      sounds = [];
      lost = Completer();
      session = LiveSession(
        Uri.parse('http://127.0.0.1:${server.port}'),
        cameraId: 'usb',
        onFrame: frames.add,
        onSound: (pcm, sampleRate) {
          sounds.add(pcm);
          rate = sampleRate;
        },
        onLost: lost.complete,
      )..start();
      await until(() => seen != null && frames.isNotEmpty);
      expect(seen, 'usb');
    });
  });
}
