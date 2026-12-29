import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

/// A failure the operator can act on.
class TerminalException implements Exception {
  const TerminalException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What the terminal needs to log into the machine.
class SshLogin {
  const SshLogin({
    required this.host,
    required this.user,
    required this.privateKey,
    this.passphrase = '',
    this.port = 22,
  });

  final String host;
  final String user;
  final String privateKey;
  final String passphrase;
  final int port;
}

/// Decides whether to trust the machine's SSH host key.
typedef HostKeyCheck = Future<bool> Function(String type, String fingerprint);

typedef SshConnect = Future<SshTerminal> Function(
  SshLogin login,
  HostKeyCheck check,
);

/// An open shell on the machine.
abstract class SshTerminal {
  Stream<String> get output;
  Future<void> get done;
  void send(String text);
  void close();
}

/// Rebuilds a PEM key whose line breaks were lost in a one-line text field.
String normalizePrivateKey(String key) {
  final text = key.trim().replaceAll('\r\n', '\n').replaceAll(r'\n', '\n');
  final match = RegExp(
    r'^-----BEGIN ([A-Z0-9 ]+)-----(.*?)-----END \1-----$',
    dotAll: true,
  ).firstMatch(text);
  if (match == null) return text;
  final type = match.group(1)!;
  final body = match.group(2)!;
  if (body.contains(':')) return '$text\n';
  final data = body.replaceAll(RegExp(r'\s'), '');
  final lines = StringBuffer('-----BEGIN $type-----\n');
  for (var i = 0; i < data.length; i += 70) {
    lines.writeln(
      data.substring(i, i + 70 > data.length ? data.length : i + 70),
    );
  }
  lines.writeln('-----END $type-----');
  return lines.toString();
}

bool needsPassphrase(String key) {
  try {
    return SSHKeyPair.isEncryptedPem(normalizePrivateKey(key));
  } catch (_) {
    return false;
  }
}

Future<SshTerminal> connectSsh(SshLogin login, HostKeyCheck check) async {
  final List<SSHKeyPair> keys;
  try {
    keys = SSHKeyPair.fromPem(
      normalizePrivateKey(login.privateKey),
      login.passphrase.isEmpty ? null : login.passphrase,
    );
  } on SSHKeyDecryptError {
    throw const TerminalException('That passphrase does not unlock the key.');
  } catch (_) {
    throw const TerminalException(
      'The saved SSH Private Key cannot be read. Paste the whole key, '
      'including its BEGIN and END lines.',
    );
  }

  final SSHSocket socket;
  try {
    socket = await SSHSocket.connect(
      login.host,
      login.port,
      timeout: const Duration(seconds: 8),
    );
  } on SocketException {
    throw TerminalException(
      "Can't reach SSH on ${login.host}. Check that SSH is on and that this "
      'phone is on the same Wi-Fi.',
    );
  }

  var rejected = false;
  final client = SSHClient(
    socket,
    username: login.user,
    identities: keys,
    authTimeout: const Duration(seconds: 20),
    onVerifyHostKey: (type, fingerprint) async {
      final trusted = await check(type, utf8.decode(fingerprint));
      rejected = !trusted;
      return trusted;
    },
  );
  client.done.ignore();
  try {
    await client.authenticated;
    final session = await client.shell(
      pty: const SSHPtyConfig(type: 'dumb', width: 80, height: 40),
    );
    return _DartSshTerminal(client, session);
  } catch (error) {
    client.close().ignore();
    if (rejected) {
      throw const TerminalException('The machine was not trusted.');
    }
    if (error is SSHAuthFailError) {
      throw TerminalException(
        'The machine refused this key for ${login.user}. Check the user name '
        'and that the matching public key is on the machine.',
      );
    }
    throw const TerminalException("Couldn't open an SSH session.");
  }
}

class _DartSshTerminal implements SshTerminal {
  _DartSshTerminal(this._client, this._session);

  final SSHClient _client;
  final SSHSession _session;

  @override
  Stream<String> get output => _session.stdout.cast<List<int>>().transform(
    const Utf8Decoder(allowMalformed: true),
  );

  @override
  Future<void> get done => _session.done.catchError((_) {});

  @override
  void send(String text) =>
      _session.write(Uint8List.fromList(utf8.encode(text)));

  @override
  void close() {
    _session.close();
    _client.close().ignore();
  }
}

/// Plain text from a shell, with terminal control codes removed.
class TerminalText {
  static const maxLength = 60000;

  String _text = '';
  String _pending = '';

  String get text => _text;

  void clear() {
    _text = '';
    _pending = '';
  }

  void add(String chunk) {
    var input = _pending + chunk;
    _pending = '';
    final escape = input.lastIndexOf('\x1b');
    if (escape >= 0 &&
        input.length - escape < 256 &&
        !_completeEscape(input.substring(escape))) {
      _pending = input.substring(escape);
      input = input.substring(0, escape);
    }
    input = input
        .replaceAll(RegExp(r'\x1b\][^\x07\x1b]*(\x07|\x1b\\)'), '')
        .replaceAll(RegExp(r'\x1b\[[0-?]*[ -/]*[@-~]'), '')
        .replaceAll(RegExp(r'\x1b[@-Z\\-_]'), '');
    final out = StringBuffer();
    var current = _text;
    for (final rune in input.runes) {
      if (rune == 8) {
        current += out.toString();
        out.clear();
        if (current.isNotEmpty && !current.endsWith('\n')) {
          current = current.substring(0, current.length - 1);
        }
      } else if (rune == 10 || rune == 9 || rune >= 32) {
        out.writeCharCode(rune);
      }
    }
    current += out.toString();
    if (current.length > maxLength) {
      current = current.substring(current.length - maxLength);
    }
    _text = current;
  }

  bool _completeEscape(String tail) {
    if (tail.length < 2) return false;
    if (tail[1] == '[') {
      return RegExp(r'^\x1b\[[0-?]*[ -/]*[@-~]').hasMatch(tail);
    }
    if (tail[1] == ']') return tail.contains('\x07');
    return true;
  }
}
