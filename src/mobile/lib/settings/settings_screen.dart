import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'operator_store.dart';

/// Passworded machine Wi-Fi and the operator SSH private key.
///
/// Story US-L10 in `spec/stories.md`. Game settings (US-L08) are not on this
/// screen.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final _sshKey = TextEditingController();
  bool _hidePassword = true;
  bool _hideSshKey = true;
  bool _saving = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    loadOperatorSecrets().then((saved) {
      if (!mounted) return;
      setState(() {
        if (_ssid.text.isEmpty) _ssid.text = saved.wifiSsid;
        if (_password.text.isEmpty) _password.text = saved.wifiPassword;
        if (_sshKey.text.isEmpty) _sshKey.text = saved.sshPrivateKey;
      });
    });
  }

  @override
  void dispose() {
    _ssid.dispose();
    _password.dispose();
    _sshKey.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ssid = _ssid.text.trim();
    final password = _password.text;
    final sshKey = _sshKey.text.trim();
    setState(() {
      _saving = true;
      _status = null;
    });
    await saveOperatorSecrets(
      OperatorSecrets(
        wifiSsid: ssid,
        wifiPassword: password,
        sshPrivateKey: sshKey,
      ),
    );
    var message = 'Saved on this phone.';
    final address = await loadMachineAddress();
    final machine = machineUri(address);
    if (machine != null && ssid.isNotEmpty && password.isNotEmpty) {
      try {
        await _applyHotspot(machine, ssid, password);
        message = 'Saved on this phone and sent the Wi-Fi settings to the machine.';
      } catch (_) {
        message =
            'Saved on this phone. The machine did not take the Wi-Fi settings.';
      }
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _status = message;
    });
  }

  Future<void> _applyHotspot(Uri machine, String ssid, String password) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(machine.replace(path: '/network/hotspot'));
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(jsonEncode({'ssid': ssid, 'password': password})),
      );
      final response = await request.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decodeStream(response);
      if (response.statusCode != 200) {
        throw HttpException('hotspot apply failed', uri: machine);
      }
      final payload = jsonDecode(body);
      if (payload is! Map || payload['ok'] != true) {
        throw HttpException('hotspot apply failed', uri: machine);
      }
    } finally {
      client.close(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _ssid,
            autocorrect: false,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Wi-Fi name',
              helperText: 'Hotspot SSID, such as CrowFeed',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: _hidePassword,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Wi-Fi password',
              helperText: 'Stored on this phone. At least 8 characters.',
              suffixIcon: IconButton(
                tooltip: _hidePassword ? 'Show password' : 'Hide password',
                icon: Icon(
                  _hidePassword ? Icons.visibility : Icons.visibility_off,
                ),
                onPressed: () => setState(() => _hidePassword = !_hidePassword),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _sshKey,
            obscureText: _hideSshKey,
            autocorrect: false,
            enableSuggestions: false,
            minLines: _hideSshKey ? 1 : 4,
            maxLines: _hideSshKey ? 1 : 8,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'SSH private key',
              helperText:
                  'Paste a new operator key. It stays on this phone.',
              suffixIcon: IconButton(
                tooltip: _hideSshKey ? 'Show key' : 'Hide key',
                icon: Icon(_hideSshKey ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hideSshKey = !_hideSshKey),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save'),
          ),
          if (_status != null) ...[
            const SizedBox(height: 12),
            Text(_status!),
          ],
        ],
      ),
    );
  }
}
