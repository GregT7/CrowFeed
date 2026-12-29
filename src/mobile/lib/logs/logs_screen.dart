import 'package:material_ui/material_ui.dart';

import '../demo/dummy_data.dart';

/// Filterable dummy logs so the phone can show events without the Pi.
class LogsScreen extends StatefulWidget {
  const LogsScreen({super.key});

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  static const _eventTypes = <String>[
    '',
    'session_start',
    'round_win',
    'round_lose',
    'dispense',
    'locked_press',
  ];

  final _text = TextEditingController();
  String _eventType = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  List<DummyLogEvent> get _filtered {
    final needle = _text.text.trim().toLowerCase();
    return dummyLogs.where((event) {
      if (_eventType.isNotEmpty && event.eventType != _eventType) return false;
      if (needle.isEmpty) return true;
      return event.summary.toLowerCase().contains(needle) ||
          event.eventType.toLowerCase().contains(needle);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final events = _filtered;
    return Scaffold(
      appBar: AppBar(title: const Text('Logs')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Dummy data. The Pi is not required for this screen.'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Machine stats',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Text('Temperature: ${dummyTemperatureC.toStringAsFixed(1)} C'),
                  Text('Free memory: $dummyFreeMemoryMb MB'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _eventType,
            isExpanded: true,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Event type',
            ),
            items: [
              for (final type in _eventTypes)
                DropdownMenuItem(
                  value: type,
                  child: Text(type.isEmpty ? 'All' : type),
                ),
            ],
            onChanged: (value) => setState(() => _eventType = value ?? ''),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Text',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (events.isEmpty) const Text('No events match those filters.'),
          for (final event in events)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(event.summary),
              subtitle: Text('${event.timestamp}  ${event.eventType}'),
            ),
        ],
      ),
    );
  }
}
