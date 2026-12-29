import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'logs_client.dart';

/// Story US-L12 and US-L13 in `spec/stories.md`.
class LogsScreen extends StatefulWidget {
  const LogsScreen({
    super.key,
    this.partFilter,
    this.client,
    this.loadAddress,
    this.onClearFilter,
  });

  /// When set, only events for this machine part are shown.
  final String? partFilter;
  final LogsClient? client;
  final Future<String> Function()? loadAddress;
  final VoidCallback? onClearFilter;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  late final LogsClient _client;
  late final bool _ownsClient;

  List<LogEvent> _events = const [];
  String? _error;
  bool _loading = true;

  String get _part => (widget.partFilter ?? '').trim();

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.client == null;
    _client = widget.client ?? LogsClient();
    _reload();
  }

  @override
  void didUpdateWidget(LogsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.partFilter != widget.partFilter) {
      _reload();
    }
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final saved = await (widget.loadAddress ?? loadMachineAddress)();
    final machine = machineUri(saved);
    if (!mounted) return;
    if (machine == null) {
      setState(() {
        _events = const [];
        _loading = false;
        _error = saved.trim().isEmpty
            ? 'Set the machine address on Live view first.'
            : 'The saved machine address cannot be used.';
      });
      return;
    }
    try {
      final events = await _client.fetchLogs(machine, part: _part);
      if (!mounted) return;
      setState(() {
        _events = events;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Can't reach the machine at $saved.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Logs'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (_part.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(child: Text('Part: $_part')),
                    TextButton(
                      onPressed: widget.onClearFilter,
                      child: const Text('Show all'),
                    ),
                  ],
                ),
              ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!),
              ),
            if (_events.isEmpty && _error == null && !_loading)
              const Text('No events yet.'),
            for (final event in _events)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(event.summary),
                subtitle: Text(event.timestamp),
              ),
          ],
        ),
      ),
    );
  }
}
