import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../health/health_screen.dart' show partIcon;
import '../logs/logs_client.dart';
import '../logs/logs_screen.dart' show eventStyle;
import '../recordings/recordings_client.dart';
import '../recordings/recordings_screen.dart';
import '../settings/machine_settings.dart';
import '../theme.dart';
import 'cameras.dart';
import 'discover.dart';
import 'jpeg_decode.dart';
import 'live_session.dart';
import 'machine_address.dart';
import 'sound_player.dart';

/// What Live remembers while another tab is open.
class LiveConnection {
  Uri? machine;
  CameraList? views;
  String? viewId;
  bool muted = false;
  String audioSource = 'both';
  bool controlsHidden = false;

  /// True once the operator went back to the connection screen.
  bool left = false;
}

/// Asks the machine to drop the chosen servings.
Future<void> feedMachine(Uri machine, Map<String, int> drops) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.postUrl(machine.resolve('/feed'));
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'foods': drops.keys.toList(),
        'counts': drops,
      }),
    );
    final response = await request.close().timeout(const Duration(seconds: 5));
    final text = await utf8.decodeStream(response);
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const FormatException('The machine did not return a feed result');
    }
    if (response.statusCode != HttpStatus.ok || decoded['ok'] != true) {
      throw HttpException(
        decoded['busy'] == true
            ? 'The machine is busy dropping food.'
            : decoded['error'] as String? ??
                  (decoded['empty'] == true
                      ? 'That food is empty.'
                      : 'feed returned ${response.statusCode}'),
        uri: machine,
      );
    }
  } finally {
    client.close(force: true);
  }
}

/// The machine's cameras, game display, and microphone, live.
///
/// Stories US-L01, US-L02, and US-L03 in `spec/stories.md`.
class LiveViewScreen extends StatefulWidget {
  const LiveViewScreen({
    super.key,
    this.loadCameras = fetchCameras,
    this.client,
    this.connection,
    this.feedNow = feedMachine,
    this.loadStock = loadMachineStock,
    this.logsClient,
    this.findMachine = discoverLocalMachine,
  });

  /// Loads the machine camera list. Tests can pass a stub.
  final Future<CameraList> Function(Uri machine) loadCameras;

  /// When set, skip creating a recordings client from the watched address.
  /// Used by tests.
  final RecordingsClient? client;

  final LiveConnection? connection;

  /// Drops the chosen servings. Tests can pass a stub.
  final Future<void> Function(Uri machine, Map<String, int> drops) feedNow;

  /// Reads how much of each food is left. Tests can pass a stub.
  final Future<MachineStock> Function(Uri machine) loadStock;

  /// Live logs and session stats. Tests can pass a stub.
  final LogsClient? logsClient;

  /// Finds CrowFeed on the current Wi-Fi. Tests can pass a stub.
  final Future<String?> Function() findMachine;

  @override
  State<LiveViewScreen> createState() => _LiveViewScreenState();
}

class _LiveViewScreenState extends State<LiveViewScreen> {
  static const _retryDelay = Duration(seconds: 2);

  final _cache = AppCache.instance;
  final _address = TextEditingController();
  final _sound = SoundPlayer();
  late final LiveConnection _link = widget.connection ?? LiveConnection();
  late final AppLifecycleListener _lifecycle;

  LiveSession? _session;
  Timer? _retry;
  Uint8List? _frame;
  bool _lost = false;
  bool _connecting = false;
  bool _picking = false;
  bool _autoFailed = false;
  String? _addressError;
  int _connectGen = 0;
  double _drag = 0;

  RecordingsClient? _recordClient;
  bool _ownsRecordClient = false;
  bool _recording = false;
  bool _recordBusy = false;
  String? _recordError;
  bool _feeding = false;
  Timer? _feedLock;
  LogsClient? _logs;
  bool _ownsLogs = false;
  bool _logsOpen = false;
  StreamSubscription<LogSnapshot>? _logWatch;
  Timer? _sessionTick;
  List<LogEvent> _liveEvents = const [];
  Map<String, dynamic> _sessionStats = const {};
  final Map<String, int> _feedDrops = {'peanuts': 1};
  bool _pickingFood = false;
  bool _pickingSound = false;
  String? _feedError;
  MachineStock? _stock;

  List<MachineCamera> get _views => _link.views?.cameras ?? const [];

  @override
  void initState() {
    super.initState();
    // Phones cut connections in the background, so reconnect on return.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (_link.machine != null) _disconnect();
      },
      onShow: () {
        if (_link.machine != null) {
          _stream();
          _refreshRecording(force: true);
          _openLogs(_link.machine!);
        }
      },
    );
    _resume();
  }

  Future<void> _resume() async {
    final saved = await loadMachineAddress();
    if (!mounted) return;
    if (_address.text.isEmpty) _address.text = saved;
    final machine = _link.machine;
    if (machine != null) {
      _stream();
      _openRecorder(machine);
      _openLogs(machine);
    } else if (!_link.left) {
      await _autoConnect();
    }
  }

  Future<void> _autoConnect() async {
    if (_connecting) return;
    final gen = ++_connectGen;
    setState(() {
      _connecting = true;
      _addressError = null;
      _autoFailed = false;
    });
    final saved = await loadMachineAddress();
    if (!mounted || gen != _connectGen) return;
    if (saved.trim().isNotEmpty && await _watch(saved, gen)) return;
    final found = await widget.findMachine();
    if (!mounted || gen != _connectGen) return;
    if (found != null && found.trim().isNotEmpty) {
      _address.text = found;
      if (await _watch(found, gen)) return;
    }
    if (!mounted || gen != _connectGen) return;
    setState(() {
      _connecting = false;
      _autoFailed = true;
      _addressError =
          "Can't reach the machine. Check that CrowFeed is running and "
          'that this phone is on the same Wi-Fi.';
    });
  }

  Future<bool> _watch(String typed, int gen) async {
    final machine = machineUri(typed);
    if (machine == null) return false;
    try {
      final views = await widget.loadCameras(machine);
      final preferred = await loadDefaultView();
      if (!mounted || gen != _connectGen) return false;
      final previous = machineUri(await loadMachineAddress());
      if (previous != null && previous != machine) {
        await _cache.clear();
      }
      _cache.write(machine, 'cameras', views.toJson());
      await saveMachineAddress(typed.trim());
      if (!mounted || gen != _connectGen) return false;
      setState(() {
        _connecting = false;
        _autoFailed = false;
        _address.text = typed.trim();
        _link
          ..machine = machine
          ..views = views
          ..viewId = views.pick(preferred)
          ..left = false;
        _lost = false;
        _frame = null;
        _recordError = null;
      });
      _stream();
      _openRecorder(machine);
      _openLogs(machine);
      return true;
    } on Exception {
      return false;
    }
  }

  @override
  void dispose() {
    _disconnect();
    _feedLock?.cancel();
    _closeRecorder();
    _closeLogs();
    _lifecycle.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_connecting) return;
    final typed = _address.text.trim();
    if (machineUri(typed) == null) {
      setState(() => _addressError = 'Enter an address like 192.168.1.20');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final gen = ++_connectGen;
    setState(() {
      _connecting = true;
      _addressError = null;
    });
    final ok = await _watch(typed, gen);
    if (ok || !mounted || gen != _connectGen) return;
    setState(() {
      _connecting = false;
      _addressError =
          "Can't reach the machine. Check that CrowFeed is running and "
          'that this phone is on the same Wi-Fi.';
    });
  }

  void _back() {
    _disconnect();
    _closeRecorder();
    _closeLogs();
    setState(() {
      _link
        ..machine = null
        ..views = null
        ..viewId = null
        ..left = true;
      _frame = null;
      _picking = false;
      _pickingFood = false;
      _stock = null;
      _recording = false;
      _recordBusy = false;
      _recordError = null;
    });
  }

  void _selectView(String id) {
    setState(() {
      _picking = false;
      if (id != _link.viewId) {
        _link.viewId = id;
        _frame = null;
      }
    });
    _stream();
  }

  void _stream() {
    _disconnect();
    final machine = _link.machine;
    if (machine == null) return;
    _session = LiveSession(
      machine,
      cameraId: _link.viewId,
      onFrame: _showFrame,
      decodeFrame: decodeJpegOffUi,
      audioSource: _link.audioSource,
      onSound: (pcm, rate) {
        if (!_link.muted) _sound.play(pcm, rate);
      },
      onLost: _connectionLost,
    )..start();
  }

  void _disconnect() {
    _connectGen += 1;
    _retry?.cancel();
    _session?.close();
    _session = null;
    _sound.stop();
  }

  void _connectionLost() {
    _disconnect();
    setState(() {
      _lost = true;
      _frame = null;
    });
    _retry = Timer(_retryDelay, _stream);
  }

  void _showFrame(Uint8List jpeg) {
    // The session already decoded this picture and dropped older ones.
    final old = _frame;
    if (old != null) MemoryImage(old).evict();
    setState(() {
      _frame = jpeg;
      _lost = false;
    });
  }

  void _openRecorder(Uri machine) {
    _closeRecorder();
    if (widget.client != null) {
      _recordClient = widget.client;
      _ownsRecordClient = false;
    } else {
      _recordClient = RecordingsClient(machine);
      _ownsRecordClient = true;
    }
    _refreshRecording();
  }

  void _openLogs(Uri machine) {
    _closeLogs();
    if (widget.logsClient != null) {
      _logs = widget.logsClient;
      _ownsLogs = false;
    } else {
      _logs = LogsClient();
      _ownsLogs = true;
    }
    _refreshSession(machine);
    _logWatch = _logs!.watchLogs(machine, const LogQuery(limit: '20')).listen((
      snapshot,
    ) {
      if (!mounted) return;
      setState(() => _liveEvents = snapshot.events);
    }, onError: (_) {});
  }

  void _toggleLogs() {
    setState(() => _logsOpen = !_logsOpen);
    _sessionTick?.cancel();
    _sessionTick = null;
    if (_logsOpen && _link.machine != null) {
      _refreshSession(_link.machine!);
      _sessionTick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_link.machine != null) _refreshSession(_link.machine!);
      });
    }
  }

  void _closeLogs() {
    _logWatch?.cancel();
    _logWatch = null;
    _sessionTick?.cancel();
    _sessionTick = null;
    if (_ownsLogs) _logs?.close();
    _logs = null;
    _ownsLogs = false;
    _logsOpen = false;
    _liveEvents = const [];
    _sessionStats = const {};
  }

  Future<void> _refreshSession(Uri machine) async {
    final logs = _logs;
    if (logs == null) return;
    try {
      final session = await logs.fetchSession(machine);
      if (!mounted || _logs != logs) return;
      setState(() => _sessionStats = session);
    } on Exception {
      // The overlay can stay empty until the machine answers.
    }
  }

  void _closeRecorder() {
    if (_ownsRecordClient) _recordClient?.close();
    _recordClient = null;
    _ownsRecordClient = false;
  }

  Future<void> _refreshRecording({bool force = false}) async {
    final client = _recordClient;
    if (client == null) return;
    try {
      final known = force
          ? null
          : await _cache.read(
              client.machine,
              recordingsCacheKey,
              RecordingList.fromJson,
            );
      final list = known != null && known.fresh
          ? known.value
          : await client.list();
      if (known == null || !known.fresh) {
        _cache.write(client.machine, recordingsCacheKey, list.toJson());
      }
      if (!mounted || _recordClient != client) return;
      setState(() {
        _recording = list.recording;
        _recordError = null;
      });
    } on Exception {
      // Watching can continue if the recorder status is late.
    }
  }

  Future<void> _openFoodPicker() async {
    final machine = _link.machine;
    if (machine == null) return;
    setState(() => _pickingFood = true);
    try {
      final stock = await widget.loadStock(machine);
      if (mounted && _link.machine == machine) setState(() => _stock = stock);
    } on Exception {
      // The picker still works without counts.
      if (mounted) setState(() => _stock = null);
    }
  }

  Future<void> _dropFood() async {
    final machine = _link.machine;
    if (machine == null || _feeding || _feedDrops.isEmpty) return;
    setState(() {
      _feeding = true;
      _feedError = null;
      _pickingFood = false;
    });
    try {
      await widget.feedNow(machine, Map<String, int>.from(_feedDrops));
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _feedError = error.toString());
    } finally {
      _feedLock?.cancel();
      _feedLock = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _feeding = false);
      });
    }
  }

  Future<void> _toggleRecord() async {
    final client = _recordClient;
    if (client == null || _recordBusy) return;
    final starting = !_recording;
    setState(() {
      _recordBusy = true;
      _recordError = null;
    });
    try {
      if (starting) {
        await client.start(defaultView: await loadDefaultView());
      } else {
        await client.stop();
      }
      _cache.expire(client.machine, recordingsCacheKey);
      if (!mounted || _recordClient != client) return;
      setState(() => _recording = starting);
    } on Exception catch (error) {
      if (!mounted || _recordClient != client) return;
      setState(() => _recordError = error.toString());
    } finally {
      if (mounted && _recordClient == client) {
        setState(() => _recordBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _link.machine == null ? _connectScreen() : _liveScreen();
  }

  Widget _connectScreen() {
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        title: const Text('Live View'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 24),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FoodIcon('peanuts', size: 60),
              FoodIcon('blueberries', size: 60),
              FoodIcon('grapes', size: 60),
              FoodIcon('mealworms', size: 60),
            ],
          ),
          const SizedBox(height: 24),
          if (_autoFailed) ...[
            FilledButton(
              key: const Key('try-again'),
              onPressed: _connecting ? null : _autoConnect,
              child: const Text('Try Again'),
            ),
            const SizedBox(height: 16),
          ],
          PixelPanel(
            title: 'Connect to Machine',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _address,
                  enabled: !_connecting,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  onSubmitted: (_) => _connect(),
                  decoration: InputDecoration(
                    labelText: 'Machine IP Address',
                    hintText: '192.168.1.20',
                    helperText: 'The address of the Pi or PC running CrowFeed on this Wi-Fi.',
                    errorText: _addressError,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _connecting ? null : _connect,
                  icon: const PixelIcon(Icons.play_arrow),
                  label: Text(_connecting ? 'Connecting...' : 'Connect'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _liveScreen() {
    final machine = _link.machine!;
    String? current;
    for (final view in _views) {
      if (view.id == _link.viewId) current = view.label;
    }
    final others = [
      for (final view in _views)
        if (view.id != _link.viewId) view,
    ];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        leading: IconButton(
          tooltip: 'Back',
          icon: const PixelIcon(Icons.arrow_back),
          onPressed: _back,
        ),
        title: Column(
          children: [
            const Text('Main View'),
            if (current != null)
              Text(
                current,
                key: const Key('current-view'),
                style: const TextStyle(fontSize: 16, color: Pixel.goldLight),
              ),
          ],
        ),
      ),
      body: GestureDetector(
        key: const Key('live-surface'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _drag = 0,
        onHorizontalDragUpdate: (details) => _drag += details.delta.dx,
        onHorizontalDragEnd: (details) {
          final speed = details.primaryVelocity ?? 0;
          if (_drag < -30 || speed < -200) {
            setState(() => _link.controlsHidden = true);
          } else if (_drag > 30 || speed > 200) {
            setState(() => _link.controlsHidden = false);
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            _picture(),
            if (_recordError != null || _feedError != null)
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Container(
                  decoration: const PixelFill(
                    fill: Pixel.failFill,
                    frame: Pixel.red,
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    _feedError ?? _recordError!,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            if (!_logsOpen)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                left: _link.controlsHidden
                    ? -140
                    : 12 + MediaQuery.paddingOf(context).left,
                bottom: 16,
                child: IgnorePointer(
                  ignoring: _link.controlsHidden,
                  child: Row(
                    key: const Key('live-controls'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        key: const Key('live-controls-left'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _control(
                            tooltip: 'Sound',
                            icon: _link.muted
                                ? Icons.volume_off
                                : Icons.volume_up,
                            onPressed: () => setState(() => _pickingSound = true),
                          ),
                          if (others.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            _control(
                              tooltip: 'Change View',
                              icon: Icons.grid_view,
                              onPressed: () => setState(() => _picking = true),
                            ),
                          ],
                          const SizedBox(height: 10),
                          _control(
                            tooltip: _recording ? 'Stop Recording' : 'Record',
                            icon: _recording ? Icons.stop : Icons.circle,
                            color: _recording ? Pixel.orange : Pixel.red,
                            onPressed: _recordBusy ? null : _toggleRecord,
                          ),
                        ],
                      ),
                      const SizedBox(width: 10),
                      Column(
                        key: const Key('live-controls-right'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _control(
                            tooltip: _logsOpen ? 'Hide Logs' : 'Show Logs',
                            icon: Icons.list_alt,
                            onPressed: _toggleLogs,
                          ),
                          const SizedBox(height: 10),
                          _control(
                            tooltip: 'Feed Now',
                            icon: Icons.restaurant,
                            onPressed: _feeding ? null : _openFoodPicker,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (_logsOpen) _logsOverlay(),
            if (_picking) _picker(machine, others),
            if (_pickingFood) _foodPicker(),
            if (_pickingSound) _soundPicker(),
          ],
        ),
      ),
    );
  }

  Widget _control({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    Color color = Pixel.goldLight,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: PixelIcon(icon),
      style: IconButton.styleFrom(
        backgroundColor: Pixel.panel,
        foregroundColor: color,
        disabledForegroundColor: Pixel.muted,
        fixedSize: const Size(52, 52),
        shape: const PixelBorder(),
        side: const BorderSide(color: Pixel.edgeLight, width: 3),
      ),
    );
  }

  Widget _logsOverlay() {
    final foods = _sessionStats['feed_now_by_food'];
    final byFood = foods is Map ? foods : const {};
    final seconds = (_sessionStats['session_seconds'] as num?)?.toInt() ?? 0;
    final total = (_sessionStats['feed_now_total'] as num?)?.toInt() ?? 0;
    final session = _sessionStats['session_number'];
    return GestureDetector(
      key: const Key('live-logs-barrier'),
      behavior: HitTestBehavior.opaque,
      onTap: _toggleLogs,
      onHorizontalDragEnd: (_) {},
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.5),
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 16, 12, 16),
            child: GestureDetector(
              onTap: () {},
              child: Container(
                key: const Key('live-logs'),
                constraints: const BoxConstraints(maxWidth: 520),
                decoration: const PixelFill(
                  frame: Pixel.teal,
                  width: 4,
                  shadow: true,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: const Key('live-logs-header'),
                      decoration: BoxDecoration(
                        color: PixelFill.tint(Pixel.teal, 0.5),
                        border: const Border(
                          bottom: BorderSide(color: Pixel.teal, width: 3),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                      child: Row(
                        children: [
                          const PixelIcon(
                            Icons.list_alt,
                            size: 22,
                            color: Pixel.cream,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              session == null ? 'Logs' : 'Session $session',
                              style: const TextStyle(
                                color: Pixel.cream,
                                fontSize: 23,
                                shadows: [
                                  Shadow(
                                    color: Pixel.ink,
                                    offset: Offset(2, 2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close Logs',
                            visualDensity: VisualDensity.compact,
                            onPressed: _toggleLogs,
                            icon: const PixelIcon(
                              Icons.close,
                              size: 20,
                              color: Pixel.cream,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Session Time: ${formatElapsed(seconds)}'),
                          Text(
                            'Feed Now: $total food '
                            '${total == 1 ? 'item' : 'items'}',
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (final food in knownFoods)
                                Expanded(
                                  child: Semantics(
                                    label: titleCase(food),
                                    child: Container(
                                      key: Key('fed-$food'),
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      padding: const EdgeInsets.all(3),
                                      decoration: const PixelFill(
                                        fill: Pixel.field,
                                        width: 2,
                                        sunken: true,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            FoodIcon(food, size: 24),
                                            const SizedBox(width: 3),
                                            Text('${byFood[food] ?? 0}'),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _liveEvents.isEmpty
                          ? const Center(
                              child: Text(
                                'No logs yet.',
                                style: TextStyle(color: Pixel.muted),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _liveEvents.length,
                              itemBuilder: (_, i) =>
                                  _logLine(_liveEvents[i], i.isEven),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _logLine(LogEvent event, bool shaded) {
    var (icon, color) = eventStyle(event.eventType);
    if (event.part.isNotEmpty &&
        (event.eventType == 'health_check' || icon == Icons.article)) {
      icon = partIcon(event.part);
    }
    return Container(
      color: shaded ? Pixel.field : Pixel.panelAlt,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PixelIcon(icon, size: 22, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatTimestamp(event.timestamp),
                  style: const TextStyle(fontSize: 14, color: Pixel.muted),
                ),
                FoodText(
                  '${titleCase(event.eventType)}'
                  '${event.details.isEmpty ? '' : ' · ${event.details}'}',
                  style: const TextStyle(fontSize: 17, height: 1.15),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _foodPicker() {
    return GestureDetector(
      key: const Key('food-picker'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _pickingFood = false),
      onHorizontalDragEnd: (_) {},
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.75),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: GestureDetector(
                onTap: () {},
                child: PixelPanel(
                  key: const Key('food-panel'),
                  title: 'Feed Now',
                  icon: Icons.restaurant,
                  accent: Pixel.green,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      const Text('Choose foods and how many to drop.'),
                      const SizedBox(height: 12),
                      for (final food in knownFoods)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PixelToggle(
                            key: Key('feed-$food'),
                            on: _feedDrops.containsKey(food),
                            onTap: () => setState(() {
                              if (_feedDrops.containsKey(food)) {
                                _feedDrops.remove(food);
                              } else {
                                _feedDrops[food] = 1;
                              }
                            }),
                            child: Row(
                              children: [
                                FoodIcon(food, size: 32),
                                const SizedBox(width: 8),
                                Expanded(child: Text(titleCase(food))),
                                if (_feedDrops.containsKey(food)) ...[
                                  IconButton(
                                    key: Key('feed-minus-$food'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => setState(() {
                                      final next = (_feedDrops[food] ?? 1) - 1;
                                      if (next < 1) {
                                        _feedDrops.remove(food);
                                      } else {
                                        _feedDrops[food] = next;
                                      }
                                    }),
                                    icon: const PixelIcon(Icons.remove, size: 18),
                                  ),
                                  Text('${_feedDrops[food]}'),
                                  IconButton(
                                    key: Key('feed-plus-$food'),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => setState(() {
                                      _feedDrops[food] = (_feedDrops[food] ?? 1) + 1;
                                    }),
                                    icon: const PixelIcon(Icons.add, size: 18),
                                  ),
                                ],
                                if (_stock case final stock?)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Text(
                                      stock.ratio(food),
                                      key: Key('feed-stock-$food'),
                                      style: TextStyle(
                                        color: stock.of(food) > 0
                                            ? Pixel.goldLight
                                            : const Color(0xFFFF8A7E),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                      FilledButton(
                        key: const Key('feed-drop'),
                        onPressed: _feeding || _feedDrops.isEmpty ? null : _dropFood,
                        child: Text(_feeding ? 'Dropping...' : 'Drop Food'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _soundPicker() {
    Widget choice(String id, String label, {bool mute = false}) {
      final on = mute ? _link.muted : !_link.muted && _link.audioSource == id;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PixelToggle(
          key: Key('sound-$id'),
          on: on,
          onTap: () {
            setState(() {
              _pickingSound = false;
              if (mute) {
                _link.muted = true;
              } else {
                _link.muted = false;
                _link.audioSource = id;
              }
            });
            if (!mute) _stream();
            if (mute) _sound.stop();
          },
          child: Text(label),
        ),
      );
    }

    return GestureDetector(
      key: const Key('sound-picker'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _pickingSound = false),
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.75),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: GestureDetector(
              onTap: () {},
              child: PixelPanel(
                title: 'Sound',
                icon: Icons.volume_up,
                accent: Pixel.orange,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    choice('game', 'Game Sound'),
                    choice('mic', 'Mic Sound'),
                    choice('both', 'Game And Mic'),
                    choice('off', 'Sound Off', mute: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _picker(Uri machine, List<MachineCamera> others) {
    return GestureDetector(
      key: const Key('view-picker'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _picking = false),
      onHorizontalDragEnd: (_) {},
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.75),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Choose a View',
                  style: TextStyle(fontSize: 26, color: Pixel.goldLight),
                ),
                const SizedBox(height: 16),
                for (final view in others)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: GestureDetector(
                      key: Key('view-${view.id}'),
                      onTap: () => _selectView(view.id),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 360),
                        decoration: PixelFill(
                          width: 4,
                          frame: Pixel.accentFor(view.label),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AspectRatio(
                              aspectRatio: 16 / 10,
                              child: _Preview(machine: machine, view: view),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(
                                view.label,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Pixel.cream),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _picture() {
    final frame = _frame;
    if (frame != null) {
      return Image.memory(
        frame,
        gaplessPlayback: true,
        fit: BoxFit.contain,
        semanticLabel: 'Live picture from the machine',
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    final message = _lost
        ? "Can't reach the machine. Trying again...\n\n"
              'Check that CrowFeed is running and that this phone is on the '
              'same Wi-Fi.'
        : 'Connecting...';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Pixel.cream),
        ),
      ),
    );
  }
}

/// A live video-only preview of one view.
class _Preview extends StatefulWidget {
  const _Preview({required this.machine, required this.view});

  final Uri machine;
  final MachineCamera view;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late final LiveSession _session;
  Uint8List? _frame;
  bool _lost = false;

  @override
  void initState() {
    super.initState();
    _session = LiveSession(
      widget.machine,
      cameraId: widget.view.id,
      decodeFrame: decodeJpegOffUi,
      onFrame: (jpeg) {
        final old = _frame;
        if (old != null) MemoryImage(old).evict();
        setState(() => _frame = jpeg);
      },
      onLost: () => setState(() => _lost = true),
    )..start();
  }

  @override
  void dispose() {
    _session.close();
    final frame = _frame;
    if (frame != null) MemoryImage(frame).evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    return ColoredBox(
      color: Colors.black,
      child: frame == null
          ? Center(
              child: Text(
                _lost ? 'No Signal' : 'Loading...',
                style: const TextStyle(color: Pixel.muted),
              ),
            )
          : Image.memory(
              frame,
              gaplessPlayback: true,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
    );
  }
}
