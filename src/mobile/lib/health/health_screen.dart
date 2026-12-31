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
  static const _motion = Duration(milliseconds: 250);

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
      // The logs stay in place while the panel folds away.
      setState(() => _openPart = null);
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
      if (!mounted || _openPart != part || limit < _logLimit) return;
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

  void _showLess() {
    setState(() {
      _logLimit = _firstLimit;
      _partLogs = _partLogs.take(_firstLimit).toList();
      _logsLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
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
          PixelTile(
            border: Pixel.red,
            fill: Pixel.failFill,
            child: ListTile(
              leading: const PixelIcon(Icons.cancel, color: Pixel.red),
              title: Text(error),
              subtitle: _machine == null
                  ? null
                  : Text(_savedAddress.trim().isEmpty ? '' : _savedAddress),
              onTap: _reload,
            ),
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
            border: part.ok ? Pixel.edge : Pixel.red,
            fill: part.ok ? Pixel.panel : Pixel.failFill,
            child: ListTile(
              key: Key('health-${part.name}'),
              leading: PixelIcon(
                partIcon(part.name),
                key: Key('health-icon-${part.name}'),
                color: Pixel.goldLight,
                size: 32,
              ),
              title: Text(partTitle(part.name)),
              subtitle: Text(
                part.detail,
                style: part.ok ? null : const TextStyle(color: Pixel.cream),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PixelIcon(
                    part.ok ? Icons.check_circle : Icons.cancel,
                    color: part.ok ? Pixel.green : Pixel.red,
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    key: Key('health-arrow-${part.name}'),
                    turns: _openPart == part.name ? 0.5 : 0,
                    duration: _motion,
                    curve: Curves.easeInOut,
                    child: const PixelIcon(Icons.expand_more),
                  ),
                ],
              ),
              onTap: () => _onPartTap(part),
            ),
          ),
          AnimatedSwitcher(
            duration: _motion,
            switchInCurve: Curves.easeInOut,
            switchOutCurve: Curves.easeInOut,
            transitionBuilder: (child, animation) => SizeTransition(
              sizeFactor: animation,
              alignment: Alignment.topCenter,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: _openPart == part.name
                ? _partLogPanel(part.name)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ],
    );
  }

  Widget _partLogPanel(String part) {
    return Container(
      key: Key('health-logs-$part'),
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      padding: const EdgeInsets.all(8),
      decoration: const PixelFill(fill: Pixel.field, sunken: true),
      child: AnimatedSize(
        duration: _motion,
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_logsLoading) const LinearProgressIndicator(),
            if (!_logsLoading && _partLogs.isEmpty)
              const Text('No logs for this part.'),
            for (final (i, event) in _partLogs.indexed)
              Container(
                color: i.isEven ? Pixel.panel : Pixel.panelAlt,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      children: [
                        Text(
                          formatTimestamp(event.timestamp),
                          style: const TextStyle(
                            fontSize: 15,
                            color: Pixel.muted,
                          ),
                        ),
                        if (event.session != null)
                          Text(
                            'Session ${event.session}',
                            style: const TextStyle(
                              fontSize: 15,
                              color: Pixel.goldLight,
                            ),
                          ),
                      ],
                    ),
                    FoodText(
                      '${titleCase(event.eventType)}'
                      '${event.details.isEmpty ? '' : ' · ${event.details}'}',
                      style: const TextStyle(fontSize: 17),
                    ),
                  ],
                ),
              ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  key: Key('health-expand-$part'),
                  onPressed: _logsLoading
                      ? null
                      : () => _loadPartLogs(part, _logLimit + _moreLimit),
                  child: const Text('Show More Logs'),
                ),
                if (_logLimit > _firstLimit)
                  TextButton(
                    key: Key('health-less-$part'),
                    onPressed: _showLess,
                    child: const Text('Show Less Logs'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
