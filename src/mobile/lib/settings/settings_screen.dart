import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'machine_settings.dart';
import 'operator_store.dart';

/// Machine game settings, passworded Wi-Fi, and the operator SSH private key.
///
/// Stories US-L08 and US-L10 in `spec/stories.md`.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _cutoff = TextEditingController();
  final _rolls = TextEditingController();
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final _sshKey = TextEditingController();

  String _savedAddress = '';
  MachineSettings? _settings;
  String? _error;
  String? _networkStatus;
  bool _loading = true;
  bool _saving = false;
  bool _savingNetwork = false;
  bool _hidePassword = true;
  bool _hideSshKey = true;

  @override
  void initState() {
    super.initState();
    _reload();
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
    _cutoff.dispose();
    _rolls.dispose();
    _ssid.dispose();
    _password.dispose();
    _sshKey.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final address = await loadMachineAddress();
    if (!mounted) return;
    _savedAddress = address;
    final machine = machineUri(address);
    if (machine == null) {
      setState(() {
        _settings = null;
        _loading = false;
        _error = address.trim().isEmpty
            ? 'No machine address is saved. Enter it on the Live view first.'
            : 'The saved machine address cannot be used.';
      });
      return;
    }
    try {
      final settings = await loadMachineSettings(machine);
      if (!mounted) return;
      _show(settings);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _settings = null;
        _loading = false;
        _error =
            "Can't reach the machine. Check that CrowFeed is running and that "
            'this phone is on the same Wi-Fi.';
      });
    }
  }

  void _show(MachineSettings settings) {
    _cutoff.text = '${settings.totalRewardCutoff}';
    _rolls.text = '${settings.rollLimit}';
    setState(() {
      _settings = settings;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _save() async {
    final current = _settings;
    final machine = machineUri(_savedAddress);
    if (current == null || machine == null) return;
    final cutoff = int.tryParse(_cutoff.text.trim());
    final rolls = int.tryParse(_rolls.text.trim());
    if (cutoff == null || cutoff < 1 || rolls == null || rolls < 1) {
      setState(
        () => _error =
            'Cutoff and roll limit must be whole numbers of 1 or more.',
      );
      return;
    }
    if (current.foods.length < 2) {
      setState(() => _error = 'Pick at least two foods.');
      return;
    }
    if (!current.winVertical &&
        !current.winHorizontal &&
        !current.winDiagonal) {
      setState(() => _error = 'Pick at least one winning rule.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await saveMachineSettings(
        machine,
        current.copyWith(totalRewardCutoff: cutoff, rollLimit: rolls),
      );
      if (!mounted) return;
      _show(saved);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is HttpException
            ? error.message
            : "Can't save settings. Check that CrowFeed is running.";
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggleFood(String food, bool selected) {
    final current = _settings;
    if (current == null) return;
    final foods = [...current.foods];
    if (selected) {
      if (!foods.contains(food)) foods.add(food);
    } else {
      foods.remove(food);
    }
    setState(() => _settings = current.copyWith(foods: foods));
  }

  Future<void> _saveNetwork() async {
    final ssid = _ssid.text.trim();
    final password = _password.text;
    final sshKey = _sshKey.text.trim();
    setState(() {
      _savingNetwork = true;
      _networkStatus = null;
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
        message =
            'Saved on this phone and sent the Wi-Fi settings to the machine.';
      } catch (_) {
        message =
            'Saved on this phone. The machine did not take the Wi-Fi settings.';
      }
    }
    if (!mounted) return;
    setState(() {
      _savingNetwork = false;
      _networkStatus = message;
    });
  }

  Future<void> _applyHotspot(Uri machine, String ssid, String password) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        machine.replace(path: '/network/hotspot'),
      );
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
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            onPressed: _loading || _saving ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ..._machineSection(),
          const SizedBox(height: 24),
          Text('Wi-Fi and SSH', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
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
              helperText: 'Paste a new operator key. It stays on this phone.',
              suffixIcon: IconButton(
                tooltip: _hideSshKey ? 'Show key' : 'Hide key',
                icon: Icon(_hideSshKey ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hideSshKey = !_hideSshKey),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _savingNetwork ? null : _saveNetwork,
            child: Text(_savingNetwork ? 'Saving...' : 'Save Wi-Fi and SSH'),
          ),
          if (_networkStatus != null) ...[
            const SizedBox(height: 12),
            Text(_networkStatus!),
          ],
        ],
      ),
    );
  }

  List<Widget> _machineSection() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final settings = _settings;
    if (settings == null) {
      return [
        Text(_error ?? 'No settings.', textAlign: TextAlign.center),
      ];
    }
    return [
      Text('Win rate: ${settings.winRate.round()}'),
      Slider(
        value: settings.winRate.toDouble().clamp(0, 100),
        max: 100,
        divisions: 100,
        label: '${settings.winRate.round()}',
        onChanged: _saving
            ? null
            : (value) => setState(
                () => _settings = settings.copyWith(winRate: value.round()),
              ),
      ),
      const SizedBox(height: 8),
      Text('Foods', style: Theme.of(context).textTheme.titleMedium),
      for (final food in knownFoods)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(food),
          value: settings.foods.contains(food),
          onChanged: _saving
              ? null
              : (value) => _toggleFood(food, value ?? false),
        ),
      Text('Winning rules', style: Theme.of(context).textTheme.titleMedium),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Vertical'),
        value: settings.winVertical,
        onChanged: _saving
            ? null
            : (value) => setState(
                () => _settings = settings.copyWith(winVertical: value),
              ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Horizontal'),
        value: settings.winHorizontal,
        onChanged: _saving
            ? null
            : (value) => setState(
                () => _settings = settings.copyWith(winHorizontal: value),
              ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Diagonal'),
        value: settings.winDiagonal,
        onChanged: _saving
            ? null
            : (value) => setState(
                () => _settings = settings.copyWith(winDiagonal: value),
              ),
      ),
      TextField(
        controller: _cutoff,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          labelText: 'Total reward cutoff',
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _rolls,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          labelText: 'Roll limit',
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 16),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving...' : 'Save'),
      ),
    ];
  }
}
