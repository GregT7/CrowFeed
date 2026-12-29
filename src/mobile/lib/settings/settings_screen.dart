import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'machine_settings.dart';

/// Stories US-L08 in `spec/stories.md`.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _cutoff = TextEditingController();
  final _rolls = TextEditingController();

  String _savedAddress = '';
  MachineSettings? _settings;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _cutoff.dispose();
    _rolls.dispose();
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
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final settings = _settings;
    if (settings == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error ?? 'No settings.', textAlign: TextAlign.center),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
      ],
    );
  }
}
