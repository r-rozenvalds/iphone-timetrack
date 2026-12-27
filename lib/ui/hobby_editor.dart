import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../time_text.dart';
import '../tracker.dart';
import 'common.dart';

const _emojis = [
  '🇯🇵',
  '🎸',
  '🎹',
  '🥁',
  '📚',
  '✍️',
  '🎨',
  '📷',
  '🏃',
  '🏋️',
  '🧘',
  '🚴',
  '♟️',
  '🎮',
  '💻',
  '🍳',
  '🌱',
  '🧵',
];

/// Checked for telling neighbours apart in the charts, also with colour blindness; keep the order.
const _colors = [0xFF5C7A, 0x8B7BFF, 0x14A58F, 0xE0762B, 0x2E93F0, 0xB98A00, 0xD455B8, 0x5FA32B];

/// Adds a hobby, or edits [hobby].
class HobbyEditor extends StatefulWidget {
  const HobbyEditor(this.tracker, {this.hobby, super.key});
  final Tracker tracker;
  final Hobby? hobby;

  @override
  State<HobbyEditor> createState() => _HobbyEditorState();
}

class _HobbyEditorState extends State<HobbyEditor> {
  late final _name = TextEditingController(text: widget.hobby?.name);
  late final _emoji = TextEditingController(text: widget.hobby?.emoji ?? _emojis.first);
  late int _color = widget.hobby?.color ?? _unusedColor();
  late Duration _goal = widget.hobby?.weeklyGoal ?? Duration.zero;

  static const _goalStep = Duration(minutes: 30);

  int _unusedColor() {
    final used = {for (final h in widget.tracker.store.hobbies()) h.color};
    return _colors.firstWhere((c) => !used.contains(c), orElse: () => _colors.first);
  }

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && _emoji.text.trim().isNotEmpty;

  Future<void> _save() async {
    final name = _name.text.trim();
    final emoji = _emoji.text.trim();
    final hobby = widget.hobby;
    final goal = _goal > Duration.zero ? _goal : null;
    Navigator.pop(context);
    await widget.tracker.edit(
      (store) => hobby == null
          ? store.addHobby(name, emoji, _color, goal: goal)
          : store.updateHobby(hobby.id, name, emoji, _color, goal: goal),
    );
  }

  Future<void> _archive() async {
    final hobby = widget.hobby!;
    if (widget.tracker.running?.hobbyId == hobby.id) {
      showMessage(context, 'Stop the timer first');
      return;
    }
    if (!await confirm(
      context,
      'Archive ${hobby.name}?',
      'It leaves the home screen. Its time is kept, and you can bring it back in Settings.',
      'Archive',
    )) {
      return;
    }
    if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
    await widget.tracker.edit((store) => store.setArchived(hobby.id, true));
  }

  @override
  Widget build(BuildContext context) {
    final tint = Color(0xFF000000 | _color);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.hobby == null ? 'New hobby' : 'Edit hobby'),
        actions: [TextButton(onPressed: _valid ? _save : null, child: const Text('Save'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              SizedBox(
                width: 76,
                child: TextField(
                  controller: _emoji,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 32),
                  decoration: InputDecoration(filled: true, fillColor: tint.withValues(alpha: 0.2), labelText: 'Emoji'),
                  onChanged: (text) {
                    // Keep only the newest emoji, so typing one replaces the old one.
                    if (text.characters.length > 1) _emoji.text = text.characters.last;
                    setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _name,
                  autofocus: widget.hobby == null,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(filled: true, fillColor: cardColor, labelText: 'Name'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final emoji in _emojis)
                IconButton(
                  onPressed: () => setState(() => _emoji.text = emoji),
                  icon: Text(emoji, style: const TextStyle(fontSize: 26)),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (i, color) in [
                ..._colors,
                // A colour from an earlier version of the app.
                if (widget.hobby != null && !_colors.contains(widget.hobby!.color)) widget.hobby!.color,
              ].indexed)
                Semantics(
                  button: true,
                  selected: color == _color,
                  label: 'Colour ${i + 1}',
                  child: GestureDetector(
                    onTap: () => setState(() => _color = color),
                    child: CircleAvatar(
                      radius: 24,
                      backgroundColor: Color(0xFF000000 | color),
                      child: color == _color ? const Icon(Icons.check_rounded, color: Colors.black) : null,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              const Expanded(child: Text('Weekly goal', style: TextStyle(fontSize: 18))),
              IconButton.filledTonal(
                tooltip: 'Lower goal',
                onPressed: _goal > Duration.zero ? () => setState(() => _goal -= _goalStep) : null,
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(
                width: 84,
                child: Text(
                  _goal == Duration.zero ? 'None' : short(_goal),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Raise goal',
                onPressed: _goal < const Duration(hours: 80) ? () => setState(() => _goal += _goalStep) : null,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          if (widget.hobby != null) ...[
            const SizedBox(height: 40),
            OutlinedButton.icon(
              onPressed: _archive,
              icon: const Icon(Icons.archive_outlined),
              label: const Text('Archive'),
            ),
          ],
        ],
      ),
    );
  }
}
