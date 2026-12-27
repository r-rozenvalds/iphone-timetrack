import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../time_text.dart';
import '../tracker.dart';
import 'common.dart';
import 'hobby_editor.dart';
import 'overview_screen.dart';
import 'session_editor.dart';

/// Past sessions by day, for one hobby or for all.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen(this.tracker, {this.hobbyId, super.key});
  final Tracker tracker;
  final int? hobbyId;

  void _open(BuildContext context, Widget screen) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tracker,
    builder: (context, _) {
      final store = tracker.store;
      final now = tracker.now();
      final hobby = hobbyId == null ? null : store.hobby(hobbyId!);
      final sessions = store.sessions(hobbyId: hobbyId);
      final hobbies = {for (final h in store.hobbies().followedBy(store.archivedHobbies())) h.id: h};

      // Flat list of day headers and sessions, so long histories stay fast.
      final rows = <Object>[?hobby];
      for (final session in sessions) {
        final day = DateUtils.dateOnly(session.start);
        final last = rows.lastOrNull;
        if (last is! Session || DateUtils.dateOnly(last.start) != day) rows.add(day);
        rows.add(session);
      }
      final totals = <DateTime, Duration>{};
      for (final session in sessions) {
        totals.update(
          DateUtils.dateOnly(session.start),
          (d) => d + session.worked(now),
          ifAbsent: () => session.worked(now),
        );
      }

      return Scaffold(
        appBar: AppBar(
          title: Text(hobby == null ? 'History' : '${hobby.emoji} ${hobby.name}'),
          actions: [
            if (hobby != null)
              IconButton(
                tooltip: 'Edit hobby',
                onPressed: () => _open(context, HobbyEditor(tracker, hobby: hobby)),
                icon: const Icon(Icons.edit_rounded),
              ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _open(context, SessionEditor(tracker, hobbyId: hobbyId)),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add session'),
        ),
        body: sessions.isEmpty && hobby == null
            ? const Center(
                child: Text('No finished sessions yet', style: TextStyle(color: Colors.white54)),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                itemCount: rows.length,
                itemBuilder: (context, i) => switch (rows[i]) {
                  final Hobby hobby => HobbyStats(tracker, hobby),
                  final DateTime day => Padding(
                    padding: const EdgeInsets.only(top: 24, bottom: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            dayText(context, day, now),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(short(totals[day]!), style: const TextStyle(color: Colors.white54)),
                      ],
                    ),
                  ),
                  final Session session => _SessionTile(
                    hobbies[session.hobbyId]!,
                    session,
                    onTap: () => _open(context, SessionEditor(tracker, session: session)),
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
      );
    },
  );
}

class _SessionTile extends StatelessWidget {
  const _SessionTile(this.hobby, this.session, {required this.onTap});
  final Hobby hobby;
  final Session session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final paused = session.paused >= const Duration(minutes: 1) ? ' · paused ${short(session.paused)}' : '';
    return Card(
      color: tintOf(hobby).withValues(alpha: 0.14),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: Text(hobby.emoji, style: const TextStyle(fontSize: 26)),
        title: Text(hobby.name),
        subtitle: Text('${timeText(context, session.start)} – ${timeText(context, session.end!)}$paused'),
        trailing: Text(
          short(session.worked(session.end!)),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: tintOf(hobby)),
        ),
      ),
    );
  }
}
