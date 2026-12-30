import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../theme.dart';
import 'feed_log.dart';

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
  final Future<Map<String, String>> Function() loadNotes;
  final Future<void> Function(Map<String, String> notes) saveNotes;
  final DateTime Function()? now;

  @override
  State<DaysScreen> createState() => _DaysScreenState();
}

class _DaysScreenState extends State<DaysScreen> {
  List<FeedLog> _logs = [];
  Map<String, String> _notes = {};
  late DateTime _month;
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

  Future<void> _openDay(DateTime day) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Pixel.woodDark,
      isScrollControlled: true,
      builder: (context) {
        return _DaySheet(
          day: day,
          logs: [
            for (final log in _logs)
              if (log.day == day) log,
          ],
          note: _notes[dayKey(day)] ?? '',
          onAdd: () => _editLog(day),
          onEdit: (log) => _editLog(day, existing: log),
          onNote: (note) => _saveNote(day, note),
        );
      },
    );
  }

  Future<void> _editLog(DateTime day, {FeedLog? existing}) async {
    final saved = await showDialog<FeedLog>(
      context: context,
      builder: (context) => _LogEditor(day: day, existing: existing, now: _now),
    );
    if (saved == null) return;
    final next = [
      for (final log in _logs)
        if (log.id != saved.id) log,
      saved,
    ];
    await _persist(next);
    if (!mounted) return;
    Navigator.of(context).pop();
    await _openDay(day);
  }

  Future<void> _saveNote(DateTime day, String note) async {
    final next = {..._notes};
    final key = dayKey(day);
    if (note.trim().isEmpty) {
      next.remove(key);
    } else {
      next[key] = note.trim();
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
      appBar: AppBar(flexibleSpace: const WoodBar(), title: const Text('Days')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous Month',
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
                  child: GridView.count(
                    padding: const EdgeInsets.all(8),
                    crossAxisCount: 7,
                    children: _cells(today),
                  ),
                ),
                Container(
                  width: double.infinity,
                  decoration: const WoodDecoration(frame: Pixel.gold, width: 3),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Days Fed: ${stats.daysFed} / ${stats.daysSoFar}'),
                      Text(
                        'Successes: ${stats.successes}    Fails: ${stats.fails}',
                      ),
                      Text('Attempted Fed: ${stats.attemptedPercent}%'),
                      Text(
                        'Success: ${stats.successPercent}%    Fail: ${stats.failPercent}%',
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _cells(DateTime today) {
    final first = DateTime(_month.year, _month.month, 1);
    final lead = first.weekday % 7;
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    return [
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var day = 1; day <= count; day++)
        _dayCell(DateTime(_month.year, _month.month, day), today),
    ];
  }

  Widget _dayCell(DateTime day, DateTime today) {
    final mark = dayMark(_logs, day);
    final isToday = day == today;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: GestureDetector(
        key: Key('day-${day.year}-${day.month}-${day.day}'),
        onTap: () => _openDay(day),
        child: Container(
          key: isToday ? const Key('today') : null,
          decoration: BoxDecoration(
            color: Pixel.ink,
            border: Border.all(
              color: isToday ? Pixel.gold : Pixel.border,
              width: isToday ? 3 : 2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('${day.day}', style: const TextStyle(fontSize: 14)),
              if (mark == true)
                const PixelIcon(
                  Icons.check_circle,
                  size: 14,
                  color: Pixel.green,
                )
              else if (mark == false)
                const PixelIcon(Icons.cancel, size: 14, color: Pixel.red),
            ],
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
    required this.note,
    required this.onAdd,
    required this.onEdit,
    required this.onNote,
  });

  final DateTime day;
  final List<FeedLog> logs;
  final String note;
  final VoidCallback onAdd;
  final ValueChanged<FeedLog> onEdit;
  final ValueChanged<String> onNote;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: widget.note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        top: 12,
        bottom: 12 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${widget.day.month}/${widget.day.day}/${widget.day.year}',
            style: const TextStyle(fontSize: 22),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('day-note'),
            controller: _note,
            decoration: const InputDecoration(labelText: 'Day Note'),
            minLines: 1,
            maxLines: 3,
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('save-day-note'),
            onPressed: () => widget.onNote(_note.text),
            child: const Text('Save Note'),
          ),
          const SizedBox(height: 8),
          if (widget.logs.isEmpty)
            const Text('No logs for this day.')
          else
            for (final log in widget.logs)
              ListTile(
                key: Key('log-${log.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(log.success ? 'Success' : 'Fail'),
                subtitle: Text(
                  [
                    formatClockTime(log.at),
                    if (log.note.isNotEmpty) log.note,
                  ].join(' · '),
                ),
                onTap: () => widget.onEdit(log),
              ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('add-log'),
            onPressed: widget.onAdd,
            child: const Text('Add Log'),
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
      title: Text(widget.existing == null ? 'Add Log' : 'Edit Log'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: PixelToggle(
                  key: const Key('log-success'),
                  on: _success,
                  onTap: () => setState(() => _success = true),
                  child: const Text('Success'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PixelToggle(
                  key: const Key('log-fail'),
                  on: !_success,
                  onTap: () => setState(() => _success = false),
                  color: Pixel.red,
                  child: const Text('Fail'),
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
