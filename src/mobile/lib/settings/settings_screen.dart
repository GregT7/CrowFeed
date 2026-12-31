import 'dart:async';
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
import 'presets.dart';
import 'setting_help.dart';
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
    this.saveStock = saveMachineStock,
    this.restartGame = restartMachine,
    this.restartPoll = const Duration(seconds: 1),
    this.loadCameras = fetchCameras,
    this.onDefaultView,
  });

  final Future<MachineSettings> Function(Uri machine) loadSettings;
  final Future<MachineSettings> Function(Uri machine, MachineSettings settings)
  saveSettings;
  final Future<MachineStock> Function(Uri machine) loadStock;
  final Future<MachineStock> Function(Uri machine, Map<String, int> stock)
  saveStock;
  final Future<void> Function(Uri machine) restartGame;
  final Future<CameraList> Function(Uri machine) loadCameras;

  /// How often to check whether the machine is back after a restart.
  final Duration restartPoll;

  /// Called when the operator saves a new Default Main View.
  final ValueChanged<String>? onDefaultView;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

const _statusTime = Duration(seconds: 4);
const _restartTries = 90;

final _secondsFormatter = TextInputFormatter.withFunction((before, after) {
  return RegExp(r'^\d*([.,]\d{0,3})?$').hasMatch(after.text) ? after : before;
});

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
  final _stockFields = {
    for (final food in knownFoods) food: TextEditingController(),
  };

  String _savedAddress = '';
  MachineSettings? _settings;
  MachineSettings? _savedSettings;
  MachineStock? _stock;
  OperatorSecrets _savedSecrets = const OperatorSecrets();
  String _defaultView = 'display';
  String _savedDefaultView = 'display';
  List<MachineCamera> _views = const [];
  String? _error;
  String? _status;
  Timer? _statusTimer;
  bool _loading = true;
  bool _saving = false;
  bool _restarting = false;
  bool _restartAfterSave = false;
  bool _hidePassword = true;
  bool _hideSshKey = true;
  bool _wasModified = false;

  List<TextEditingController> get _controllers => [
    _winRate,
    _cutoff,
    _rolls,
    _ssid,
    _password,
    _sshKey,
    ..._options.values,
    ..._stockFields.values,
  ];

  @override
  void initState() {
    super.initState();
    for (final controller in _controllers) {
      controller.addListener(_typed);
    }
    _loadPhone();
    _reload(force: false);
  }

  void _typed() {
    if (mounted) setState(() {});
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
    _statusTimer?.cancel();
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _showStatus(String? status) {
    _statusTimer?.cancel();
    _statusTimer = null;
    if (status != null) {
      _statusTimer = Timer(_statusTime, () {
        if (mounted) setState(() => _status = null);
      });
    }
    setState(() => _status = status);
  }

  OperatorSecrets get _secrets => OperatorSecrets(
    wifiSsid: _ssid.text.trim(),
    wifiPassword: _password.text,
    sshPrivateKey: _sshKey.text.trim(),
  );

  /// Whether anything differs from the values last loaded or saved.
  bool get _modified {
    final secrets = _secrets;
    if (_defaultView != _savedDefaultView ||
        secrets.wifiSsid != _savedSecrets.wifiSsid ||
        secrets.wifiPassword != _savedSecrets.wifiPassword ||
        secrets.sshPrivateKey != _savedSecrets.sshPrivateKey) {
      return true;
    }
    final now = _settings;
    final saved = _savedSettings;
    if (now == null || saved == null) return false;
    bool differs(TextEditingController controller, int value) =>
        int.tryParse(controller.text.trim()) != value;
    if (differs(_winRate, saved.winRate.round()) ||
        differs(_cutoff, saved.totalRewardCutoff) ||
        differs(_rolls, saved.rollLimit)) {
      return true;
    }
    if (now.winHorizontal != saved.winHorizontal ||
        now.winVertical != saved.winVertical ||
        now.winDiagonal != saved.winDiagonal ||
        now.mute != saved.mute ||
        now.buttonAction != saved.buttonAction ||
        now.payFood != saved.payFood ||
        now.playStart != saved.playStart ||
        now.playCount != saved.playCount ||
        now.playEnd != saved.playEnd ||
        now.foods.length != saved.foods.length ||
        !now.foods.every(saved.foods.contains) ||
        soundFlags.any((key) => now.sounds[key] != saved.sounds[key])) {
      return true;
    }
    for (final option in machineOptions) {
      final value = saved.machine[option.key];
      if (value != null && option.parse(_options[option.key]!.text) != value) {
        return true;
      }
    }
    final stock = _stock;
    if (stock != null) {
      for (final food in knownFoods) {
        if (int.tryParse(_stockFields[food]!.text.trim()) != stock.of(food)) {
          return true;
        }
      }
    }
    return false;
  }

  bool get _canRestart =>
      _settings != null && machineUri(_savedAddress) != null;

  bool get _wantsRestart => _restartAfterSave && _canRestart;

  Future<void> _reload({bool force = true}) async {
    _statusTimer?.cancel();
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
        _settings = _savedSettings = null;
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
    if (force || views == null || !views.fresh) _loadViews(machine);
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
        _settings = _savedSettings = null;
        _loading = false;
        _error =
            "Can't reach the machine. Check that CrowFeed is running and that "
            'this phone is on the same Wi-Fi.';
      });
    }
  }

  Future<void> _loadViews(Uri machine) async {
    try {
      final views = await widget.loadCameras(machine);
      _cache.write(machine, 'cameras', views.toJson());
      if (!mounted || views.cameras.isEmpty) return;
      setState(() => _views = views.cameras);
    } catch (_) {
      // Keep the views this machine last reported.
    }
  }

  Future<void> _loadStock(Uri machine) async {
    try {
      final stock = await widget.loadStock(machine);
      if (!mounted) return;
      for (final food in knownFoods) {
        _stockFields[food]!.text = '${stock.of(food)}';
      }
      setState(() => _stock = stock);
    } catch (_) {
      // Older machines have no /stock; the sliders keep a fixed range.
    }
  }

  void _show(MachineSettings settings) {
    _settings = _savedSettings = settings;
    _winRate.text = '${settings.winRate.round()}';
    _cutoff.text = '${settings.totalRewardCutoff}';
    _rolls.text = '${settings.rollLimit}';
    for (final option in machineOptions) {
      final value = settings.machine[option.key];
      if (value != null) _options[option.key]!.text = option.format(value);
    }
    _settings = _savedSettings = settings.copyWith(
      mode: matchMode(_withForm(settings)),
    );
    setState(() {
      _loading = false;
      _error = null;
    });
  }

  MachineSettings _withForm(MachineSettings current) {
    final machine = Map<String, int>.from(current.machine);
    for (final option in machineOptions) {
      final parsed = option.parse(_options[option.key]!.text);
      if (parsed != null) machine[option.key] = parsed;
    }
    return current.copyWith(
      winRate: int.tryParse(_winRate.text.trim()) ?? current.winRate,
      totalRewardCutoff:
          int.tryParse(_cutoff.text.trim()) ?? current.totalRewardCutoff,
      rollLimit: int.tryParse(_rolls.text.trim()) ?? current.rollLimit,
      machine: machine,
    );
  }

  void _applyPreset(String mode) {
    final current = _settings;
    if (current == null || mode == 'custom' || _saving) return;
    final next = applyPreset(current, mode);
    _winRate.text = '${next.winRate.round()}';
    _cutoff.text = '${next.totalRewardCutoff}';
    _rolls.text = '${next.rollLimit}';
    for (final option in timingOptions) {
      final value = next.machine[option.key];
      if (value != null) _options[option.key]!.text = option.format(value);
    }
    setState(() => _settings = next);
  }

  void _edit(MachineSettings next) {
    setState(() => _settings = next.copyWith(mode: matchMode(next)));
  }

  int _cutoffMax(MachineSettings settings) {
    final stock = _stock;
    final stockMax = stock == null
        ? max(100, settings.totalRewardCutoff)
        : max(1, stock.totalRewards + stock.left(settings.foods));
    // A cutoff already saved or filled by a preset stays valid when stock is low.
    return max(
      stockMax,
      max(settings.totalRewardCutoff, _savedSettings?.totalRewardCutoff ?? 0),
    );
  }

  int _rollsMax(MachineSettings settings) {
    final stock = _stock;
    final stockMax = stock == null
        ? max(100, settings.rollLimit)
        : max(1, stock.left(settings.foods));
    return max(
      stockMax,
      max(settings.rollLimit, _savedSettings?.rollLimit ?? 0),
    );
  }

  Future<bool> _confirmRestart() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => PixelDialog(
        title: const Text('Restart Game?'),
        content: const Text(
          'Your settings will be saved and the game will restart. '
          'It will pick up where it left off.',
        ),
        accent: Pixel.orange,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restart'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Waits for the machine to come back and returns its settings.
  Future<MachineSettings?> _awaitRestart(Uri machine) async {
    for (var attempt = 0; attempt < _restartTries; attempt++) {
      await Future<void>.delayed(widget.restartPoll);
      if (!mounted) return null;
      try {
        return await widget.loadSettings(machine);
      } on Exception {
        // Still restarting.
      }
    }
    return null;
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final machine = machineUri(_savedAddress);
    final current = _settings;
    final secrets = _secrets;
    final restart = _wantsRestart;
    _showStatus(null);
    setState(() => _error = null);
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
      if (current.foods.isEmpty) {
        setState(() => _error = 'Pick at least one food.');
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
        final value = option.parse(_options[option.key]!.text);
        if (value == null ||
            (value != before && (value < option.min || value > option.max))) {
          setState(
            () => _error =
                '${option.label} must be from ${option.format(option.min)} '
                'to ${option.format(option.max)}.',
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
      next = next.copyWith(mode: matchMode(next));
      final stock = _stock;
      if (stock != null) {
        for (final food in knownFoods) {
          final count = int.tryParse(_stockFields[food]!.text.trim());
          if (count == null || count < 0) {
            setState(
              () => _error = '${titleCase(food)} stock must be 0 or more.',
            );
            return;
          }
        }
      }
    }

    if (restart) {
      if (!await _confirmRestart() || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      if (next != null && machine != null) {
        final saved = await widget.saveSettings(machine, next);
        _cache.write(machine, 'settings', saved.toJson());
        if (!mounted) return;
        _show(saved);
        final stock = _stock;
        if (stock != null) {
          // Only edited foods, so the others keep their loaded amounts.
          final counts = {
            for (final food in knownFoods)
              if (int.parse(_stockFields[food]!.text.trim()) != stock.of(food))
                food: int.parse(_stockFields[food]!.text.trim()),
          };
          if (counts.isNotEmpty) {
            final updated = await widget.saveStock(machine, counts);
            if (!mounted) return;
            for (final food in knownFoods) {
              _stockFields[food]!.text = '${updated.of(food)}';
            }
            setState(() => _stock = updated);
          }
        }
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
      if (!mounted) return;
      if (restart && machine != null) {
        await _restart(machine);
        return;
      }
      _showStatus(status);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is HttpException
            ? error.message
            : "Can't save settings. Check that CrowFeed is running.";
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _restarting = false;
        });
      }
    }
  }

  Future<void> _restart(Uri machine) async {
    setState(() => _restarting = true);
    try {
      await widget.restartGame(machine);
    } on Exception {
      if (!mounted) return;
      setState(
        () => _error = "Settings saved, but the game couldn't be restarted.",
      );
      return;
    }
    if (!mounted) return;
    setState(() => _restartAfterSave = false);
    final settings = await _awaitRestart(machine);
    if (!mounted) return;
    if (settings == null) {
      setState(
        () => _error =
            "The machine hasn't come back yet. Tap Reload to try again.",
      );
      return;
    }
    _cache.write(machine, 'settings', settings.toJson());
    _show(settings);
    _loadStock(machine);
    _showStatus('Settings saved and game restarted.');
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
    _edit(current.copyWith(foods: foods));
  }

  void _toggleRule(WinRule rule, bool on) {
    final current = _settings!;
    _edit(switch (rule) {
      WinRule.horizontal => current.copyWith(winHorizontal: on),
      WinRule.vertical => current.copyWith(winVertical: on),
      WinRule.diagonal => current.copyWith(winDiagonal: on),
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    _wasModified = _modified;
    final canSave = !_saving && !_loading && (_wasModified || _wantsRestart);
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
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
            const SizedBox(height: 12),
            Container(
              key: const Key('save-bar'),
              decoration: const PixelFill(frame: Pixel.edgeLight, width: 3, shadow: true),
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
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (_status != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(_status!),
                    ),
                  if (_restarting)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                          SizedBox(width: 10),
                          Expanded(child: Text('Restarting the game...')),
                        ],
                      ),
                    ),
                  if (_canRestart && !_loading)
                    _checkbox(
                      key: const Key('restart-after-save'),
                      help: SettingHelp.restart,
                      value: _restartAfterSave,
                      onChanged: (on) => setState(() => _restartAfterSave = on),
                    ),
                  FilledButton(
                    key: const Key('save-settings'),
                    onPressed: canSave ? _save : null,
                    child: Text(
                      _restarting
                          ? 'Restarting...'
                          : _saving
                          ? 'Saving...'
                          : 'Save',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _checkbox({
    required Key key,
    required SettingHelp help,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SettingHelpArea(
      help: help,
      child: Row(
        children: [
          Expanded(child: SettingLabel(help)),
          Checkbox(
            key: key,
            value: value,
            visualDensity: VisualDensity.compact,
            onChanged: _saving ? null : (on) => onChanged(on ?? false),
          ),
        ],
      ),
    );
  }

  List<Widget> _machineSections(MachineSettings settings) {
    return [
      PixelPanel(
        title: 'Game',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SettingLabel(SettingHelp.mode, text: 'Preset'),
            const SizedBox(height: 4),
            PixelDropdown<String>(
              key: ValueKey('preset:${matchMode(_withForm(settings))}'),
              value: matchMode(_withForm(settings)),
              options: [
                for (final name in presetNames)
                  PixelOption(
                    name,
                    presetLabel(name),
                    icon: presetStyle(name).$1,
                    color: presetStyle(name).$2,
                  ),
              ],
              onChanged: _saving ? null : _applyPreset,
            ),
            const SizedBox(height: 10),
            const Text(
              'About Each Preset',
              style: TextStyle(fontSize: 16, color: Pixel.muted),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final name in presetNames) PresetChip(name)],
            ),
            const SizedBox(height: 12),
            _slider(
              help: SettingHelp.winRate,
              controller: _winRate,
              min: 0,
              max: 100,
              onChanged: (value) =>
                  _settings = _settings!.copyWith(winRate: value),
            ),
            const SizedBox(height: 12),
            const SettingLabel(SettingHelp.buttonAction),
            const SizedBox(height: 4),
            PixelDropdown<String>(
              key: ValueKey('button-action:${settings.buttonAction}'),
              value: settings.buttonAction,
              options: [
                for (final action in buttonActions)
                  PixelOption(
                    action,
                    titleCase(action),
                    icon: actionStyle(action).$1,
                    color: actionStyle(action).$2,
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (action) => _edit(_settings!.copyWith(buttonAction: action)),
            ),
            if (usesPayFood(settings.buttonAction)) ...[
              const SizedBox(height: 12),
              const SettingLabel(SettingHelp.payFood),
              const SizedBox(height: 4),
              PixelDropdown<String>(
                key: ValueKey('pay-food:${settings.payFood}'),
                value: settings.payFood,
                options: [
                  for (final food in knownFoods)
                    PixelOption(food, titleCase(food), food: food),
                ],
                onChanged: _saving
                    ? null
                    : (food) => _edit(_settings!.copyWith(payFood: food)),
              ),
              const SizedBox(height: 6),
              Text(
                settings.buttonAction == 'none'
                    ? 'With None, Pay Food is only the picture on the '
                          'machine screen. $payFoodNote'
                    : payFoodNote,
                key: const Key('pay-food-note'),
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.15,
                  color: Pixel.muted,
                ),
              ),
            ],
            const SizedBox(height: 12),
            _checkbox(
              key: const Key('play-start'),
              help: SettingHelp.playStart,
              value: settings.playStart,
              onChanged: (on) => _edit(_settings!.copyWith(playStart: on)),
            ),
            _checkbox(
              key: const Key('play-count'),
              help: SettingHelp.playCount,
              value: settings.playCount,
              onChanged: (on) => _edit(_settings!.copyWith(playCount: on)),
            ),
            _checkbox(
              key: const Key('play-end'),
              help: SettingHelp.playEnd,
              value: settings.playEnd,
              onChanged: (on) => _edit(_settings!.copyWith(playEnd: on)),
            ),
          ],
        ),
      ),
      PixelPanel(
        title: 'Foods',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SettingLabel(SettingHelp.foods, text: 'Foods On The Reels'),
            const SizedBox(height: 8),
            GridView.count(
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
              help: SettingHelp.rewardCutoff,
              controller: _cutoff,
              min: 1,
              max: _cutoffMax(settings),
              onChanged: (value) =>
                  _edit(_settings!.copyWith(totalRewardCutoff: value)),
            ),
            const SizedBox(height: 12),
            _slider(
              help: SettingHelp.rollLimit,
              controller: _rolls,
              min: 1,
              max: _rollsMax(settings),
              onChanged: (value) =>
                  _edit(_settings!.copyWith(rollLimit: value)),
            ),
            if (_stock != null) ...[
              const Divider(height: 28),
              const Text(
                'Current Stock',
                style: TextStyle(color: Pixel.goldLight),
              ),
              const SizedBox(height: 8),
              for (final food in knownFoods)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      FoodIcon(food, size: 30),
                      const SizedBox(width: 8),
                      Expanded(child: Text(titleCase(food))),
                      SizedBox(
                        width: 72,
                        child: TextField(
                          key: Key('stock-$food'),
                          controller: _stockFields[food],
                          enabled: !_saving,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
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
            ],
          ],
        ),
      ),
      if (timingOptions.any((o) => settings.machine.containsKey(o.key)))
        PixelPanel(
          title: 'Timing',
          child: Column(children: _optionFields(settings, timingOptions)),
        ),
      PixelPanel(
        title: 'Sounds',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final key in soundFlags)
              _checkbox(
                key: Key(key),
                help: SettingHelp.sounds[key]!,
                value: settings.sounds[key] ?? true,
                onChanged: (on) => _edit(
                  _settings!.copyWith(sounds: {..._settings!.sounds, key: on}),
                ),
              ),
          ],
        ),
      ),
      if (settings.mute != null ||
          startupOptions.any((o) => settings.machine.containsKey(o.key)))
        PixelPanel(
          title: 'Machine',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (settings.mute != null)
                _checkbox(
                  key: const Key('mute'),
                  help: SettingHelp.mute,
                  value: settings.mute!,
                  onChanged: (on) =>
                      setState(() => _settings = _settings!.copyWith(mute: on)),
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
    final hasResolution =
        settings.machine.containsKey('display_width') &&
        settings.machine.containsKey('display_height');
    return [
      for (final option in options)
        if (hasResolution && option.key == 'display_width')
          _resolutionField()
        else if (hasResolution && option.key == 'display_height')
          const SizedBox.shrink()
        else if (settings.machine.containsKey(option.key))
          _optionField(option),
    ];
  }

  Widget _optionField(MachineOption option) {
    final help = SettingHelp.options[option.key] ?? SettingHelp.resolution;
    return SettingHelpArea(
      help: help,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: SettingLabel(help, text: option.label)),
            SizedBox(
              width: 100,
              child: TextField(
                key: Key('input-${option.key}'),
                controller: _options[option.key],
                enabled: !_saving,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: option.isTime,
                ),
                inputFormatters: [
                  option.isTime
                      ? _secondsFormatter
                      : FilteringTextInputFormatter.digitsOnly,
                ],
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
    );
  }

  Widget _resolutionField() {
    final width = _options['display_width']!;
    final height = _options['display_height']!;
    final saved = _savedSettings!.machine;
    final original = (saved['display_width']!, saved['display_height']!);
    final picked = (
      int.tryParse(width.text) ?? original.$1,
      int.tryParse(height.text) ?? original.$2,
    );
    final choices = {...displayResolutions, original, picked}.toList()
      ..sort(
        (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
      );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SettingLabel(SettingHelp.resolution),
          const SizedBox(height: 4),
          PixelDropdown<(int, int)>(
            key: ValueKey('resolution:${picked.$1}x${picked.$2}'),
            value: picked,
            options: [
              for (final choice in choices)
                PixelOption(
                  choice,
                  '${choice.$1}x${choice.$2}',
                  icon: Icons.monitor,
                  color: Pixel.teal,
                ),
            ],
            onChanged: _saving
                ? null
                : (choice) => setState(() {
                    width.text = '${choice.$1}';
                    height.text = '${choice.$2}';
                  }),
          ),
        ],
      ),
    );
  }

  Widget _slider({
    required SettingHelp help,
    required TextEditingController controller,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    final value = (int.tryParse(controller.text) ?? min).clamp(min, max);
    return SettingHelpArea(
      help: help,
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    help.title,
                    style: const TextStyle(fontSize: 18, height: 1),
                  ),
                ),
                SettingInfo(help),
              ],
            ),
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
              key: Key('input-${help.title}'),
              controller: controller,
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
              onChanged: (text) {
                final typed = int.tryParse(text);
                if (typed == null) return;
                setState(() => onChanged(typed.clamp(min, max)));
              },
            ),
          ),
        ],
      ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SettingLabel(SettingHelp.defaultView),
          const SizedBox(height: 4),
          PixelDropdown<String>(
            key: ValueKey('default-view:$_defaultView'),
            value: _defaultView,
            options: [
              for (final view in views)
                PixelOption(
                  view.id,
                  view.label,
                  icon: view.id == 'display' ? Icons.monitor : Icons.videocam,
                  color: Pixel.accentFor(view.label),
                ),
            ],
            onChanged: _saving || _views.isEmpty
                ? null
                : (id) => setState(() => _defaultView = id),
          ),
          if (_views.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Connect to the machine to see its views.',
                style: TextStyle(fontSize: 15, color: Pixel.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _secretField(SettingHelp help, Widget field) {
    return SettingHelpArea(
      help: help,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: field),
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 4),
            child: SettingInfo(help),
          ),
        ],
      ),
    );
  }

  Widget _networkSection() {
    return PixelPanel(
      title: 'Wi-Fi and SSH',
      child: Column(
        children: [
          _secretField(
            SettingHelp.wifiName,
            TextField(
              controller: _ssid,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Wi-Fi Name',
                helperText: 'Hotspot name, such as CrowFeed',
              ),
            ),
          ),
          const SizedBox(height: 16),
          _secretField(
            SettingHelp.wifiPassword,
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
                  onPressed: () =>
                      setState(() => _hidePassword = !_hidePassword),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _secretField(
            SettingHelp.sshKey,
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
