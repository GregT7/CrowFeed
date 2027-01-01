import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../live_view/jpeg_decode.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../live_view/sound_player.dart';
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
    this.runTest,
  });

  /// Test hook. The running app uses [fetchPartsHealth].
  final Future<PartsReport> Function(Uri machine)? loadParts;

  /// Kept so older callers still compile. Part taps stay on Health.
  final void Function(String part)? onFilterLogs;

  /// Loads a part's logs. Tests can pass a stub.
  final LogsClient? logsClient;

  /// Runs one interactive part test. Tests can pass a stub.
  final Future<PartTestResult> Function(Uri machine, String part)? runTest;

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
  final _sound = SoundPlayer();
  String? _testing;
  String? _testMessage;
  String? _testPin;
  Uint8List? _cameraFrame;
  LiveSession? _cameraSession;
  Timer? _buttonTick;
  int _buttonLeft = 0;
  final _warned = <String>{};
  final _passed = <String>{};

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
    _buttonTick?.cancel();
    _cameraSession?.close();
    _sound.stop();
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

  Future<void> _runTest(String part) async {
    final machine = _machine;
    if (machine == null) return;
    setState(() {
      _testing = part;
      _testMessage = null;
      _testPin = null;
      _cameraFrame = null;
    });
    if (part == 'button') {
      _buttonLeft = 10;
      _buttonTick?.cancel();
      _buttonTick = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() => _buttonLeft = (_buttonLeft - 1).clamp(0, 10));
        if (_buttonLeft <= 0) timer.cancel();
      });
    }
    if (part == 'camera') {
      _cameraSession?.close();
      _cameraSession = LiveSession(
        machine,
        cameraId: 'csi',
        decodeFrame: decodeJpegOffUi,
        onFrame: (jpeg) {
          if (mounted) setState(() => _cameraFrame = jpeg);
        },
        onLost: () {},
      )..start();
    }
    try {
      final run = widget.runTest ?? runPartTest;
      final result = await run(machine, part);
      if (!mounted) return;
      if (part == 'mic' && result.wav != null) {
        await _playWav(Uint8List.fromList(result.wav!));
      }
      setState(() {
        _testMessage = result.detail;
        _testPin = result.pin;
        if (result.warn || !result.ok) {
          _warned.add(part);
          _passed.remove(part);
        } else {
          _passed.add(part);
          _warned.remove(part);
        }
      });
      if (part == 'camera') {
        await Future<void>.delayed(Duration(seconds: (result.seconds ?? 4).round()));
      }
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _testMessage = error.toString();
        _warned.add(part);
      });
    } finally {
      _buttonTick?.cancel();
      _cameraSession?.close();
      _cameraSession = null;
      if (mounted) setState(() => _testing = null);
    }
  }

  Future<void> _playWav(Uint8List wav) async {
    if (wav.length < 44) return;
    final pcm = wav.sublist(44);
    final rate = ByteData.sublistView(wav).getUint32(24, Endian.little);
    _sound.play(pcm, rate == 0 ? 16000 : rate);
    await Future<void>.delayed(const Duration(seconds: 2));
    _sound.stop();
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
                  if (_warned.contains(part.name))
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: PixelIcon(Icons.warning, color: Pixel.gold),
                    ),
                  PixelIcon(
                    (_passed.contains(part.name) || part.ok)
                        ? Icons.check_circle
                        : Icons.cancel,
                    color: (_passed.contains(part.name) || part.ok)
                        ? Pixel.green
                        : Pixel.red,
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
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: Key('health-test-$part'),
                onPressed: _testing == null ? () => _runTest(part) : null,
                icon: const PixelIcon(Icons.play_arrow),
                label: Text(_testing == part ? 'Testing...' : 'Test'),
              ),
            ),
            if (_testing == part && part == 'button')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Press the button: $_buttonLeft s'),
              ),
            if (_testPin != null && _openPart == 'display' && part == 'display')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('PIN $_testPin', key: const Key('health-pin')),
              ),
            if (_cameraFrame != null && part == 'camera')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Image.memory(_cameraFrame!, height: 140, fit: BoxFit.contain),
              ),
            if (_testMessage != null && _openPart == part)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: Text(_testMessage!),
              ),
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
                IconButton(
                  key: Key('health-expand-$part'),
                  tooltip: 'Show More Logs',
                  onPressed: _logsLoading
                      ? null
                      : () => _loadPartLogs(part, _logLimit + _moreLimit),
                  icon: const PixelIcon(Icons.expand_more),
                ),
                if (_logLimit > _firstLimit)
                  IconButton(
                    key: Key('health-less-$part'),
                    tooltip: 'Show Less Logs',
                    onPressed: _showLess,
                    icon: const PixelIcon(Icons.expand_less),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
