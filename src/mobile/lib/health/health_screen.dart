import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../theme.dart';
import 'parts_health.dart';

/// The icon for a machine part, shared by the Health and Logs tabs.
IconData partIcon(String name) => switch (name) {
  'display' => Icons.monitor,
  'speaker' => Icons.speaker,
  'button' => Icons.radio_button_checked,
  'camera' => Icons.videocam,
  'mic' => Icons.mic,
  'servo' => Icons.precision_manufacturing,
  _ => Icons.memory,
};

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
  final _cache = AppCache.instance;
  String _savedAddress = '';
  Uri? _machine;
  PartsReport? _report;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload(force: false);
  }

  Future<void> _reload({bool force = true}) async {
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
            ? 'Connect to the machine on the Live tab first.'
            : 'The saved machine address cannot be used.';
      });
      return;
    }
    if (!force) {
      final known = await _cache.read(machine, 'health', PartsReport.fromJson);
      if (!mounted) return;
      if (known != null && known.fresh) {
        setState(() {
          _savedAddress = saved;
          _machine = machine;
          _report = known.value;
          _loading = false;
        });
        return;
      }
    }
    try {
      final load = widget.loadParts ?? fetchPartsHealth;
      final report = await load(machine);
      _cache.write(machine, 'health', report.toJson());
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
        flexibleSpace: const WoodBar(),
        title: const Text('Health'),
        actions: [
          IconButton(
            tooltip: 'Run the Health Check Again',
            onPressed: _loading ? null : _reload,
            icon: const PixelIcon(Icons.refresh),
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
            leading: const PixelIcon(Icons.cancel, color: Pixel.red),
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
      padding: const EdgeInsets.all(12),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Tap a part to see its logs.'),
        ),
        for (final part in parts)
          PixelTile(
            border: part.ok ? Pixel.border : Pixel.red,
            child: ListTile(
              key: Key('health-${part.name}'),
              leading: PixelIcon(
                partIcon(part.name),
                key: Key('health-icon-${part.name}'),
                color: Pixel.goldLight,
                size: 32,
              ),
              title: Text(titleCase(part.name)),
              subtitle: Text(part.detail),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PixelIcon(
                    part.ok ? Icons.check_circle : Icons.cancel,
                    color: part.ok ? Pixel.green : Pixel.red,
                  ),
                  const SizedBox(width: 8),
                  const PixelIcon(Icons.chevron_right),
                ],
              ),
              onTap: () => _onPartTap(part),
            ),
          ),
      ],
    );
  }
}
