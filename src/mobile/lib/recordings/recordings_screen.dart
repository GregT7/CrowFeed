import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import 'playback_screen.dart';
import 'recordings_client.dart';

/// Saved recordings: start and stop, rename, sort, previews, playback, and export.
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
  RecordingsClient? _client;
  bool _ownsClient = false;
  RecordingList? _list;
  RecordingFolder? _open;
  String? _error;
  bool _busy = false;
  RecordingSortField _sortField = RecordingSortField.created;
  RecordingSortOrder _sortOrder = RecordingSortOrder.descending;
  final _previews = <String, Uint8List>{};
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
      await _reload();
      return;
    }
    final saved = await loadMachineAddress();
    final machine = machineUri(saved);
    if (!mounted) return;
    if (machine == null) {
      setState(() {
        _error = 'Watch the machine on Live first so this phone knows its address.';
      });
      return;
    }
    _client = RecordingsClient(machine);
    _ownsClient = true;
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
      await _loadPreviews(list.folders);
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

  Future<void> _loadPreviews(List<RecordingFolder> folders) async {
    final client = _client;
    if (client == null) return;
    for (final folder in folders) {
      try {
        final bytes = await client.preview(folder.name);
        if (!mounted) return;
        setState(() => _previews[folder.name] = bytes);
      } on Exception {
        // A missing still leaves the folder icon in place.
      }
    }
  }

  Future<void> _toggleRecord() async {
    final client = _client;
    final list = _list;
    if (client == null || list == null) return;
    setState(() => _busy = true);
    try {
      if (list.recording) {
        await client.stop();
      } else {
        await client.start();
      }
      await _reload();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _renameFolder(RecordingFolder folder) async {
    final name = await _askName('Rename folder', folder.name);
    if (name == null || name == folder.name) return;
    try {
      await _client!.renameFolder(folder.name, name);
      _previews.remove(folder.name);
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
    final name = await _askName('Rename file', file.name);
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
        builder: (context) => PlaybackScreen(client: client, folder: folder.name),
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
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Name',
          ),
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
                tooltip: 'Back to folders',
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
    final recording = list?.recording ?? false;
    final folders = list == null
        ? const <RecordingFolder>[]
        : sortFolders(list.folders, _sortField, _sortOrder);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: _client == null || _busy || list == null
              ? null
              : _toggleRecord,
          icon: Icon(recording ? Icons.stop : Icons.fiber_manual_record),
          label: Text(recording ? 'Stop recording' : 'Start recording'),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<RecordingSortField>(
          initialValue: _sortField,
          isExpanded: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Sort by',
          ),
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
        const SizedBox(height: 12),
        DropdownButtonFormField<RecordingSortOrder>(
          initialValue: _sortOrder,
          isExpanded: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Order',
          ),
          items: const [
            DropdownMenuItem(
              value: RecordingSortOrder.descending,
              child: Text('Descending'),
            ),
            DropdownMenuItem(
              value: RecordingSortOrder.ascending,
              child: Text('Ascending'),
            ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _sortOrder = value);
          },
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
    final preview = _previews[folder.name];
    return ListTile(
      contentPadding: EdgeInsets.zero,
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
      subtitle: Text('Created ${folder.created}\nUpdated ${folder.updated}'),
      isThreeLine: true,
      trailing: IconButton(
        tooltip: 'Rename folder',
        icon: const Icon(Icons.edit),
        onPressed: () => _renameFolder(folder),
      ),
      onTap: () => setState(() => _open = folder),
    );
  }

  Widget _fileList(RecordingFolder folder) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _renameFolder(folder),
            icon: const Icon(Icons.edit),
            label: const Text('Rename folder'),
          ),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : () => _play(folder),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Play recording'),
        ),
        const SizedBox(height: 16),
        for (final file in folder.files) _fileTile(folder, file),
        const SizedBox(height: 16),
        const Text('Combined export'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Camera'),
          value: _exportSources.contains('camera'),
          onChanged: (value) => _toggleSource('camera', value),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mic'),
          value: _exportSources.contains('mic'),
          onChanged: (value) => _toggleSource('mic', value),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Logs'),
          value: _exportSources.contains('logs'),
          onChanged: (value) => _toggleSource('logs', value),
        ),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : () => _export(folder),
          icon: const Icon(Icons.download),
          label: const Text('Export combined file'),
        ),
        if (_exportNote != null) ...[
          const SizedBox(height: 8),
          Text(_exportNote!),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!),
        ],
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
      subtitle: Text(file.kind),
      trailing: IconButton(
        tooltip: 'Rename file',
        icon: const Icon(Icons.edit),
        onPressed: () => _renameFile(folder, file),
      ),
    );
  }

  Widget _filePreview(RecordingFolder folder, RecordingFile file) {
    if (file.kind == 'video' || file.kind == 'still') {
      return FutureBuilder<Uint8List>(
        future: _client?.preview(
          folder.name,
          file.kind == 'still' ? file.name : file.name,
        ),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null || bytes.length < 2) {
            return Icon(
              file.kind == 'still' ? Icons.image : Icons.movie,
              size: 40,
            );
          }
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Icon(
              file.kind == 'still' ? Icons.image : Icons.movie,
              size: 40,
            ),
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
