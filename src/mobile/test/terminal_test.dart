import 'dart:async';

import 'package:crowfeed/live_view/machine_address.dart';
import 'package:crowfeed/settings/operator_store.dart';
import 'package:crowfeed/terminal/ssh_terminal.dart';
import 'package:crowfeed/terminal/terminal_screen.dart';
import 'package:crowfeed/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FakeTerminal implements SshTerminal {
  final _out = StreamController<String>();
  final _done = Completer<void>();
  final sent = <String>[];
  bool closed = false;

  @override
  Stream<String> get output => _out.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void send(String text) {
    sent.add(text);
    _out.add('ran $text');
  }

  @override
  void close() => closed = true;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('a key that lost its line breaks is rebuilt', () {
    final body = 'A' * 100;
    final flat =
        '-----BEGIN OPENSSH PRIVATE KEY-----$body-----END OPENSSH PRIVATE KEY-----';
    final lines = normalizePrivateKey(flat).trim().split('\n');
    expect(lines.first, '-----BEGIN OPENSSH PRIVATE KEY-----');
    expect(lines.sublist(1, lines.length - 1).join(), body);
    expect(lines.last, '-----END OPENSSH PRIVATE KEY-----');
  });

  test('terminal text drops control codes split across chunks', () {
    final text = TerminalText()
      ..add('\x1b[3')
      ..add('2mpi@crow\x1b[0m\$ ab\b\r\n');
    expect(text.text, 'pi@crow\$ a\n');
  });

  test('an unreadable key is reported before connecting', () async {
    await expectLater(
      connectSsh(
        const SshLogin(host: '127.0.0.1', user: 'pi', privateKey: 'nope'),
        (_, _) async => true,
      ),
      throwsA(isA<TerminalException>()),
    );
  });

  testWidgets('the terminal logs in with the saved key and sends commands', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await saveMachineAddress('10.0.0.5');
    await saveOperatorSecrets(const OperatorSecrets(sshPrivateKey: 'SAVED'));
    final fake = _FakeTerminal();
    SshLogin? used;
    await tester.pumpWidget(
      MaterialApp(
        theme: pixelTheme(),
        home: TerminalScreen(
          connect: (login, check) async {
            used = login;
            if (!await check('ssh-ed25519', 'SHA256:abc')) {
              throw const TerminalException('The machine was not trusted.');
            }
            return fake;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trust'));
    await tester.pumpAndSettle();

    expect(used?.host, '10.0.0.5');
    expect(used?.user, 'pi');
    expect(used?.privateKey, 'SAVED');

    await tester.enterText(find.byKey(const Key('ssh-command')), 'uptime');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(fake.sent, ['uptime\n']);
    expect(find.textContaining('ran uptime'), findsOneWidget);

    await tester.tap(find.byTooltip('Stop Command'));
    expect(fake.sent.last, '\x03');

    await tester.tap(find.byTooltip('Disconnect'));
    await tester.pumpAndSettle();
    expect(fake.closed, isTrue);
    expect(find.text('Connect'), findsOneWidget);
  });
}
