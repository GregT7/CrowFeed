import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'parts_health.dart';

/// Story US-L13 in `spec/stories.md`.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key, this.loadParts, this.onFilterLogs});

  /// Test hook. The running app uses [fetchPartsHealth].
  final Future<PartsReport> Function(Uri machine)? loadParts;

  /// Opens the logs list filtered to this part.
  final void Function(String part)? onFilterLogs;

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  String _savedAddress = '';
  Uri? _machine;
  PartsReport? _report;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final saved = await loadMachineAddress();
    final machine = machineUri(saved);
    if (!mounted) return;
    if (machine == null) {
      setState(() {
        _savedAddress = saved;
        _machine = null;
        _report = null;
        _loading = false;
        _error = saved.trim().isEmpty
            ? 'Set the machine address on Live view first.'
            : 'The saved machine address cannot be used.';
      });
      return;
    }
    try {
      final load = widget.loadParts ?? fetchPartsHealth;
      final report = await load(machine);
      if (!mounted) return;
      setState(() {
        _savedAddress = saved;
        _machine = machine;
        _report = report;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savedAddress = saved;
        _machine = machine;
        _report = null;
        _loading = false;
        _error = "Can't reach the machine. Tap here to try again.";
      });
    }
  }

  void _onPartTap(PartHealth part) {
    final filter = widget.onFilterLogs;
    if (filter != null) {
      filter(part.name);
      return;
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Health'),
        actions: [
          IconButton(
            tooltip: 'Run the health check again',
            onPressed: _loading ? null : _reload,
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
    final error = _error;
    if (error != null && _report == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.cancel, color: Colors.red),
            title: Text(error),
            subtitle: _machine == null
                ? null
                : Text(_savedAddress.trim().isEmpty ? '' : _savedAddress),
            onTap: _reload,
          ),
        ],
      );
    }
    final parts = _report?.parts ?? const <PartHealth>[];
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('Tap a part icon to filter logs.'),
        ),
        for (final part in parts)
          ListTile(
            key: Key('health-${part.name}'),
            leading: Icon(
              part.ok ? Icons.check_circle : Icons.cancel,
              color: part.ok ? Colors.green : Colors.red,
            ),
            title: Text(part.name),
            subtitle: Text(part.detail),
            onTap: () => _onPartTap(part),
          ),
      ],
    );
  }
}
