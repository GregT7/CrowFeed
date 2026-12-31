import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../logs/logs_client.dart';
import '../theme.dart';
import 'playback_screen.dart';
import 'recordings_client.dart';

/// How a recording file is shown.
enum FileView { video, audio, image, json, log, text }

FileView fileView(RecordingFile file) {
  final name = file.name.toLowerCase();
  if (name.endsWith('.json')) return FileView.json;
  if (name.endsWith('.jsonl')) return FileView.log;
  if (name.endsWith('.jpg') ||
      name.endsWith('.jpeg') ||
      name.endsWith('.png')) {
    return FileView.image;
  }
  if (name.endsWith('.wav')) return FileView.audio;
  if (file.kind == 'video') return FileView.video;
  return FileView.text;
}

/// The icon and accent color for a kind of recording file.
(IconData, Color) fileStyle(RecordingFile file) {
  final name = file.name.toLowerCase();
  if (name.endsWith('.json')) return (Icons.data_object, Pixel.orange);
  if (name.endsWith('.jsonl')) return (Icons.list_alt, Pixel.green);
  return switch (file.kind) {
    'video' => (Icons.movie, Pixel.pink),
    'still' => (Icons.image, Pixel.blue),
    'audio' => (Icons.audiotrack, Pixel.teal),
    'logs' => (Icons.text_snippet, Pixel.green),
    'meta' => (Icons.description, Pixel.orange),
    'export' => (Icons.archive, Pixel.purple),
    _ => (Icons.insert_drive_file, Pixel.gold),
  };
}

/// A readable Title Case name for a file, such as `Main Camera`.
String fileTitle(String name) {
  final dot = name.lastIndexOf('.');
  final title = titleCase(dot > 0 ? name.substring(0, dot) : name);
  return title.isEmpty ? name : title;
}

const _pretty = JsonEncoder.withIndent('  ');

/// Indented JSON, or [text] unchanged if it is not JSON.
String prettyJson(String text) {
  try {
    return _pretty.convert(jsonDecode(text));
  } on FormatException {
    return text;
  }
}

/// One line of a `.jsonl` file.
class LogEntry {
  const LogEntry({
    this.time = '',
    this.event = '',
    this.part = '',
    this.details = '',
    this.json,
  });

  final String time;
  final String event;
  final String part;
  final String details;

  /// The prettified entry when it has no event to show.
  final String? json;
}

const _quietFields = {
  'timestamp',
  'time',
  'event_type',
  'event',
  'cue',
  'part',
  'detail',
  'details',
  'message',
  'ok',
  'foods_dispensed',
  'rolls_left',
  'grid',
  'remaining_stock',
  'total_rewards',
  'locked_press',
  'stopped_press',
  'extras',
};

bool _empty(Object? value) =>
    value == null ||
    value == '' ||
    (value is List && value.isEmpty) ||
    (value is Map && value.isEmpty);

String _show(Object? value) => switch (value) {
  double() => value.toStringAsFixed(2),
  String() => value,
  num() || bool() => '$value',
  _ => jsonEncode(value),
};

String _time(Object? value) {
  if (value == null) return '';
  if (value is num) {
    if (value < 1000000000) return '${value.toStringAsFixed(2)}s';
    return formatDateTime(
      DateTime.fromMillisecondsSinceEpoch((value * 1000).round()),
    );
  }
  return formatTimestamp('$value');
}

List<LogEntry> parseLogEntries(String text) {
  final entries = <LogEntry>[];
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    Object? data;
    try {
      data = jsonDecode(line);
    } on FormatException {
      entries.add(LogEntry(json: line));
      continue;
    }
    if (data is! Map) {
      entries.add(LogEntry(json: _pretty.convert(data)));
      continue;
    }
    final map = Map<String, dynamic>.from(data);
    final event = map['event_type'] ?? map['event'] ?? map['cue'];
    if (_empty(event)) {
      entries.add(LogEntry(json: _pretty.convert(map)));
      continue;
    }
    final log = LogEvent.fromJson({...map, 'event_type': event});
    final extras = map['extras'] is Map ? map['extras'] as Map : const {};
    final fields = {...map, ...Map<String, dynamic>.from(extras)};
    final details = [
      if (log.details.isNotEmpty) log.details,
      if (!_empty(fields['details'])) _show(fields['details']),
      if (!_empty(fields['message'])) _show(fields['message']),
      for (final MapEntry(:key, :value) in fields.entries)
        if (!_quietFields.contains(key) && !_empty(value))
          '${titleCase(key)}: ${_show(value)}',
    ];
    entries.add(
      LogEntry(
        time: _time(map['timestamp'] ?? map['time']),
        event: titleCase('$event'),
        part: titleCase(log.part),
        details: details.join(', '),
      ),
    );
  }
  return entries;
}

/// Shows one file from a recording folder.
class RecordingFileScreen extends StatefulWidget {
  const RecordingFileScreen({
    super.key,
    required this.client,
    required this.folder,
    required this.file,
  });

  final RecordingsClient client;
  final RecordingFolder folder;
  final RecordingFile file;

  @override
  State<RecordingFileScreen> createState() => _RecordingFileScreenState();
}

class _RecordingFileScreenState extends State<RecordingFileScreen> {
  late final FileView _view = fileView(widget.file);
  Uint8List? _bytes;
  String _text = '';
  bool _binary = false;
  List<LogEntry> _entries = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_view != FileView.video && _view != FileView.audio) _load();
  }

  Future<void> _load() async {
    final folder = widget.folder;
    final file = widget.file;
    try {
      final bytes = await AppCache.instance.media(
        widget.client.machine,
        folder.mediaKey('open:${file.name}:${folder.updated}', file.size),
        () => widget.client.fetchFile(folder.name, file.name),
        keepInMemory: false,
      );
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        if (_view == FileView.image) return;
        _binary = bytes.take(4096).contains(0);
        final text = utf8.decode(bytes, allowMalformed: true);
        if (_view == FileView.log) {
          _entries = parseLogEntries(text);
        } else {
          _text = _view == FileView.json ? prettyJson(text) : text;
        }
      });
    } on Exception {
      if (mounted) setState(() => _error = "Couldn't open this file.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = fileTitle(widget.file.name);
    final (_, accent) = fileStyle(widget.file);
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        leading: IconButton(
          tooltip: 'Back to Folder',
          icon: const PixelIcon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(title),
      ),
      body: SafeArea(child: _body(title, accent)),
    );
  }

  Widget _body(String title, Color accent) {
    if (_view == FileView.video || _view == FileView.audio) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          RecordingPlayer(
            client: widget.client,
            folder: widget.folder.name,
            recording: widget.folder,
            file: widget.file.name,
            title: _view == FileView.video ? 'Video' : 'Audio',
          ),
        ],
      );
    }
    if (_error != null) return _note(_error!);
    final bytes = _bytes;
    if (bytes == null) {
      return const Center(child: CircularProgressIndicator());
    }
    switch (_view) {
      case FileView.image:
        return ColoredBox(
          color: Pixel.field,
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 8,
            child: SizedBox.expand(
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                semanticLabel: title,
                errorBuilder: (_, _, _) => _note("Couldn't show this image."),
              ),
            ),
          ),
        );
      case FileView.log:
        if (_entries.isEmpty) return _note('This log is empty.');
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: _entries.length,
          itemBuilder: (context, index) => _entry(_entries[index], accent),
        );
      default:
        if (_binary) return _note("This file can't be shown here.");
        if (_text.isEmpty) return _note('This file is empty.');
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: PixelPanel(
            title: _view == FileView.json ? 'JSON' : 'Text',
            accent: accent,
            child: SelectableText(_text, style: _mono),
          ),
        );
    }
  }

  static const _mono = TextStyle(
    fontFamily: pixelFont,
    fontSize: 17,
    color: Pixel.cream,
  );

  Widget _entry(LogEntry entry, Color accent) {
    final json = entry.json;
    if (json != null) {
      return PixelTile(
        border: accent,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: SelectableText(json, style: _mono),
        ),
      );
    }
    return PixelTile(
      border: accent,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.event,
                    style: const TextStyle(
                      fontFamily: pixelFont,
                      fontSize: 20,
                      color: Pixel.goldLight,
                    ),
                  ),
                ),
                if (entry.part.isNotEmpty)
                  Text(
                    entry.part,
                    style: TextStyle(
                      fontFamily: pixelFont,
                      fontSize: 17,
                      color: Color.lerp(
                        Pixel.accentFor(entry.part),
                        Colors.white,
                        0.3,
                      ),
                    ),
                  ),
              ],
            ),
            if (entry.time.isNotEmpty)
              Text(
                entry.time,
                style: const TextStyle(
                  fontFamily: pixelFont,
                  fontSize: 15,
                  color: Pixel.muted,
                ),
              ),
            if (entry.details.isNotEmpty) ...[
              const SizedBox(height: 4),
              FoodText(entry.details, style: _mono),
            ],
          ],
        ),
      ),
    );
  }

  Widget _note(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
