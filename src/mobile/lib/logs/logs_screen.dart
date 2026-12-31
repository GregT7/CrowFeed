import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../health/health_screen.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../theme.dart';
import 'logs_client.dart';

enum _Range { any, before, after, between }

/// The icon and color for a log event type.
(IconData, Color) eventStyle(String type) => switch (type) {
  '' => (Icons.apps, Pixel.goldLight),
  'session_start' => (Icons.power_settings_new, Pixel.green),
  'settings_save' => (Icons.settings, Pixel.purple),
  'feed_now' => (Icons.restaurant, Pixel.orange),
  'round_win' => (Icons.emoji_events, Pixel.gold),
  'round_lose' => (Icons.cancel, Pixel.red),
  'dispense' => (Icons.download, Pixel.teal),
  'locked_press' => (Icons.lock, Pixel.pink),
  'stopped_press' => (Icons.stop, Pixel.red),
  'health_check' => (Icons.health_and_safety, Pixel.green),
  _ => (Icons.article, Pixel.goldLight),
};

/// Stories US-L12 and US-L13 in `spec/stories.md`.
class LogsScreen extends StatefulWidget {
  const LogsScreen({
    super.key,
    this.partFilter,
    this.client,
    this.loadAddress,
    this.onPartChanged,
    this.pollInterval = const Duration(seconds: 1),
  });

  /// When set, only events for this machine part are shown.
  final String? partFilter;
  final LogsClient? client;
  final Future<String> Function()? loadAddress;
  final ValueChanged<String>? onPartChanged;
  final Duration pollInterval;

  @override
  State<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends State<LogsScreen> {
  static const _eventTypes = <String>[
    '',
    'session_start',
    'settings_save',
    'feed_now',
    'round_win',
    'round_lose',
    'dispense',
    'locked_press',
    'stopped_press',
    'health_check',
  ];

  final _cache = AppCache.instance;
  late final LogsClient _client;
  late final bool _ownsClient;
  final _text = TextEditingController();
  final _limit = TextEditingController();

  String _eventType = '';
  String _part = '';
  _Range _range = _Range.any;
  DateTime? _from;
  DateTime? _to;
  String _address = '';
  List<LogEvent> _events = const [];
  LogStats? _stats;
  String? _error;
  bool _loading = false;
  StreamSubscription<LogSnapshot>? _live;
  Timer? _poll;
  int _watchId = 0;

  @override
  void initState() {
    super.initState();
    _ownsClient = widget.client == null;
    _client = widget.client ?? LogsClient();
    _part = (widget.partFilter ?? '').trim();
    _reload();
  }

  @override
  void didUpdateWidget(LogsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final part = (widget.partFilter ?? '').trim();
    if (oldWidget.partFilter != widget.partFilter && part != _part) {
      _part = part;
      _reload();
    }
  }

  @override
  void dispose() {
    _stopLive();
    _text.dispose();
    _limit.dispose();
    if (_ownsClient) _client.close();
    super.dispose();
  }

  static String _utc(DateTime? time) =>
      time == null ? '' : time.toUtc().toIso8601String();

  LogQuery get _query {
    final limit = int.tryParse(_limit.text.trim());
    return LogQuery(
      eventType: _eventType,
      text: _text.text,
      since: _range == _Range.after || _range == _Range.between
          ? _utc(_from)
          : '',
      until: _range == _Range.before || _range == _Range.between
          ? _utc(_to)
          : '',
      limit: limit == null || limit < 1 ? '' : '$limit',
      part: _part,
    );
  }

  String _cacheKey(LogQuery query) =>
      'logs:${Uri(queryParameters: query.toQuery()).query}';

  Future<void> _reload() async {
    _stopLive();
    final id = _watchId;
    setState(() {
      _loading = true;
      _error = null;
    });
    final saved = await (widget.loadAddress ?? loadMachineAddress)();
    final machine = machineUri(saved);
    if (!mounted || id != _watchId) return;
    if (machine == null) {
      setState(() {
        _address = saved;
        _events = const [];
        _stats = null;
        _loading = false;
        _error = 'Connect to the machine on the Live tab first.';
      });
      return;
    }
    final query = _query;
    final known = await _cache.read(
      machine,
      _cacheKey(query),
      LogSnapshot.fromJson,
    );
    if (!mounted || id != _watchId) return;
    setState(() {
      _address = saved;
      if (known != null) {
        _events = known.value.events;
        _stats = known.value.stats;
        _loading = false;
      }
    });
    _startLive(machine, query);
  }

  void _show(Uri machine, LogQuery query, LogSnapshot snapshot) {
    _cache.write(machine, _cacheKey(query), snapshot.toJson());
    setState(() {
      _stats = snapshot.stats;
      _events = snapshot.events;
      _error = null;
      _loading = false;
    });
  }

  Future<void> _refreshQuiet() async {
    final machine = machineUri(_address);
    if (machine == null) return;
    final id = _watchId;
    final query = _query;
    try {
      final snapshot = await _client.fetchSnapshot(machine, query);
      if (!mounted || id != _watchId) return;
      _show(machine, query, snapshot);
    } on Exception {
      if (!mounted || id != _watchId) return;
      setState(() {
        _loading = false;
        _error = "Can't reach the machine at $_address.";
      });
    }
  }

  void _startLive(Uri machine, LogQuery query) {
    _stopLive();
    final id = ++_watchId;
    _live = _client
        .watchLogs(machine, query)
        .listen(
          (snapshot) {
            if (!mounted || id != _watchId) return;
            _show(machine, query, snapshot);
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

  Future<DateTime?> _pickTime(DateTime? current) async {
    final now = DateTime.now();
    final start = current ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (day == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
    );
    if (time == null) return null;
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        title: const Text('Logs'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _reload,
            icon: const PixelIcon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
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
            if (_events.isNotEmpty) _table(),
          ],
        ),
      ),
    );
  }

  Widget _statsCard() {
    final stats = _stats;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: const PixelFill(frame: Pixel.teal, width: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              PixelIcon(
                Icons.memory,
                key: Key('pi-icon'),
                size: 20,
                color: Pixel.goldLight,
              ),
              SizedBox(width: 8),
              Text(
                'Raspberry Pi',
                style: TextStyle(color: Pixel.goldLight),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(_address.isEmpty ? 'Machine Not Connected' : 'Address: $_address'),
          if ((stats?.hostname ?? '').isNotEmpty) Text('Hostname: ${stats!.hostname}'),
          if ((stats?.model ?? '').isNotEmpty) Text('Model: ${stats!.model}'),
          const SizedBox(height: 4),
          Wrap(
            spacing: 16,
            children: [
              Text('Temperature: ${stats?.temperatureLabel ?? '—'}'),
              Text('Memory: ${stats?.memoryLabel ?? '—'}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<T> values,
    required String Function(T) name,
    required ValueChanged<T> onChanged,
    required (IconData, Color) Function(T) style,
  }) {
    return PixelDropdown<T>(
      key: ValueKey('$label:$value'),
      label: label,
      value: value,
      options: [
        for (final item in values)
          PixelOption(
            item,
            name(item),
            icon: style(item).$1,
            color: style(item).$2,
          ),
      ],
      onChanged: onChanged,
    );
  }

  Widget _timeField(String label, DateTime? value, ValueChanged<DateTime> set) {
    return InkWell(
      onTap: () async {
        final picked = await _pickTime(value);
        if (picked == null || !mounted) return;
        setState(() => set(picked));
        _reload();
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const PixelIcon(Icons.calendar_month),
        ),
        child: Text(
          value == null ? 'Pick Date and Time' : formatDateTime(value),
        ),
      ),
    );
  }

  Widget _filters() {
    final parts = [
      '',
      ...machineParts,
      if (_part.isNotEmpty && !machineParts.contains(_part)) _part,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _dropdown<String>(
                label: 'Event Type',
                value: _eventType,
                values: _eventTypes,
                name: (type) => type.isEmpty ? 'All' : titleCase(type),
                style: eventStyle,
                onChanged: (type) {
                  setState(() => _eventType = type);
                  _reload();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _dropdown<String>(
                label: 'Machine Part',
                value: _part,
                values: parts,
                name: (part) => part.isEmpty ? 'All' : titleCase(part),
                style: (part) => part.isEmpty
                    ? (Icons.apps, Pixel.goldLight)
                    : (partIcon(part), Pixel.accentFor(part)),
                onChanged: (part) {
                  setState(() => _part = part);
                  widget.onPartChanged?.call(part);
                  _reload();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _text,
          decoration: const InputDecoration(
            labelText: 'Search Logs',
            prefixIcon: PixelIcon(Icons.search),
          ),
          onSubmitted: (_) => _reload(),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 2,
              child: _dropdown<_Range>(
                label: 'Time Range',
                value: _range,
                values: _Range.values,
                name: (range) => switch (range) {
                  _Range.any => 'Any Time',
                  _Range.before => 'Before',
                  _Range.after => 'After',
                  _Range.between => 'Between',
                },
                style: (range) => switch (range) {
                  _Range.any => (Icons.all_inclusive, Pixel.goldLight),
                  _Range.before => (Icons.fast_rewind, Pixel.orange),
                  _Range.after => (Icons.fast_forward, Pixel.green),
                  _Range.between => (Icons.schedule, Pixel.teal),
                },
                onChanged: (range) {
                  setState(() => _range = range);
                  _reload();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _limit,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Limit'),
                onSubmitted: (_) => _reload(),
              ),
            ),
          ],
        ),
        if (_range == _Range.after || _range == _Range.between) ...[
          const SizedBox(height: 10),
          _timeField(
            _range == _Range.after ? 'After' : 'From',
            _from,
            (time) => _from = time,
          ),
        ],
        if (_range == _Range.before || _range == _Range.between) ...[
          const SizedBox(height: 10),
          _timeField(
            _range == _Range.before ? 'Before' : 'To',
            _to,
            (time) => _to = time,
          ),
        ],
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _loading ? null : _reload,
            child: const Text('Apply Filters'),
          ),
        ),
      ],
    );
  }

  Widget _table() {
    const widths = [10, 8, 6, 10];
    Widget row(List<String> cells, {bool header = false, Color? color}) {
      return Container(
        color: color,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < cells.length; i++)
              Expanded(
                flex: widths[i],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FoodText(
                    cells[i],
                    style: TextStyle(
                      fontSize: header ? 17 : 15,
                      height: 1.05,
                      color: header ? Pixel.goldLight : Pixel.cream,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      decoration: const PixelFill(frame: Pixel.edgeLight, shadow: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            const ['Time', 'Event', 'Part', 'Details'],
            header: true,
            color: Pixel.selected,
          ),
          for (final (index, event) in _events.indexed)
            row([
              formatClockTimestamp(event.timestamp),
              titleCase(event.eventType),
              event.part.isEmpty ? '—' : titleCase(event.part),
              event.details.isEmpty ? '—' : event.details,
            ], color: index.isEven ? Pixel.panel : Pixel.panelAlt),
        ],
      ),
    );
  }
}
