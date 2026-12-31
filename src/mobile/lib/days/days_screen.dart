import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../theme.dart';
import 'feed_log.dart';

/// Calendar cell colors.
abstract final class DayColors {
  static const past = Color(0xFF0E1533);
  static const pastEdge = Color(0xFF2C3B70);
  static const upcoming = Color(0xFF55648A);
  static const upcomingEdge = Color(0xFF8493B8);
  static const today = Pixel.gold;
  static const todayEdge = Pixel.goldLight;
  static const selected = Color(0xFF0F8F9E);
  static const selectedEdge = Colors.white;
}

/// Operator feeding calendar stored on the phone.
class DaysScreen extends StatefulWidget {
  const DaysScreen({
    super.key,
    this.loadLogs = loadFeedLogs,
    this.saveLogs = saveFeedLogs,
    this.loadNotes = loadDayNotes,
    this.saveNotes = saveDayNotes,
    this.now,
  });

  final Future<List<FeedLog>> Function() loadLogs;
  final Future<void> Function(List<FeedLog> logs) saveLogs;
  final Future<DayNotes> Function() loadNotes;
  final Future<void> Function(DayNotes notes) saveNotes;
  final DateTime Function()? now;

  @override
  State<DaysScreen> createState() => _DaysScreenState();
}

class _DaysScreenState extends State<DaysScreen> {
  List<FeedLog> _logs = [];
  DayNotes _notes = {};
  late DateTime _month;
  DateTime? _selected;
  bool _loading = true;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final now = _now;
    _month = DateTime(now.year, now.month);
    _reload();
  }

  Future<void> _reload() async {
    final logs = await widget.loadLogs();
    final notes = await widget.loadNotes();
    if (!mounted) return;
    setState(() {
      _logs = [...logs]..sort((a, b) => a.at.compareTo(b.at));
      _notes = {...notes};
      _loading = false;
    });
  }

  Future<void> _persist(List<FeedLog> logs) async {
    logs.sort((a, b) => a.at.compareTo(b.at));
    await widget.saveLogs(logs);
    if (!mounted) return;
    setState(() => _logs = logs);
  }

  List<FeedLog> _logsOn(DateTime day) => [
    for (final log in _logs)
      if (log.day == day) log,
  ];

  Future<void> _openDay(DateTime day) async {
    setState(() => _selected = day);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        return _DaySheet(
          day: day,
          logs: () => _logsOn(day),
          notes: () => _notes[dayKey(day)] ?? const [],
          onEdit: (log) => _editLog(day, existing: log),
          onDelete: _deleteLog,
          onNotes: (notes) => _saveNotes(day, notes),
        );
      },
    );
    if (saved != true || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Pixel.selected,
          content: Row(
            children: [
              PixelIcon(Icons.check_circle, color: Pixel.green),
              SizedBox(width: 10),
              Expanded(child: Text('Note saved')),
            ],
          ),
        ),
      );
  }

  Future<void> _editLog(DateTime day, {FeedLog? existing}) async {
    if (existing == null && _logsOn(day).isNotEmpty) return;
    final saved = await showDialog<FeedLog>(
      context: context,
      builder: (context) => _LogEditor(day: day, existing: existing, now: _now),
    );
    if (saved == null) return;
    await _persist([
      for (final log in _logs)
        if (log.id != saved.id) log,
      saved,
    ]);
  }

  Future<void> _deleteLog(FeedLog log) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => PixelDialog(
        title: const Text('Delete Feeding Result'),
        accent: Pixel.red,
        content: const Text('Delete this feeding result?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-log'),
            style: FilledButton.styleFrom(
              backgroundColor: Pixel.red,
              foregroundColor: Pixel.cream,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _persist([
      for (final item in _logs)
        if (item.id != log.id) item,
    ]);
  }

  Future<void> _saveNotes(DateTime day, List<String> notes) async {
    final next = {..._notes};
    final key = dayKey(day);
    if (notes.isEmpty) {
      next.remove(key);
    } else {
      next[key] = notes;
    }
    await widget.saveNotes(next);
    if (!mounted) return;
    setState(() => _notes = next);
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final stats = monthStats(_logs, _month, now);
    final today = DateTime(now.year, now.month, now.day);
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const PixelBar(),
        title: const Text('Days'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                  decoration: const PixelFill(),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous Month',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _month = DateTime(_month.year, _month.month - 1);
                        }),
                        icon: const PixelIcon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          '${_monthName(_month.month)} ${_month.year}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next Month',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _month = DateTime(_month.year, _month.month + 1);
                        }),
                        icon: const PixelIcon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      for (final label in const [
                        'Su',
                        'Mo',
                        'Tu',
                        'We',
                        'Th',
                        'Fr',
                        'Sa',
                      ])
                        Expanded(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Pixel.muted),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
                    child: _grid(today),
                  ),
                ),
                Container(
                  key: const Key('day-stats'),
                  width: double.infinity,
                  decoration: const PixelFill(
                    frame: Pixel.edgeLight,
                    width: 3,
                  ),
                  padding: const EdgeInsets.all(6),
                  child: PixelGrid(
                    gap: 4,
                    children: [
                      PixelStat(
                        icon: Icons.calendar_month,
                        label: 'Days Fed:',
                        value: '${stats.daysFed} / ${stats.daysSoFar}',
                      ),
                      PixelStat(
                        icon: Icons.percent,
                        label: 'Attempted Fed:',
                        value: '${stats.attemptedPercent}%',
                        color: Pixel.teal,
                      ),
                      PixelStat(
                        icon: Icons.check_circle,
                        label: 'Successes:',
                        value: '${stats.successes} (${stats.successPercent}%)',
                        color: Pixel.green,
                      ),
                      PixelStat(
                        icon: Icons.cancel,
                        label: 'Fails:',
                        value: '${stats.fails} (${stats.failPercent}%)',
                        color: Pixel.red,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  /// Every week of the month, sized to fit the space it is given.
  Widget _grid(DateTime today) {
    final first = DateTime(_month.year, _month.month, 1);
    final lead = first.weekday % 7;
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    final weeks = (lead + count + 6) ~/ 7;
    return Column(
      children: [
        for (var week = 0; week < weeks; week++)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = week * 7; i < week * 7 + 7; i++)
                  Expanded(
                    child: i < lead || i >= lead + count
                        ? const SizedBox.shrink()
                        : _dayCell(
                            DateTime(_month.year, _month.month, i - lead + 1),
                            today,
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dayCell(DateTime day, DateTime today) {
    final mark = dayMark(_logs, day);
    final isToday = day == today;
    final selected = day == _selected;
    final hasNotes = (_notes[dayKey(day)] ?? const []).isNotEmpty;
    final id = '${day.year}-${day.month}-${day.day}';
    final (fill, edge, ink) = selected
        ? (DayColors.selected, DayColors.selectedEdge, Colors.white)
        : isToday
        ? (DayColors.today, DayColors.todayEdge, Pixel.ink)
        : day.isBefore(today)
        ? (DayColors.past, DayColors.pastEdge, Pixel.muted)
        : (DayColors.upcoming, DayColors.upcomingEdge, Pixel.cream);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          key: Key('day-$id'),
          onTap: () => _openDay(day),
          child: Container(
            key: isToday ? const Key('today') : null,
            decoration: BoxDecoration(
              color: fill,
              border: Border.all(color: edge, width: selected ? 3 : 2),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Today keeps a gold strip while it is selected.
                if (selected && isToday)
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 4,
                    child: ColoredBox(color: DayColors.today),
                  ),
                if (hasNotes)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: Container(
                      key: Key('note-mark-$id'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Pixel.pink,
                        border: Border.all(color: Pixel.ink),
                      ),
                    ),
                  ),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${day.day}',
                          style: TextStyle(fontSize: 17, height: 1, color: ink),
                        ),
                        if (mark != null)
                          Container(
                            margin: const EdgeInsets.only(top: 1),
                            color: isToday && !selected ? Pixel.ink : null,
                            child: PixelIcon(
                              mark ? Icons.check_circle : Icons.cancel,
                              size: 16,
                              color: mark ? Pixel.green : Pixel.red,
                            ),
                          ),
                      ],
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
}

class _DaySheet extends StatefulWidget {
  const _DaySheet({
    required this.day,
    required this.logs,
    required this.notes,
    required this.onEdit,
    required this.onDelete,
    required this.onNotes,
  });

  final DateTime day;
  final List<FeedLog> Function() logs;
  final List<String> Function() notes;
  final Future<void> Function(FeedLog? log) onEdit;
  final Future<void> Function(FeedLog log) onDelete;
  final Future<void> Function(List<String> notes) onNotes;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  final _note = TextEditingController();
  int? _editing;
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _then(Future<void> work) async {
    await work;
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final text = _note.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    final notes = [...widget.notes()];
    final editing = _editing;
    if (editing != null && editing < notes.length) {
      notes[editing] = text;
    } else {
      notes.add(text);
    }
    await widget.onNotes(notes);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _remove(int index) async {
    final notes = [...widget.notes()]..removeAt(index);
    if (_editing == index) {
      _editing = null;
      _note.clear();
    } else if (_editing != null && _editing! > index) {
      _editing = _editing! - 1;
    }
    await _then(widget.onNotes(notes));
  }

  Widget _heading(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        PixelIcon(icon, size: 20, color: Pixel.goldLight),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 21, color: Pixel.goldLight),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final logs = widget.logs();
    final notes = widget.notes();
    final day = widget.day;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        key: const Key('day-sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        decoration: const PixelFill(frame: Pixel.edgeLight, width: 4),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: Pixel.selected,
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      const PixelIcon(Icons.calendar_month),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${day.month}/${day.day}/${day.year}',
                          style: const TextStyle(fontSize: 24),
                        ),
                      ),
                      IconButton(
                        key: const Key('close-day'),
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const PixelIcon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _heading(Icons.flag, 'Feeding Result'),
                        if (logs.isEmpty)
                          FilledButton.icon(
                            key: const Key('add-log'),
                            onPressed: () => _then(widget.onEdit(null)),
                            icon: const PixelIcon(Icons.add),
                            label: const Text('Add Feeding Result'),
                          )
                        else
                          for (final log in logs) _result(log),
                        const SizedBox(height: 14),
                        _heading(Icons.sticky_note_2, 'Notes'),
                        if (notes.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: Text(
                              'No notes for this day.',
                              style: TextStyle(color: Pixel.muted),
                            ),
                          ),
                        for (final (i, note) in notes.indexed) _noteRow(i, note),
                        const SizedBox(height: 4),
                        TextField(
                          key: const Key('day-note'),
                          controller: _note,
                          decoration: InputDecoration(
                            labelText: _editing == null
                                ? 'New Note'
                                : 'Edit Note',
                          ),
                          minLines: 1,
                          maxLines: 4,
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          key: const Key('save-day-note'),
                          onPressed: _saving || _note.text.trim().isEmpty
                              ? null
                              : _save,
                          icon: const PixelIcon(Icons.save),
                          label: const Text('Save Note'),
                        ),
                      ],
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

  Widget _result(FeedLog log) {
    final color = log.success ? Pixel.green : Pixel.red;
    return Container(
      key: Key('log-${log.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: PixelFill(
        fill: log.success ? PixelFill.tint(color, 0.25) : Pixel.failFill,
        frame: color,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PixelIcon(
                log.success ? Icons.check_circle : Icons.cancel,
                color: color,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      log.success ? 'Success' : 'Fail',
                      style: const TextStyle(fontSize: 22),
                    ),
                    Text(
                      formatClockTime(log.at),
                      style: const TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (log.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            FoodText(log.note),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('edit-log-${log.id}'),
                  onPressed: () => _then(widget.onEdit(log)),
                  icon: const PixelIcon(Icons.edit, size: 18),
                  label: const Text('Edit'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('delete-log-${log.id}'),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Pixel.red, width: 3),
                  ),
                  onPressed: () => _then(widget.onDelete(log)),
                  icon: const PixelIcon(Icons.delete, size: 18),
                  label: const Text('Delete'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _noteRow(int index, String note) {
    return Container(
      key: Key('note-$index'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.only(left: 10),
      decoration: PixelFill(
        fill: index.isEven ? Pixel.panelAlt : Pixel.bar,
        frame: _editing == index ? Pixel.goldLight : Pixel.edge,
        width: 2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: FoodText(note),
            ),
          ),
          IconButton(
            key: Key('edit-note-$index'),
            tooltip: 'Edit Note',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              _editing = index;
              _note.text = note;
            }),
            icon: const PixelIcon(Icons.edit, size: 18),
          ),
          IconButton(
            key: Key('delete-note-$index'),
            tooltip: 'Delete Note',
            visualDensity: VisualDensity.compact,
            onPressed: () => _remove(index),
            icon: const PixelIcon(Icons.delete, size: 18, color: Pixel.red),
          ),
        ],
      ),
    );
  }
}

class _LogEditor extends StatefulWidget {
  const _LogEditor({required this.day, required this.now, this.existing});

  final DateTime day;
  final DateTime now;
  final FeedLog? existing;

  @override
  State<_LogEditor> createState() => _LogEditorState();
}

class _LogEditorState extends State<_LogEditor> {
  late bool _success;
  late final TextEditingController _hour;
  late final TextEditingController _minute;
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final at =
        existing?.at ??
        DateTime(
          widget.day.year,
          widget.day.month,
          widget.day.day,
          widget.now.hour,
          widget.now.minute,
        );
    _success = existing?.success ?? true;
    _hour = TextEditingController(text: at.hour.toString().padLeft(2, '0'));
    _minute = TextEditingController(text: at.minute.toString().padLeft(2, '0'));
    _note = TextEditingController(text: existing?.note ?? '');
  }

  @override
  void dispose() {
    _hour.dispose();
    _minute.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final hour = int.tryParse(_hour.text.trim()) ?? 0;
    final minute = int.tryParse(_minute.text.trim()) ?? 0;
    final at = DateTime(
      widget.day.year,
      widget.day.month,
      widget.day.day,
      hour.clamp(0, 23),
      minute.clamp(0, 59),
    );
    Navigator.pop(
      context,
      FeedLog(
        id:
            widget.existing?.id ??
            '${at.toIso8601String()}-${widget.now.microsecondsSinceEpoch}',
        at: at,
        success: _success,
        note: _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PixelDialog(
      title: Text(
        widget.existing == null ? 'Add Feeding Result' : 'Edit Feeding Result',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: PixelToggle(
                  key: const Key('log-success'),
                  on: _success,
                  color: Pixel.green,
                  onTap: () => setState(() => _success = true),
                  child: const Text('Success', textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PixelToggle(
                  key: const Key('log-fail'),
                  on: !_success,
                  onTap: () => setState(() => _success = false),
                  color: Pixel.red,
                  child: const Text('Fail', textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('log-hour'),
                  controller: _hour,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Hour'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const Key('log-minute'),
                  controller: _minute,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Minute'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('log-note'),
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('save-log'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

String _monthName(int month) {
  const names = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return names[month - 1];
}
