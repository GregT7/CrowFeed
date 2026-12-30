import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../logs/logs_client.dart';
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

String partTitle(String name) => name == 'pi' ? 'Raspberry Pi' : titleCase(name);

/// Story US-L13 in `spec/stories.md`.
class HealthScreen extends StatefulWidget {
  const HealthScreen({
    super.key,
    this.loadParts,
    this.onFilterLogs,
    this.logsClient,
  });

  /// Test hook. The running app uses [fetchPartsHealth].
  final Future<PartsReport> Function(Uri machine)? loadParts;

  /// Kept so older callers still compile. Part taps stay on Health.
  final void Function(String part)? onFilterLogs;

  /// Loads a part's logs. Tests can pass a stub.
  final LogsClient? logsClient;

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  static const _firstLimit = 5;
  static const _moreLimit = 10;

  final _cache = AppCache.instance;
  String _savedAddress = '';
  Uri? _machine;
  PartsReport? _report;
  String? _error;
  bool _loading = true;
  String? _openPart;
  int _logLimit = _firstLimit;
  List<LogEvent> _partLogs = const [];
  bool _logsLoading = false;
  LogsClient? _logs;
  bool _ownsLogs = false;

  @override
  void initState() {
    super.initState();
    if (widget.logsClient != null) {
      _logs = widget.logsClient;
    } else {
      _logs = LogsClient();
      _ownsLogs = true;
    }
    _reload(force: false);
  }

  @override
  void dispose() {
    if (_ownsLogs) _logs?.close();
    super.dispose();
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
      if (_openPart != null) await _loadPartLogs(_openPart!, _logLimit);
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

  Future<void> _onPartTap(PartHealth part) async {
    if (_openPart == part.name) {
      setState(() {
        _openPart = null;
        _partLogs = const [];
      });
      return;
    }
    setState(() {
      _openPart = part.name;
      _logLimit = _firstLimit;
      _partLogs = const [];
    });
    await _loadPartLogs(part.name, _firstLimit);
  }

  Future<void> _loadPartLogs(String part, int limit) async {
    final machine = _machine;
    final logs = _logs;
    if (machine == null || logs == null) return;
    setState(() => _logsLoading = true);
    try {
      final events = await logs.fetchLogs(
        machine,
        LogQuery(part: part, limit: '$limit'),
      );
      if (!mounted || _openPart != part) return;
      setState(() {
        _partLogs = events;
        _logLimit = limit;
        _logsLoading = false;
      });
    } on Exception {
      if (!mounted || _openPart != part) return;
      setState(() {
        _partLogs = const [];
        _logsLoading = false;
      });
    }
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
        for (final part in parts) ...[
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
              title: Text(partTitle(part.name)),
              subtitle: Text(part.detail),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PixelIcon(
                    part.ok ? Icons.check_circle : Icons.cancel,
                    color: part.ok ? Pixel.green : Pixel.red,
                  ),
                  const SizedBox(width: 8),
                  PixelIcon(
                    _openPart == part.name
                        ? Icons.expand_less
                        : Icons.expand_more,
                  ),
                ],
              ),
              onTap: () => _onPartTap(part),
            ),
          ),
          if (_openPart == part.name) _partLogPanel(part.name),
        ],
      ],
    );
  }

  Widget _partLogPanel(String part) {
    return Padding(
      key: Key('health-logs-$part'),
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_logsLoading) const LinearProgressIndicator(),
          if (!_logsLoading && _partLogs.isEmpty)
            const Text('No logs for this part.'),
          for (final event in _partLogs)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${titleCase(event.eventType)}'
                '${event.details.isEmpty ? '' : ' · ${event.details}'}',
              ),
            ),
          TextButton(
            key: Key('health-expand-$part'),
            onPressed: _logsLoading
                ? null
                : () => _loadPartLogs(part, _logLimit + _moreLimit),
            child: const Text('Show More Logs'),
          ),
        ],
      ),
    );
  }
}
