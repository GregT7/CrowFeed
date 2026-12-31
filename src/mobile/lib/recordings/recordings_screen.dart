import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../cache.dart';
import '../format.dart';
import '../live_view/live_session.dart';
import '../live_view/machine_address.dart';
import '../theme.dart';
import 'file_screen.dart';
import 'phone_export.dart';
import 'playback_screen.dart';
import 'recordings_client.dart';

/// Name of the saved recordings list in [AppCache].
const recordingsCacheKey = 'recordings';

/// Saved recordings: rename, sort, previews, playback, and export.
///
/// Stories US-L03 to US-L07 and US-L09 in `spec/stories.md`.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({
    super.key,
    this.client,
    this.phone = const PhoneExport(),
    this.pollEvery = const Duration(seconds: 2),
  });

  /// When set, skip the saved machine address. Used by tests.
  final RecordingsClient? client;
  final PhoneExport phone;
  final Duration pollEvery;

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
  String? _combinedFile;
  bool _showFiles = false;
  final _filePreviews = <String, Future<Uint8List>>{};
  final _pauses = ValueNotifier<int>(0);
  final _sources = <String>{...combineSources};
  AutoCombine _auto = const AutoCombine();
  String? _exportNote;
  String? _progress;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    if (_ownsClient) _client?.close();
    _pauses.dispose();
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
    _loadAuto();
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

  Future<void> _deleteFolder(RecordingFolder folder) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => PixelDialog(
        title: const Text('Delete Folder'),
        content: Text('Delete ${folder.name} and every file in it?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _client!.deleteFolder(folder.name);
      if (_open?.name == folder.name) _open = null;
      await _reload();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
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

  Future<void> _openFile(RecordingFolder folder, RecordingFile file) async {
    final client = _client;
    if (client == null) return;
    _pauses.value++;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            RecordingFileScreen(client: client, folder: folder, file: file),
      ),
    );
  }

  Future<void> _loadAuto() async {
    try {
      final auto = await _client!.autoCombine();
      if (!mounted) return;
      setState(() {
        _auto = auto;
        if (auto.enabled) {
          _sources
            ..clear()
            ..addAll(auto.sources);
        }
      });
    } on Exception {
      // Older machines have no combine settings.
    }
  }

  Future<void> _saveAuto(bool enabled) async {
    final client = _client;
    if (client == null) return;
    final sources = [
      for (final source in combineSources)
        if (_sources.contains(source)) source,
    ];
    if (enabled && !sources.any(videoSources.contains)) {
      setState(() => _error = 'Choose the camera or the screen.');
      return;
    }
    try {
      final saved = await client.saveAutoCombine(
        AutoCombine(
          enabled: enabled,
          sources: sources.any(videoSources.contains) ? sources : _auto.sources,
        ),
      );
      if (mounted) setState(() => _auto = saved);
    } on Exception catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  String _message(Exception error) => switch (error) {
    HttpException(:final message) => message,
    ExportException(:final message) => message,
    _ => "Couldn't finish the export. Check the connection to the machine.",
  };

  Future<void> _run(String progress, Future<String?> Function() task) async {
    setState(() {
      _busy = true;
      _error = null;
      _exportNote = null;
      _progress = progress;
    });
    try {
      final note = await task();
      if (mounted) setState(() => _exportNote = note);
    } on Exception catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  File _in(Directory dir, String name) =>
      File('${dir.path}${Platform.pathSeparator}$name');

  Future<void> _exportFiles(RecordingFolder folder, [RecordingFile? only]) {
    final client = _client!;
    final size = MediaQuery.sizeOf(context);
    final origin = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: 1,
      height: 1,
    );
    return _run('Downloading to this phone...', () async {
      final dir = await widget.phone.workspace(folder.name);
      final files = <File>[];
      for (final file in only == null ? folder.files : [only]) {
        final dest = _in(dir, file.name);
        await client.download(folder.name, file.name, dest);
        files.add(dest);
      }
      await widget.phone.saveFiles(files, origin: origin);
      return null;
    });
  }

  Future<void> _combine(RecordingFolder folder) async {
    final client = _client!;
    final sources = [
      for (final source in folder.combinable)
        if (_sources.contains(source)) source,
    ];
    if (!sources.any(videoSources.contains)) {
      setState(() => _error = 'Choose the camera or the screen.');
      return;
    }
    await _run('Combining on the machine...', () async {
      var status = await client.combineStatus(folder.name);
      final same =
          status.state == 'done' &&
          status.file != null &&
          status.sources.length == sources.length &&
          status.sources.every(sources.contains);
      if (!same && status.state != 'working') {
        status = await client.combine(folder.name, sources);
      }
      while (status.state == 'working') {
        await Future<void>.delayed(widget.pollEvery);
        if (!mounted) return null;
        status = await client.combineStatus(folder.name);
      }
      if (status.state != 'done') {
        throw ExportException(
          status.error.isEmpty
              ? "Couldn't combine this recording."
              : status.error,
        );
      }
      if (mounted) setState(() => _progress = 'Saving to Photos...');
      final dir = await widget.phone.workspace(folder.name);
      final video = _in(dir, '${folder.name}.mp4');
      await client.downloadCombined(folder.name, video);
      await widget.phone.saveVideo(video);
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // The next export clears it.
      }
      if (mounted) {
        setState(() => _combinedFile = status.file ?? '${folder.name}.mp4');
      }
      return 'Saved the combined video to Photos.';
    });
    if (mounted && _exportNote != null) {
      final note = _exportNote;
      await _reload();
      if (mounted) setState(() => _exportNote = note);
    }
  }

  Future<String?> _askName(String title, String current) async {
    final controller = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => PixelDialog(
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
    return PopScope(
      canPop: open == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _open = null);
      },
      child: _scaffold(open),
    );
  }

  Widget _scaffold(RecordingFolder? open) {
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        title: open == null
            ? const Text('Recordings')
            : Row(
                children: [
                  Expanded(
                    child: Text(open.name, overflow: TextOverflow.ellipsis),
                  ),
                  IconButton(
                    tooltip: 'Rename Folder',
                    icon: const PixelIcon(Icons.edit),
                    onPressed: () => _renameFolder(open),
                  ),
                ],
              ),
        leading: open == null
            ? null
            : IconButton(
                tooltip: 'Back to Folders',
                icon: const PixelIcon(Icons.arrow_back),
                onPressed: () => setState(() => _open = null),
              ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const PixelIcon(Icons.refresh),
            onPressed: _busy ? null : _reload,
          ),
        ],
      ),
      body: open == null ? _folderList() : _fileList(open),
      bottomNavigationBar: open == null ? null : _status(),
    );
  }

  Widget? _status() {
    final text = _progress ?? _error ?? _exportNote;
    if (text == null) return null;
    return SafeArea(
      child: Container(
        decoration: const PixelFill(frame: Pixel.edgeLight),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (_progress != null) ...[
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(text)),
          ],
        ),
      ),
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
              child: PixelDropdown<RecordingSortField>(
                label: 'Sort By',
                value: _sortField,
                options: const [
                  PixelOption(
                    RecordingSortField.created,
                    'Created',
                    icon: Icons.calendar_month,
                  ),
                  PixelOption(
                    RecordingSortField.updated,
                    'Updated',
                    icon: Icons.history,
                    color: Pixel.teal,
                  ),
                ],
                onChanged: (value) => setState(() => _sortField = value),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PixelDropdown<RecordingSortOrder>(
                label: 'Order',
                value: _sortOrder,
                options: const [
                  PixelOption(
                    RecordingSortOrder.descending,
                    'Newest',
                    icon: Icons.arrow_downward,
                    color: Pixel.green,
                  ),
                  PixelOption(
                    RecordingSortOrder.ascending,
                    'Oldest',
                    icon: Icons.arrow_upward,
                    color: Pixel.orange,
                  ),
                ],
                onChanged: (value) => setState(() => _sortOrder = value),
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
        horizontalTitleGap: 10,
        leading: _FolderArt(preview: preview),
        title: Text(folder.name),
        subtitle: Text(
          _inProgress(folder)
              ? 'Recording Now'
              : 'Created: ${formatClockTimestamp(folder.created)}\n'
                    'Last Updated: ${formatAgo(folder.updated)}',
          style: const TextStyle(fontSize: 15, color: Pixel.muted),
        ),
        isThreeLine: true,
        trailing: _inProgress(folder)
            ? null
            : IconButton(
                key: Key('delete-${folder.name}'),
                tooltip: 'Delete Folder',
                onPressed: _busy ? null : () => _deleteFolder(folder),
                icon: const PixelIcon(Icons.delete, color: Pixel.red),
              ),
        onTap: () => setState(() {
          _open = folder;
          _exportNote = null;
          _combinedFile = null;
          _showFiles = false;
        }),
      ),
    );
  }

  Widget _fileList(RecordingFolder folder) {
    final ready = !_busy && !_inProgress(folder);
    final client = _client;
    // A column keeps the player alive while the list scrolls.
    return SingleChildScrollView(
      key: PageStorageKey('folder:${folder.created}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _folderDetails(folder),
          if (_inProgress(folder))
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Stop this recording on Live to play or export it.'),
            )
          else if (client != null)
            RecordingPlayer(
              key: ValueKey(
                'player:${folder.created}:${folder.updated}:${_combinedFile ?? ''}',
              ),
              client: client,
              folder: folder.name,
              recording: folder,
              file: _combinedFile,
              pauses: _pauses,
            ),
          PixelTile(
            child: ListTile(
              key: const Key('files-toggle'),
              leading: const PixelIcon(Icons.description),
              title: Text('Files (${folder.files.length})'),
              trailing: AnimatedRotation(
                turns: _showFiles ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: const PixelIcon(Icons.expand_more),
              ),
              onTap: () => setState(() => _showFiles = !_showFiles),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_showFiles)
                  for (final file in folder.files) _fileTile(folder, file),
              ],
            ),
          ),
          const SizedBox(height: 6),
          PixelPanel(
            title: 'Combine Into Video',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final source in folder.combinable)
                  CheckboxListTile(
                    key: Key('source-$source'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(_sourceLabel(source)),
                    value: _sources.contains(source),
                    onChanged: _busy
                        ? null
                        : (value) => _toggleSource(source, value),
                  ),
                CheckboxListTile(
                  key: const Key('auto-combine'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto Combine New Recordings'),
                  value: _auto.enabled,
                  onChanged: _busy ? null : (on) => _saveAuto(on == true),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: ready ? () => _combine(folder) : null,
                  icon: const PixelIcon(Icons.photo_library),
                  label: const Text('Save Video to Photos'),
                ),
              ],
            ),
          ),
          FilledButton.icon(
            key: const Key('export-files'),
            style: FilledButton.styleFrom(
              backgroundColor: Pixel.teal,
              foregroundColor: Pixel.ink,
            ),
            onPressed: ready ? () => _exportFiles(folder) : null,
            icon: const PixelIcon(Icons.phone_iphone),
            label: const Text('Export Files to Phone'),
          ),
        ],
      ),
    );
  }

  Widget _folderDetails(RecordingFolder folder) {
    return PixelPanel(
      title: 'Recording',
      icon: Icons.movie,
      child: PixelGrid(
        children: [
          PixelStat(
            icon: Icons.calendar_month,
            label: 'Created At:',
            value: formatClockTimestamp(folder.created),
          ),
          PixelStat(
            icon: Icons.history,
            label: 'Last Updated:',
            value: formatAgo(folder.updated),
            color: Pixel.teal,
          ),
          PixelStat(
            icon: Icons.timer,
            label: 'Duration:',
            value: formatDuration(folder.duration),
            color: Pixel.blue,
          ),
          PixelStat(
            icon: Icons.description,
            label: 'Total Files:',
            value: '${folder.fileCount}',
            color: Pixel.purple,
          ),
          PixelStat(
            icon: Icons.storage,
            label: 'Total Memory:',
            value: formatBytes(folder.memory),
            color: Pixel.pink,
          ),
          PixelStat(
            icon: Icons.casino,
            label: 'Total Rolls:',
            value: '${folder.rolls}',
            color: Pixel.orange,
          ),
          PixelStat(
            icon: Icons.restaurant,
            label: 'Food Dispensed:',
            value: '${folder.foodDispensed}',
            color: Pixel.green,
          ),
          PixelStat(
            icon: Icons.emoji_events,
            label: 'Total Wins:',
            value: '${folder.wins}',
            color: Pixel.gold,
          ),
        ],
      ),
    );
  }

  String _sourceLabel(String source) => switch (source) {
    'camera' => 'Main Camera',
    'screen' => 'Game Display',
    'mic' => 'Microphone',
    'speaker' => 'Game Sound',
    _ => titleCase(source),
  };

  Widget _fileTile(RecordingFolder folder, RecordingFile file) {
    final (_, accent) = fileStyle(file);
    return PixelTile(
      key: Key('file-${file.name}'),
      border: accent,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 8),
        onTap: _inProgress(folder) ? null : () => _openFile(folder, file),
        leading: SizedBox(
          width: 56,
          height: 56,
          child: _filePreview(folder, file),
        ),
        title: Text(file.name),
        subtitle: Text(
          titleCase(file.kind),
          style: TextStyle(color: Color.lerp(accent, Colors.white, 0.3)),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Export File to Phone',
              icon: const PixelIcon(Icons.ios_share),
              onPressed: _busy || _inProgress(folder)
                  ? null
                  : () => _exportFiles(folder, file),
            ),
            IconButton(
              tooltip: 'Rename File',
              icon: const PixelIcon(Icons.edit),
              onPressed: () => _renameFile(folder, file),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filePreview(RecordingFolder folder, RecordingFile file) {
    final client = _client;
    final (icon, accent) = fileStyle(file);
    final fallback = Center(child: PixelIcon(icon, size: 40, color: accent));
    if (file.kind != 'video' && file.kind != 'still') return fallback;
    if (client == null || _inProgress(folder)) return fallback;
    final key = folder.mediaKey('file:${file.name}', file.size);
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
          frameBuilder: (context, child, frame, _) {
            if (frame == null) return fallback;
            return Stack(
              fit: StackFit.expand,
              children: [
                child,
                Align(
                  alignment: Alignment.bottomRight,
                  child: Container(
                    color: Pixel.field,
                    padding: const EdgeInsets.all(2),
                    child: PixelIcon(icon, size: 20, color: accent),
                  ),
                ),
              ],
            );
          },
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
  }

  void _toggleSource(String source, bool? value) {
    setState(() {
      if (value == true) {
        _sources.add(source);
      } else {
        _sources.remove(source);
      }
    });
    if (_auto.enabled) _saveAuto(true);
  }
}

/// A large pixel folder holding a small framed preview.
class _FolderArt extends StatelessWidget {
  const _FolderArt({this.preview});

  final Uint8List? preview;

  @override
  Widget build(BuildContext context) {
    final bytes = preview;
    return SizedBox(
      width: 80,
      height: 56,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The folder glyph fills 14 of 16 columns and 10 of 16 rows.
          const Positioned(
            left: -5,
            top: -17,
            child: PixelIcon(Icons.folder, size: 90, color: Pixel.gold),
          ),
          const Positioned(
            left: 1,
            top: 51,
            right: 1,
            height: 5,
            child: ColoredBox(color: Pixel.goldDark),
          ),
          if (bytes != null)
            Positioned(
              left: 16,
              top: 13,
              width: 48,
              height: 34,
              child: Container(
                key: const Key('folder-preview'),
                decoration: BoxDecoration(
                  color: Pixel.field,
                  border: Border.all(color: Pixel.ink, width: 2),
                ),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
