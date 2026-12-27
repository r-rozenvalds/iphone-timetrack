import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../time_text.dart';
import '../tracker.dart';
import 'common.dart';

/// Adds a session, corrects [session], or gives a forgotten timer its real end.
class SessionEditor extends StatefulWidget {
  const SessionEditor(this.tracker, {this.session, this.hobbyId, super.key});
  final Tracker tracker;
  final Session? session;

  /// The hobby to start with for a new session.
  final int? hobbyId;

  @override
  State<SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<SessionEditor> {
  late final _now = widget.tracker.now();
  late final _pauses = widget.session == null
      ? const <(DateTime, DateTime)>[]
      : widget.tracker.store.pauses(widget.session!.id, _now);
  late int? _hobbyId =
      widget.session?.hobbyId ?? widget.hobbyId ?? widget.tracker.store.hobbies().map((h) => h.id).firstOrNull;
  late DateTime _start = widget.session?.start ?? _wholeMinute(_now.subtract(const Duration(hours: 1)));
  late DateTime _end =
      widget.session?.end ??
      (_forgotten ? endAfter(_start, const Duration(hours: 1), _pauses) : _start.add(const Duration(hours: 1)));

  bool get _forgotten => widget.session != null && widget.session!.end == null;

  static DateTime _wholeMinute(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute);

  Duration get _worked => workedBetween(_start, _end, _pauses);

  String? get _problem {
    if (_hobbyId == null) return 'Add a hobby first';
    if (!_end.isAfter(_start)) return 'The end must be after the start';
    if (_end.isAfter(widget.tracker.now())) return 'The end is in the future';
    if (_worked <= Duration.zero) return 'The whole session was paused';
    return null;
  }

  Future<DateTime?> _pickDate(DateTime from) async {
    final day = await showDatePicker(
      context: context,
      initialDate: from,
      firstDate: DateTime(2000),
      lastDate: _now.isAfter(from) ? _now : from,
    );
    return day == null ? null : DateTime(day.year, day.month, day.day, from.hour, from.minute);
  }

  Future<DateTime?> _pickTime(DateTime from) async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(from));
    return time == null ? null : DateTime(from.year, from.month, from.day, time.hour, time.minute);
  }

  /// Moving the start moves the end along, so the length stays the same.
  Future<void> _changeStart(Future<DateTime?> Function(DateTime) pick) async {
    final start = await pick(_start);
    if (start == null || !mounted) return;
    setState(() {
      if (widget.session == null) _end = start.add(_end.difference(_start));
      _start = start;
    });
  }

  Future<void> _changeEnd(Future<DateTime?> Function(DateTime) pick) async {
    final end = await pick(_end);
    if (end != null && mounted) setState(() => _end = end);
  }

  Future<void> _save() async {
    final session = widget.session;
    final hobbyId = _hobbyId!;
    Navigator.pop(context);
    await widget.tracker.edit(
      (store) => session == null
          ? store.addSession(hobbyId, _start, _end)
          : store.updateSession(session.id, hobbyId, _start, _end),
    );
  }

  Future<void> _delete() async {
    final sure = await confirm(context, 'Delete this session?', '${short(_worked)} will be removed.', 'Delete');
    if (!sure || !mounted) return;
    Navigator.pop(context);
    await widget.tracker.edit((store) => store.deleteSession(widget.session!.id));
  }

  Widget _timeRow(String label, DateTime time, Future<void> Function(Future<DateTime?> Function(DateTime)) change) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 18))),
            FilledButton.tonal(onPressed: () => change(_pickDate), child: Text(dayText(context, time, _now))),
            const SizedBox(width: 8),
            FilledButton.tonal(onPressed: () => change(_pickTime), child: Text(timeText(context, time))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = widget.tracker.store;
    final problem = _problem;
    final hobbies = store.hobbies();
    if (_hobbyId != null && hobbies.every((h) => h.id != _hobbyId)) hobbies.add(store.hobby(_hobbyId!));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _forgotten
              ? 'When did you stop?'
              : widget.session == null
              ? 'Add session'
              : 'Edit session',
        ),
        actions: [TextButton(onPressed: problem == null ? _save : null, child: const Text('Save'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Text(
              _end.isAfter(_start) ? short(_worked) : '–',
              style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w800),
            ),
          ),
          Center(
            child: Text(
              problem ?? (_pauses.isEmpty ? '' : 'Pauses are left out'),
              style: TextStyle(color: problem == null ? Colors.white54 : Colors.orangeAccent),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final minutes in const [15, 30, 45, 60, 90, 120])
                ActionChip(
                  label: Text(short(Duration(minutes: minutes))),
                  onPressed: () => setState(() => _end = endAfter(_start, Duration(minutes: minutes), _pauses)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _timeRow('Started', _start, _changeStart),
          _timeRow('Stopped', _end, _changeEnd),
          const SizedBox(height: 24),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final hobby in hobbies)
                ChoiceChip(
                  label: Text('${hobby.emoji} ${hobby.name}'),
                  selected: hobby.id == _hobbyId,
                  selectedColor: tintOf(hobby).withValues(alpha: 0.4),
                  onSelected: (_) => setState(() => _hobbyId = hobby.id),
                ),
            ],
          ),
          if (widget.session != null && !_forgotten) ...[
            const SizedBox(height: 40),
            OutlinedButton.icon(
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Delete session'),
            ),
          ],
        ],
      ),
    );
  }
}
