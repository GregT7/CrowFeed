import 'package:material_ui/material_ui.dart';

import '../live_view/machine_address.dart';

/// Dummy settings the operator can edit on the phone before the Pi is ready.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _address = TextEditingController();
  double _winRate = 75;
  int _cutoff = 40;
  int _rolls = 10;
  bool _diagonal = false;
  final _foods = <String, bool>{
    'peanuts': true,
    'blueberries': true,
    'grapes': true,
    'mealworms': true,
  };

  @override
  void initState() {
    super.initState();
    loadMachineAddress().then((saved) {
      if (mounted && _address.text.isEmpty) _address.text = saved;
    });
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Dummy settings. Values stay on this phone for now.'),
          const SizedBox(height: 16),
          TextField(
            controller: _address,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Machine address',
            ),
            onSubmitted: saveMachineAddress,
          ),
          const SizedBox(height: 16),
          Text('Win rate: ${_winRate.round()}'),
          Slider(
            value: _winRate,
            min: 0,
            max: 100,
            divisions: 20,
            label: '${_winRate.round()}',
            onChanged: (value) => setState(() => _winRate = value),
          ),
          Text('Reward cutoff: $_cutoff'),
          Slider(
            value: _cutoff.toDouble(),
            min: 1,
            max: 40,
            divisions: 39,
            label: '$_cutoff',
            onChanged: (value) => setState(() => _cutoff = value.round()),
          ),
          Text('Roll limit: $_rolls'),
          Slider(
            value: _rolls.toDouble(),
            min: 1,
            max: 20,
            divisions: 19,
            label: '$_rolls',
            onChanged: (value) => setState(() => _rolls = value.round()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Diagonal wins'),
            value: _diagonal,
            onChanged: (value) => setState(() => _diagonal = value),
          ),
          const SizedBox(height: 8),
          Text('Foods', style: Theme.of(context).textTheme.titleSmall),
          for (final food in _foods.keys)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(food),
              value: _foods[food],
              onChanged: (value) {
                if (value != null) setState(() => _foods[food] = value);
              },
            ),
          FilledButton(
            onPressed: () => saveMachineAddress(_address.text.trim()),
            child: const Text('Save address'),
          ),
        ],
      ),
    );
  }
}
