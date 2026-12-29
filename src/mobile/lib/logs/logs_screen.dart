import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'logs_client.dart';

/// Stories US-L12 and US-L13 in `spec/stories.md`.
class LogsScreen extends StatefulWidget {
  const LogsScreen({
    super.key,
    this.partFilter,
    this.client,
    this.loadAddress,
    this.onClearFilter,
    this.pollInterval = const Duration(seconds: 1),
  });

  /// When set, only events for this machine part are shown.
  final String? partFilter;
  final LogsClient? client;
  final Future<String> Function()? loadAddress;
  final VoidCallback? onClearFilter;
  final Duration pollInterval;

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
    'stopped_press',
    'health_check',
  ];

  late final LogsClient _client;
  late final bool _ownsClient;
  final _text = TextEditingController();
  final _since = TextEditingController();
  final _limit = TextEditingController(text: '50');

  String _eventType = '';
  String _address = '';
  List<LogEvent> _events = const [];
  LogStats? _stats;
  String? _error;
  bool _loading = false;
  StreamSubscription<LogSnapshot>? _live;
  Timer? _poll;
  int _watchId = 0;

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
    _stopLive();
    _text.dispose();
    _since.dispose();
    _limit.dispose();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  LogQuery get _query => LogQuery(
    eventType: _eventType,
    text: _text.text,
    since: _since.text,
    limit: _limit.text,
    part: _part,
  );

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final saved = await (widget.loadAddress ?? loadMachineAddress)();
    final machine = machineUri(saved);
    if (!mounted) return;
    if (machine == null) {
      _stopLive();
      setState(() {
        _address = saved;
        _events = const [];
        _stats = null;
        _loading = false;
        _error = 'Save the machine address on the Live tab first.';
      });
      return;
    }
    try {
      final snapshot = await _client.fetchSnapshot(machine, _query);
      if (!mounted) return;
      setState(() {
        _address = saved;
        _stats = snapshot.stats;
        _events = snapshot.events;
        _loading = false;
      });
      _startLive(machine);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _address = saved;
        _loading = false;
        _error = "Can't reach the machine at $saved.";
      });
      _startPoll();
    }
  }

  Future<void> _refreshQuiet() async {
    final machine = machineUri(_address);
    if (machine == null) return;
    try {
      final snapshot = await _client.fetchSnapshot(machine, _query);
      if (!mounted) return;
      setState(() {
        _stats = snapshot.stats;
        _events = snapshot.events;
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _error = "Can't reach the machine at $_address.";
      });
    }
  }

  void _startLive(Uri machine) {
    _stopLive();
    final id = ++_watchId;
    _live = _client.watchLogs(machine, _query).listen(
      (snapshot) {
        if (!mounted || id != _watchId) return;
        setState(() {
          _stats = snapshot.stats;
          _events = snapshot.events;
          _error = null;
          _loading = false;
        });
      },
      onError: (_) {
        if (!mounted || id != _watchId) return;
        _startPoll();
      },
      onDone: () {
        if (!mounted || id != _watchId) return;
        _startPoll();
      },
    );
  }

  void _startPoll() {
    _live?.cancel();
    _live = null;
    _poll?.cancel();
    final id = ++_watchId;
    _poll = Timer.periodic(widget.pollInterval, (_) {
      if (!mounted || id != _watchId) return;
      _refreshQuiet();
    });
    _refreshQuiet();
  }

  void _stopLive() {
    _watchId += 1;
    _live?.cancel();
    _live = null;
    _poll?.cancel();
    _poll = null;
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
            _statsCard(),
            const SizedBox(height: 12),
            _filters(),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!),
              ),
            if (_events.isEmpty && _error == null && !_loading)
              const Text('No events yet.'),
            for (final event in _events) _eventTile(event),
          ],
        ),
      ),
    );
  }

  Widget _statsCard() {
    final stats = _stats;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _address.isEmpty ? 'Machine address not set' : _address,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Text('Temperature: ${stats?.temperatureLabel ?? '—'}'),
            Text('Memory: ${stats?.memoryLabel ?? '—'}'),
          ],
        ),
      ),
    );
  }

  Widget _filters() {
    return Column(
      children: [
        DropdownButtonFormField<String>(
          initialValue: _eventType,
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
          onChanged: (value) {
            setState(() => _eventType = value ?? '');
            _reload();
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _text,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Text',
          ),
          onSubmitted: (_) => _reload(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _since,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Since',
            helperText: 'ISO timestamp',
          ),
          onSubmitted: (_) => _reload(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _limit,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Limit',
          ),
          onSubmitted: (_) => _reload(),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _loading ? null : _reload,
            child: const Text('Apply filters'),
          ),
        ),
      ],
    );
  }

  Widget _eventTile(LogEvent event) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(event.summary),
      subtitle: Text(event.timestamp),
    );
  }
}
