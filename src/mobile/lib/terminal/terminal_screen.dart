import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../settings/operator_store.dart';
import '../theme.dart';
import 'ssh_terminal.dart';

const _userKey = 'ssh_user';

/// An SSH shell on the machine that logs in with the saved private key.
///
/// Story US-L10 in `spec/stories.md`.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, this.privateKey, this.connect = connectSsh});

  /// Key typed in Settings. Falls back to the saved key.
  final String? privateKey;
  final SshConnect connect;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _prefs = SharedPreferencesAsync();
  final _user = TextEditingController(text: 'pi');
  final _passphrase = TextEditingController();
  final _command = TextEditingController();
  final _commandFocus = FocusNode();
  final _scroll = ScrollController();
  final _text = TerminalText();
  final _history = <String>[];

  String _host = '';
  String _key = '';
  String? _error;
  bool _ready = false;
  bool _connecting = false;
  bool _hostChanged = false;
  SshTerminal? _session;
  StreamSubscription<String>? _output;

  String get _hostKey => 'ssh_host_key:$_host';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final machine = machineUri(await loadMachineAddress());
    final typed = widget.privateKey?.trim() ?? '';
    final key = typed.isNotEmpty
        ? typed
        : (await loadOperatorSecrets()).sshPrivateKey;
    final user = await _prefs.getString(_userKey);
    if (!mounted) return;
    setState(() {
      _host = machine?.host ?? '';
      _key = key;
      if (user != null && user.isNotEmpty) _user.text = user;
      _ready = true;
    });
  }

  @override
  void dispose() {
    _output?.cancel();
    _session?.close();
    _user.dispose();
    _passphrase.dispose();
    _command.dispose();
    _commandFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<bool> _checkHost(String type, String fingerprint) async {
    final known = await _prefs.getString(_hostKey);
    if (known != null) {
      _hostChanged = known != fingerprint;
      return !_hostChanged;
    }
    if (!mounted) return false;
    final trusted = await showDialog<bool>(
      context: context,
      builder: (context) => PixelDialog(
        title: const Text('Trust This Machine?'),
        content: Text('First SSH connection to $_host.\n\n$type\n$fingerprint'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Trust'),
          ),
        ],
      ),
    );
    if (trusted != true) return false;
    await _prefs.setString(_hostKey, fingerprint);
    return true;
  }

  Future<void> _connect() async {
    final user = _user.text.trim();
    if (user.isEmpty) {
      setState(() => _error = 'Enter the machine user name.');
      return;
    }
    setState(() {
      _connecting = true;
      _error = null;
      _hostChanged = false;
    });
    await _prefs.setString(_userKey, user);
    try {
      final session = await widget.connect(
        SshLogin(
          host: _host,
          user: user,
          privateKey: _key,
          passphrase: _passphrase.text,
        ),
        _checkHost,
      );
      if (!mounted) {
        session.close();
        return;
      }
      _text.clear();
      _output = session.output.listen((chunk) {
        if (!mounted) return;
        setState(() => _text.add(chunk));
        _scrollToEnd();
      }, onError: (_) {});
      session.done.then((_) {
        if (mounted && identical(_session, session)) {
          _disconnect('The SSH session ended.');
        }
      });
      setState(() {
        _session = session;
        _connecting = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = _hostChanged
            ? "The machine's SSH identity changed. Forget the old identity "
                  'only if you reinstalled the machine.'
            : error is TerminalException
            ? error.message
            : "Couldn't open an SSH session.";
      });
    }
  }

  void _disconnect([String? note]) {
    _output?.cancel();
    _output = null;
    _session?.close();
    setState(() {
      _session = null;
      _error = note;
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _send() {
    final session = _session;
    if (session == null) return;
    final line = _command.text;
    if (line.trim().isNotEmpty) _history.add(line);
    session.send('$line\n');
    _command.clear();
    _commandFocus.requestFocus();
  }

  Future<void> _forgetHost() async {
    await _prefs.remove(_hostKey);
    if (!mounted) return;
    setState(() {
      _hostChanged = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        title: const Text('SSH Terminal'),
        actions: [
          if (session != null)
            IconButton(
              tooltip: 'Disconnect',
              icon: const PixelIcon(Icons.logout),
              onPressed: _disconnect,
            ),
        ],
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : session == null
          ? _login()
          : _shell(session),
    );
  }

  Widget _login() {
    if (_host.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Connect to the machine on the Live tab first.',
          textAlign: TextAlign.center,
        ),
      );
    }
    if (_key.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Add your SSH Private Key in Settings first.',
          textAlign: TextAlign.center,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PixelPanel(
          title: 'Connect to $_host',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _user,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'User Name'),
              ),
              if (needsPassphrase(_key)) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _passphrase,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Key Passphrase',
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _connecting ? null : _connect,
                icon: const PixelIcon(Icons.terminal),
                label: Text(_connecting ? 'Connecting...' : 'Connect'),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
        ],
        if (_hostChanged)
          TextButton(
            onPressed: _forgetHost,
            child: const Text('Forget Old Identity'),
          ),
      ],
    );
  }

  Widget _shell(SshTerminal session) {
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              color: Pixel.field,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.all(10),
                child: SelectableText(
                  _text.text,
                  style: const TextStyle(
                    fontFamily: pixelFont,
                    fontSize: 17,
                    height: 1.25,
                    color: Pixel.cream,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('ssh-command'),
                    controller: _command,
                    focusNode: _commandFocus,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(labelText: 'Command'),
                  ),
                ),
                IconButton(
                  tooltip: 'Last Command',
                  icon: const PixelIcon(Icons.history),
                  onPressed: _history.isEmpty
                      ? null
                      : () => _command.text = _history.last,
                ),
                IconButton(
                  tooltip: 'Stop Command',
                  icon: const PixelIcon(Icons.stop_circle_outlined),
                  onPressed: () => session.send('\x03'),
                ),
                IconButton(
                  tooltip: 'Send',
                  icon: const PixelIcon(Icons.send),
                  onPressed: _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
