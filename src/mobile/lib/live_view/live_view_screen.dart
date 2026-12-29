import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../demo/dummy_data.dart';
import 'cameras.dart';
import 'live_session.dart';
import 'machine_address.dart';
import 'sound_player.dart';

/// The machine's cameras and microphone, live.
///
/// Stories US-L01 and US-L02 in `spec/stories.md`. Recording (US-L03) is not
/// built yet.
class LiveViewScreen extends StatefulWidget {
  const LiveViewScreen({super.key, this.loadCameras = fetchCameras});

  /// Loads the machine camera list. Tests can pass a stub.
  final Future<CameraList> Function(Uri machine) loadCameras;

  @override
  State<LiveViewScreen> createState() => _LiveViewScreenState();
}

class _LiveViewScreenState extends State<LiveViewScreen> {
  static const _retryDelay = Duration(seconds: 2);

  final _address = TextEditingController();
  final _sound = SoundPlayer();
  late final AppLifecycleListener _lifecycle;

  /// The machine being watched, or null when stopped.
  Uri? _machine;
  LiveSession? _session;
  Timer? _retry;
  Uint8List? _frame;
  bool _lost = false;
  bool _muted = false;
  bool _demo = false;
  String? _addressError;
  List<MachineCamera> _cameras = const [];
  String? _cameraId;
  int _connectGen = 0;

  @override
  void initState() {
    super.initState();
    // Phones cut connections in the background, so reconnect on return.
    _lifecycle = AppLifecycleListener(
      onHide: _disconnect,
      onShow: () {
        if (_machine != null) _connect();
      },
    );
    loadMachineAddress().then((saved) {
      if (mounted && _address.text.isEmpty) _address.text = saved;
    });
  }

  @override
  void dispose() {
    _disconnect();
    _lifecycle.dispose();
    _address.dispose();
    super.dispose();
  }

  void _watch() {
    final machine = machineUri(_address.text);
    setState(() {
      _machine = machine;
      _lost = false;
      _demo = false;
      _addressError = machine == null
          ? 'Enter an address like 192.168.1.20'
          : null;
      _cameras = const [];
      _cameraId = null;
    });
    if (machine == null) return;
    FocusScope.of(context).unfocus();
    saveMachineAddress(_address.text.trim());
    _connect();
  }

  void _stop() {
    _disconnect();
    setState(() {
      _machine = null;
      _frame = null;
      _demo = false;
      _cameras = const [];
      _cameraId = null;
    });
  }

  void _showDemo() {
    _disconnect();
    setState(() {
      _demo = true;
      _machine = null;
      _frame = null;
      _lost = false;
      _addressError = null;
      _cameras = const [];
      _cameraId = null;
    });
  }

  void _selectCamera(String? id) {
    if (id == null || id == _cameraId) return;
    setState(() {
      _cameraId = id;
      _frame = null;
    });
    if (_machine != null) _connect();
  }

  void _connect() {
    _disconnect();
    final machine = _machine;
    if (machine == null) return;
    final gen = ++_connectGen;
    unawaited(_startSession(machine, gen));
  }

  Future<void> _startSession(Uri machine, int gen) async {
    try {
      final listed = await widget.loadCameras(machine);
      if (!mounted || gen != _connectGen || _machine == null) return;
      setState(() {
        _cameras = listed.cameras;
        final ids = listed.cameras.map((camera) => camera.id).toSet();
        if (_cameraId == null || !ids.contains(_cameraId)) {
          _cameraId = listed.main.isNotEmpty && ids.contains(listed.main)
              ? listed.main
              : (listed.cameras.isEmpty ? null : listed.cameras.first.id);
        }
      });
    } on Exception {
      // Older machines have no /cameras; /video still serves the default view.
    }
    if (!mounted || gen != _connectGen || _machine == null) return;
    _session = LiveSession(
      machine,
      cameraId: _cameraId,
      onFrame: _showFrame,
      onSound: (pcm, rate) {
        if (!_muted) _sound.play(pcm, rate);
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
    _retry = Timer(_retryDelay, _connect);
  }

  void _showFrame(Uint8List jpeg) {
    // Flutter would otherwise keep every past picture in its image cache.
    final old = _frame;
    if (old != null) MemoryImage(old).evict();
    setState(() {
      _frame = jpeg;
      _lost = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final watching = _machine != null || _demo;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Live view'),
        actions: [
          IconButton(
            tooltip: _muted ? 'Turn sound on' : 'Turn sound off',
            icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
            onPressed: () => setState(() => _muted = !_muted),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(color: Colors.black, child: _picture()),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _address,
            enabled: !watching,
            autocorrect: false,
            keyboardType: TextInputType.url,
            onSubmitted: (_) => _watch(),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Machine address',
              helperText: 'The IP address of the Pi or PC running CrowFeed',
              errorText: _addressError,
            ),
          ),
          if (watching && !_demo && _cameras.isNotEmpty) ...[
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Main view',
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _cameras.any((camera) => camera.id == _cameraId)
                      ? _cameraId
                      : _cameras.first.id,
                  items: [
                    for (final camera in _cameras)
                      DropdownMenuItem(
                        value: camera.id,
                        child: Text(camera.name),
                      ),
                  ],
                  onChanged: _selectCamera,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: watching ? _stop : _watch,
            icon: Icon(watching ? Icons.stop : Icons.play_arrow),
            label: Text(watching ? 'Stop' : 'Watch'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: watching ? null : _showDemo,
            child: const Text('Show dummy live view'),
          ),
        ],
      ),
    );
  }

  Widget _picture() {
    if (_demo) {
      return Image.asset(
        dummyStillAsset,
        fit: BoxFit.contain,
        semanticLabel: 'Dummy live picture',
      );
    }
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
    final message = switch ((_machine, _lost)) {
      (null, _) => 'Enter the address below, then tap Watch.',
      (_, false) => 'Connecting...',
      (_, true) =>
        "Can't reach the machine. Trying again...\n\n"
            'Check that CrowFeed is running and that this phone is on the '
            'same Wi-Fi.',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
      ),
    );
  }
}
