import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../live_view/cameras.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../terminal/terminal_screen.dart';
import '../theme.dart';
import 'machine_settings.dart';
import 'operator_store.dart';
import 'winning_rules.dart';

/// Machine game settings, passworded Wi-Fi, and the operator SSH private key.
///
/// Stories US-L08 and US-L10 in `spec/stories.md`.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.loadSettings = loadMachineSettings,
    this.saveSettings = saveMachineSettings,
    this.loadStock = loadMachineStock,
    this.onDefaultView,
  });

  final Future<MachineSettings> Function(Uri machine) loadSettings;
  final Future<MachineSettings> Function(Uri machine, MachineSettings settings)
  saveSettings;
  final Future<MachineStock> Function(Uri machine) loadStock;

  /// Called when the operator saves a new Default Main View.
  final ValueChanged<String>? onDefaultView;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _cache = AppCache.instance;
  final _winRate = TextEditingController();
  final _cutoff = TextEditingController();
  final _rolls = TextEditingController();
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final _sshKey = TextEditingController();
  final _options = {
    for (final option in machineOptions) option.key: TextEditingController(),
  };

  String _savedAddress = '';
  MachineSettings? _settings;
  MachineStock? _stock;
  OperatorSecrets _savedSecrets = const OperatorSecrets();
  String _defaultView = 'display';
  String _savedDefaultView = 'display';
  List<MachineCamera> _views = knownViews;
  String? _error;
  String? _status;
  bool _loading = true;
  bool _saving = false;
  bool _hidePassword = true;
  bool _hideSshKey = true;

  @override
  void initState() {
    super.initState();
    _loadPhone();
    _reload(force: false);
  }

  Future<void> _loadPhone() async {
    final saved = await loadOperatorSecrets();
    final view = await loadDefaultView();
    if (!mounted) return;
    setState(() {
      _savedSecrets = saved;
      if (_ssid.text.isEmpty) _ssid.text = saved.wifiSsid;
      if (_password.text.isEmpty) _password.text = saved.wifiPassword;
      if (_sshKey.text.isEmpty) _sshKey.text = saved.sshPrivateKey;
      _defaultView = _savedDefaultView = view;
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _winRate,
      _cutoff,
      _rolls,
      _ssid,
      _password,
      _sshKey,
      ..._options.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _reload({bool force = true}) async {
    setState(() {
      _loading = true;
      _error = null;
      _status = null;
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
            ? 'Connect to the machine on the Live tab first.'
            : 'The saved machine address cannot be used.';
      });
      return;
    }
    final views = await _cache.read(machine, 'cameras', CameraList.fromJson);
    if (!mounted) return;
    if (views != null && views.value.cameras.isNotEmpty) {
      _views = views.value.cameras;
    }
    _loadStock(machine);
    if (!force) {
      final known = await _cache.read(
        machine,
        'settings',
        MachineSettings.fromJson,
      );
      if (!mounted) return;
      if (known != null && known.fresh) {
        _show(known.value);
        return;
      }
    }
    try {
      final settings = await widget.loadSettings(machine);
      _cache.write(machine, 'settings', settings.toJson());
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

  Future<void> _loadStock(Uri machine) async {
    try {
      final stock = await widget.loadStock(machine);
      if (!mounted) return;
      setState(() => _stock = stock);
    } catch (_) {
      // Older machines have no /stock; the sliders keep a fixed range.
    }
  }

  void _show(MachineSettings settings) {
    _winRate.text = '${settings.winRate.round()}';
    _cutoff.text = '${settings.totalRewardCutoff}';
    _rolls.text = '${settings.rollLimit}';
    for (final entry in settings.machine.entries) {
      _options[entry.key]?.text = '${entry.value}';
    }
    setState(() {
      _settings = settings;
      _loading = false;
      _error = null;
    });
  }

  int _cutoffMax(MachineSettings settings) {
    final stock = _stock;
    if (stock == null) return max(100, settings.totalRewardCutoff);
    return max(1, stock.totalRewards + stock.left(settings.foods));
  }

  int _rollsMax(MachineSettings settings) {
    final stock = _stock;
    if (stock == null) return max(100, settings.rollLimit);
    return max(1, stock.left(settings.foods));
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final machine = machineUri(_savedAddress);
    final current = _settings;
    final secrets = OperatorSecrets(
      wifiSsid: _ssid.text.trim(),
      wifiPassword: _password.text,
      sshPrivateKey: _sshKey.text.trim(),
    );
    setState(() {
      _error = null;
      _status = null;
    });
    if (secrets.wifiPassword.isNotEmpty && secrets.wifiPassword.length < 8) {
      setState(() => _error = 'Wi-Fi Password must be at least 8 characters.');
      return;
    }
    MachineSettings? next;
    if (current != null && machine != null) {
      final winRate = int.tryParse(_winRate.text.trim());
      final cutoff = int.tryParse(_cutoff.text.trim());
      final rolls = int.tryParse(_rolls.text.trim());
      if (winRate == null || winRate < 0 || winRate > 100) {
        setState(() => _error = 'Win Rate must be from 0 to 100.');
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
      final cutoffMax = _cutoffMax(current);
      final rollsMax = _rollsMax(current);
      if (cutoff == null || cutoff < 1 || cutoff > cutoffMax) {
        setState(() => _error = 'Reward Cutoff must be from 1 to $cutoffMax.');
        return;
      }
      if (rolls == null || rolls < 1 || rolls > rollsMax) {
        setState(() => _error = 'Roll Limit must be from 1 to $rollsMax.');
        return;
      }
      final options = <String, int>{};
      for (final option in machineOptions) {
        final before = current.machine[option.key];
        if (before == null) continue;
        final value = int.tryParse(_options[option.key]!.text.trim());
        if (value == null ||
            (value != before && (value < option.min || value > option.max))) {
          setState(
            () => _error =
                '${option.label} must be from ${option.min} to ${option.max}.',
          );
          return;
        }
        options[option.key] = value;
      }
      next = current.copyWith(
        winRate: winRate,
        totalRewardCutoff: cutoff,
        rollLimit: rolls,
        machine: options,
      );
    }

    setState(() => _saving = true);
    try {
      if (next != null && machine != null) {
        final saved = await widget.saveSettings(machine, next);
        _cache.write(machine, 'settings', saved.toJson());
        if (!mounted) return;
        _show(saved);
      }
      await saveDefaultView(_defaultView);
      if (_defaultView != _savedDefaultView) {
        _savedDefaultView = _defaultView;
        widget.onDefaultView?.call(_defaultView);
      }
      await saveOperatorSecrets(secrets);
      final wifiChanged =
          secrets.wifiSsid != _savedSecrets.wifiSsid ||
          secrets.wifiPassword != _savedSecrets.wifiPassword;
      _savedSecrets = secrets;
      var status = 'Settings saved.';
      if (wifiChanged &&
          machine != null &&
          secrets.wifiSsid.isNotEmpty &&
          secrets.wifiPassword.isNotEmpty) {
        try {
          await _applyHotspot(machine, secrets.wifiSsid, secrets.wifiPassword);
          status = 'Settings saved and Wi-Fi sent to the machine.';
        } catch (_) {
          status =
              'Settings saved. The machine did not take the Wi-Fi settings.';
        }
      }
      if (mounted) setState(() => _status = status);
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
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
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

  void _toggleFood(String food) {
    final current = _settings;
    if (current == null) return;
    final foods = [
      for (final known in knownFoods)
        if (known == food
            ? !current.foods.contains(known)
            : current.foods.contains(known))
          known,
    ];
    setState(() => _settings = current.copyWith(foods: foods));
  }

  void _toggleRule(WinRule rule, bool on) {
    final current = _settings!;
    setState(() {
      _settings = switch (rule) {
        WinRule.horizontal => current.copyWith(winHorizontal: on),
        WinRule.vertical => current.copyWith(winVertical: on),
        WinRule.diagonal => current.copyWith(winDiagonal: on),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const WoodBar(),
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            onPressed: _loading || _saving ? null : _reload,
            icon: const PixelIcon(Icons.refresh),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (settings == null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  _error ?? 'No settings.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              ..._machineSections(settings),
            _liveSection(),
            _networkSection(),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const WoodDecoration(frame: Pixel.gold, width: 3),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null && settings != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_status!),
              ),
            FilledButton(
              onPressed: _saving || _loading ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _machineSections(MachineSettings settings) {
    return [
      PixelPanel(
        title: 'Game',
        child: _slider(
          label: 'Win Rate',
          controller: _winRate,
          min: 0,
          max: 100,
          onChanged: (value) => _settings = _settings!.copyWith(winRate: value),
        ),
      ),
      PixelPanel(
        title: 'Foods',
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.4,
          children: [
            for (final food in knownFoods)
              PixelToggle(
                key: Key('food-$food'),
                on: settings.foods.contains(food),
                onTap: _saving ? null : () => _toggleFood(food),
                child: Row(
                  children: [
                    Opacity(
                      opacity: settings.foods.contains(food) ? 1 : 0.35,
                      child: FoodIcon(food, size: 32),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(titleCase(food)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      PixelPanel(
        title: 'Winning Rules',
        child: WinningRules(
          enabled: {
            if (settings.winHorizontal) WinRule.horizontal,
            if (settings.winVertical) WinRule.vertical,
            if (settings.winDiagonal) WinRule.diagonal,
          },
          foods: settings.foods,
          onToggle: _saving ? null : _toggleRule,
        ),
      ),
      PixelPanel(
        title: 'Session Limits',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _slider(
              label: 'Reward Cutoff',
              controller: _cutoff,
              min: 1,
              max: _cutoffMax(settings),
              onChanged: (value) =>
                  _settings = _settings!.copyWith(totalRewardCutoff: value),
            ),
            const SizedBox(height: 12),
            _slider(
              label: 'Roll Limit',
              controller: _rolls,
              min: 1,
              max: _rollsMax(settings),
              onChanged: (value) =>
                  _settings = _settings!.copyWith(rollLimit: value),
            ),
            if (_stock != null) ...[
              const Divider(height: 28),
              const Text(
                'Current Stock',
                style: TextStyle(color: Pixel.goldLight),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final food in knownFoods)
                    Semantics(
                      label: '${titleCase(food)} ${_stock!.of(food)}',
                      excludeSemantics: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FoodIcon(food, size: 30),
                          const SizedBox(width: 4),
                          Text(
                            '${_stock!.of(food)}',
                            style: TextStyle(
                              fontSize: 20,
                              color: _stock!.of(food) == 0
                                  ? Pixel.red
                                  : Pixel.cream,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      if (timingOptions.any((o) => settings.machine.containsKey(o.key)))
        PixelPanel(
          title: 'Timing',
          child: Column(children: _optionFields(settings, timingOptions)),
        ),
      if (settings.mute != null ||
          startupOptions.any((o) => settings.machine.containsKey(o.key)))
        PixelPanel(
          title: 'Machine',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (settings.mute != null)
                CheckboxListTile(
                  key: const Key('mute'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mute Sound'),
                  value: settings.mute,
                  onChanged: _saving
                      ? null
                      : (on) => setState(
                          () => _settings = _settings!.copyWith(mute: on),
                        ),
                ),
              if (startupOptions.any(
                (o) => settings.machine.containsKey(o.key),
              )) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'These take effect after the machine restarts.',
                    style: TextStyle(color: Pixel.muted),
                  ),
                ),
                ..._optionFields(settings, startupOptions),
              ],
            ],
          ),
        ),
    ];
  }

  List<Widget> _optionFields(
    MachineSettings settings,
    List<MachineOption> options,
  ) {
    return [
      for (final option in options)
        if (settings.machine.containsKey(option.key))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    option.label,
                    style: const TextStyle(fontSize: 18, height: 1),
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: TextField(
                    key: Key('input-${option.key}'),
                    controller: _options[option.key],
                    enabled: !_saving,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
    ];
  }

  Widget _slider({
    required String label,
    required TextEditingController controller,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    final value = (int.tryParse(controller.text) ?? min).clamp(min, max);
    return Row(
      children: [
        SizedBox(
          width: 76,
          child: Text(label, style: const TextStyle(fontSize: 18, height: 1)),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max > min ? max - min : null,
            label: '$value',
            onChanged: _saving || max <= min
                ? null
                : (picked) => setState(() {
                    controller.text = '${picked.round()}';
                    onChanged(picked.round());
                  }),
          ),
        ),
        SizedBox(
          width: 56,
          child: TextField(
            key: Key('input-$label'),
            controller: controller,
            enabled: !_saving,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            ),
            onChanged: (text) {
              final typed = int.tryParse(text);
              if (typed == null) return;
              setState(() => onChanged(typed.clamp(min, max)));
            },
          ),
        ),
      ],
    );
  }

  Widget _liveSection() {
    final views = [
      ..._views,
      if (!_views.any((view) => view.id == _defaultView))
        MachineCamera(id: _defaultView, name: _defaultView),
    ];
    return PixelPanel(
      title: 'Live View',
      child: DropdownButtonFormField<String>(
        icon: const PixelIcon(Icons.arrow_drop_down),
        borderRadius: BorderRadius.zero,
        key: ValueKey('default-view:$_defaultView'),
        initialValue: _defaultView,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Default Main View'),
        items: [
          for (final view in views)
            DropdownMenuItem(value: view.id, child: Text(view.label)),
        ],
        onChanged: _saving
            ? null
            : (id) => setState(() => _defaultView = id ?? _defaultView),
      ),
    );
  }

  Widget _networkSection() {
    return PixelPanel(
      title: 'Wi-Fi and SSH',
      child: Column(
        children: [
          TextField(
            controller: _ssid,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Wi-Fi Name',
              helperText: 'Hotspot name, such as CrowFeed',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: _hidePassword,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Wi-Fi Password',
              helperText: 'Stored on this phone. At least 8 characters.',
              suffixIcon: IconButton(
                tooltip: _hidePassword ? 'Show Password' : 'Hide Password',
                icon: PixelIcon(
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
              labelText: 'SSH Private Key',
              helperText: 'Paste a new operator key. It stays on this phone.',
              suffixIcon: IconButton(
                tooltip: _hideSshKey ? 'Show Key' : 'Hide Key',
                icon: PixelIcon(
                  _hideSshKey ? Icons.visibility : Icons.visibility_off,
                ),
                onPressed: () => setState(() => _hideSshKey = !_hideSshKey),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) =>
                      TerminalScreen(privateKey: _sshKey.text),
                ),
              ),
              icon: const PixelIcon(Icons.terminal),
              label: const Text('Open SSH Terminal'),
            ),
          ),
        ],
      ),
    );
  }
}
