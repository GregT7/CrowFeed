import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../theme.dart';
import 'playback_screen.dart';
import 'recordings_client.dart';

/// Name of the saved recordings list in [AppCache].
const recordingsCacheKey = 'recordings';

/// Saved recordings: rename, sort, previews, playback, and export.
///
/// Stories US-L03 to US-L07 and US-L09 in `spec/stories.md`.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key, this.client});

  /// When set, skip the saved machine address. Used by tests.
  final RecordingsClient? client;

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  final _cache = AppCache.instance;
  RecordingsClient? _client;
  bool _ownsClient = false;
  RecordingList? _list;
  RecordingFolder? _open;
  String? _error;
  bool _busy = false;
  RecordingSortField _sortField = RecordingSortField.created;
  RecordingSortOrder _sortOrder = RecordingSortOrder.descending;
  final _previews = <String, Uint8List>{};
  final _filePreviews = <String, Future<Uint8List>>{};
  final _exportSources = <String>{'camera', 'mic', 'logs'};
  String? _exportNote;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    if (_ownsClient) _client?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    if (widget.client != null) {
      _client = widget.client;
      _ownsClient = false;
    } else {
      final saved = await loadMachineAddress();
      final machine = machineUri(saved);
      if (!mounted) return;
      if (machine == null) {
        setState(() {
          _error = 'Connect to the machine on Live first so this phone knows its address.';
        });
        return;
      }
      _client = RecordingsClient(machine);
      _ownsClient = true;
    }
    final known = await _cache.read(
      _client!.machine,
      recordingsCacheKey,
      RecordingList.fromJson,
    );
    if (!mounted) return;
    if (known != null) {
      setState(() => _list = known.value);
      if (known.fresh) {
        await _loadPreviews(known.value);
        return;
      }
    }
    await _reload();
  }

  Future<void> _reload() async {
    final client = _client;
    if (client == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final list = await client.list();
      _cache.write(client.machine, recordingsCacheKey, list.toJson());
      if (!mounted) return;
      setState(() {
        _list = list;
        if (_open != null) {
          RecordingFolder? match;
          for (final folder in list.folders) {
            if (folder.name == _open!.name) match = folder;
          }
          _open = match;
        }
      });
      await _loadPreviews(list);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _error =
            "Can't reach the machine. Check that CrowFeed is running and that "
            'this phone is on the same Wi-Fi.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _inProgress(RecordingFolder folder) =>
      _list?.recording == true && _list?.current == folder.name;

  Future<void> _loadPreviews(RecordingList list) async {
    final client = _client;
    if (client == null) return;
    for (final folder in list.folders) {
      if (list.recording && list.current == folder.name) continue;
      var size = 0;
      for (final file in folder.files) {
        if (file.name == folder.mainStill) size = file.size;
      }
      try {
        final bytes = await _cache.media(
          client.machine,
          folder.mediaKey('preview', size),
          () => client.preview(folder.name),
        );
        if (!mounted) return;
        setState(() => _previews[folder.created] = bytes);
      } on Exception {
        // A missing still leaves the folder icon in place.
      }
    }
  }

  Future<void> _renameFolder(RecordingFolder folder) async {
    final name = await _askName('Rename Folder', folder.name);
    if (name == null || name == folder.name) return;
    try {
      await _client!.renameFolder(folder.name, name);
      if (_open?.name == folder.name) {
        _open = null;
      }
      await _reload();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _renameFile(RecordingFolder folder, RecordingFile file) async {
    final name = await _askName('Rename File', file.name);
    if (name == null || name == file.name) return;
    try {
      await _client!.renameFile(folder.name, file.name, name);
      await _reload();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _play(RecordingFolder folder) async {
    final client = _client;
    if (client == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PlaybackScreen(
          client: client,
          folder: folder.name,
          recording: folder,
        ),
      ),
    );
  }

  Future<void> _export(RecordingFolder folder) async {
    final client = _client;
    if (client == null) return;
    if (_exportSources.isEmpty) {
      setState(() => _error = 'Choose at least one source to export.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _exportNote = null;
    });
    try {
      final sources = [
        for (final source in const ['camera', 'mic', 'logs'])
          if (_exportSources.contains(source)) source,
      ];
      final result = await client.exportCombined(folder.name, sources);
      final bytes = await client.fetchExport(folder.name);
      final path =
          '${Directory.systemTemp.path}${Platform.pathSeparator}${folder.name}_${result.file}';
      await File(path).writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      setState(() => _exportNote = 'Saved ${result.file} to $path');
      await _reload();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  Future<String?> _askName(String title, String current) async {
    final controller = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    controller.dispose();
    return name;
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    return Scaffold(
      appBar: AppBar(
        title: Text(open == null ? 'Recordings' : open.name),
        leading: open == null
            ? null
            : IconButton(
                tooltip: 'Back to Folders',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _open = null),
              ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _busy ? null : _reload,
          ),
        ],
      ),
      body: open == null ? _folderList() : _fileList(open),
    );
  }

  Widget _folderList() {
    final list = _list;
    final folders = list == null
        ? const <RecordingFolder>[]
        : sortFolders(list.folders, _sortField, _sortOrder);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<RecordingSortField>(
                initialValue: _sortField,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Sort By'),
                items: const [
                  DropdownMenuItem(
                    value: RecordingSortField.created,
                    child: Text('Created'),
                  ),
                  DropdownMenuItem(
                    value: RecordingSortField.updated,
                    child: Text('Updated'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _sortField = value);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<RecordingSortOrder>(
                initialValue: _sortOrder,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Order'),
                items: const [
                  DropdownMenuItem(
                    value: RecordingSortOrder.descending,
                    child: Text('Newest'),
                  ),
                  DropdownMenuItem(
                    value: RecordingSortOrder.ascending,
                    child: Text('Oldest'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _sortOrder = value);
                },
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, textAlign: TextAlign.center),
        ],
        const SizedBox(height: 16),
        if (list != null && folders.isEmpty && _error == null)
          const Text('No recordings yet.', textAlign: TextAlign.center),
        for (final folder in folders) _folderTile(folder),
      ],
    );
  }

  Widget _folderTile(RecordingFolder folder) {
    final preview = _previews[folder.created];
    return PixelTile(
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 8),
        leading: SizedBox(
          width: 56,
          height: 56,
          child: preview == null
              ? const Icon(Icons.folder, size: 40)
              : Image.memory(
                  preview,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.folder, size: 40),
                ),
        ),
        title: Text(folder.name),
        subtitle: Text(
          _inProgress(folder)
              ? 'Recording Now'
              : 'Created ${formatTimestamp(folder.created)}\n'
                    'Updated ${formatTimestamp(folder.updated)}',
          style: const TextStyle(fontSize: 15, color: Pixel.muted),
        ),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: 'Rename Folder',
          icon: const Icon(Icons.edit),
          onPressed: () => _renameFolder(folder),
        ),
        onTap: () => setState(() {
          _open = folder;
          _exportNote = null;
        }),
      ),
    );
  }

  Widget _fileList(RecordingFolder folder) {
    final ready = !_busy && !_inProgress(folder);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_inProgress(folder))
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('Stop this recording on Live to play or export it.'),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _renameFolder(folder),
            icon: const Icon(Icons.edit),
            label: const Text('Rename Folder'),
          ),
        ),
        FilledButton.icon(
          onPressed: ready ? () => _play(folder) : null,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Play Recording'),
        ),
        const SizedBox(height: 16),
        for (final file in folder.files) _fileTile(folder, file),
        const SizedBox(height: 16),
        PixelPanel(
          title: 'Combined Export',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final source in const ['camera', 'mic', 'logs'])
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(titleCase(source)),
                  value: _exportSources.contains(source),
                  onChanged: (value) => _toggleSource(source, value),
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: ready ? () => _export(folder) : null,
                icon: const Icon(Icons.download),
                label: const Text('Export Combined File'),
              ),
            ],
          ),
        ),
        if (_exportNote != null) ...[
          Text(_exportNote!),
          const SizedBox(height: 8),
        ],
        if (_error != null) Text(_error!),
      ],
    );
  }

  Widget _fileTile(RecordingFolder folder, RecordingFile file) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(
        width: 56,
        height: 56,
        child: _filePreview(folder, file),
      ),
      title: Text(file.name),
      subtitle: Text(titleCase(file.kind)),
      trailing: IconButton(
        tooltip: 'Rename File',
        icon: const Icon(Icons.edit),
        onPressed: () => _renameFile(folder, file),
      ),
    );
  }

  Widget _filePreview(RecordingFolder folder, RecordingFile file) {
    final client = _client;
    if (file.kind == 'video' || file.kind == 'still') {
      final fallback = Icon(
        file.kind == 'still' ? Icons.image : Icons.movie,
        size: 40,
      );
      if (client == null || _inProgress(folder)) return fallback;
      final key = folder.mediaKey('file:${file.kind}', file.size);
      final future = _filePreviews[key] ??= _cache.media(
        client.machine,
        key,
        () => client.preview(folder.name, file.name),
      );
      return FutureBuilder<Uint8List>(
        future: future,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null || bytes.length < 2) return fallback;
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          );
        },
      );
    }
    final icon = switch (file.kind) {
      'audio' => Icons.audiotrack,
      'logs' => Icons.list_alt,
      'meta' => Icons.description,
      'export' => Icons.archive,
      _ => Icons.insert_drive_file,
    };
    return Icon(icon, size: 40);
  }

  void _toggleSource(String source, bool? value) {
    setState(() {
      if (value == true) {
        _exportSources.add(source);
      } else {
        _exportSources.remove(source);
      }
    });
  }
}
