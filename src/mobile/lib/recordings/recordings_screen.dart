import 'package:material_ui/material_ui.dart';

import '../demo/dummy_data.dart';

/// Saved recordings with dummy folders so the phone can show the screen
/// before the Pi is on Wi-Fi.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key});

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  final _folders = dummyRecordings();
  DummyRecording? _open;
  bool _recording = false;
  String _sortField = 'created';
  bool _descending = true;

  List<DummyRecording> get _sorted {
    final copy = [..._folders];
    copy.sort((a, b) {
      final left = _sortField == 'updated' ? a.updated : a.created;
      final right = _sortField == 'updated' ? b.updated : b.created;
      return _descending ? right.compareTo(left) : left.compareTo(right);
    });
    return copy;
  }

  Future<void> _renameFolder(DummyRecording folder) async {
    final name = await _askName('Rename folder', folder.name);
    if (name == null || name.isEmpty || name == folder.name) return;
    setState(() {
      folder.name = name;
      folder.updated = '2026-12-29 01:24';
    });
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
      ),
      body: open == null ? _folderList() : _fileList(open),
    );
  }

  Widget _folderList() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Dummy data. The Pi is not required for this screen.'),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => setState(() => _recording = !_recording),
          icon: Icon(_recording ? Icons.stop : Icons.fiber_manual_record),
          label: Text(_recording ? 'Stop recording' : 'Start recording'),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _sortField,
          isExpanded: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Sort by',
          ),
          items: const [
            DropdownMenuItem(value: 'created', child: Text('Created')),
            DropdownMenuItem(value: 'updated', child: Text('Updated')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _sortField = value);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<bool>(
          initialValue: _descending,
          isExpanded: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Order',
          ),
          items: const [
            DropdownMenuItem(value: true, child: Text('Descending')),
            DropdownMenuItem(value: false, child: Text('Ascending')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _descending = value);
          },
        ),
        const SizedBox(height: 16),
        for (final folder in _sorted) _folderTile(folder),
      ],
    );
  }

  Widget _folderTile(DummyRecording folder) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.asset(
          dummyStillAsset,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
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

  Widget _fileList(DummyRecording folder) {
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
        for (final file in folder.files) _fileTile(file),
      ],
    );
  }

  Widget _fileTile(DummyRecordingFile file) {
    final preview = file.kind == 'video' || file.kind == 'still';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: preview
          ? ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                dummyStillAsset,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
              ),
            )
          : Icon(
              file.kind == 'audio' ? Icons.audiotrack : Icons.list_alt,
              size: 40,
            ),
      title: Text(file.name),
      subtitle: Text(file.kind),
    );
  }
}
