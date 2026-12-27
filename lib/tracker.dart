import 'package:flutter/foundation.dart';

import 'live_activity.dart';
import 'stats.dart';
import 'store.dart';
import 'time_text.dart';

/// What a session that just ended achieved.
class SessionResult {
  const SessionResult(this.hobby, this.worked, this.total, {this.milestone, this.goalReached = false, this.streak = 0});
  final Hobby hobby;
  final Duration worked;

  /// The lifetime total, this session included.
  final Duration total;

  /// In hours, if this session passed one.
  final int? milestone;

  /// This session completed the weekly goal.
  final bool goalReached;

  /// Days in a row.
  final int streak;
}

/// Connects the database, the lock-screen timer and the UI.
class Tracker extends ChangeNotifier {
  Tracker(this.store, this.live, {this.now = DateTime.now}) {
    live.onChanged(sync);
  }

  final Store store;
  final LiveActivity live;
  final DateTime Function() now;

  /// Why the lock-screen timer is missing; empty when all is well.
  String status = '';

  Session? get running => store.running();

  SessionResult? _result;

  /// The session that ended since the last call, wherever it was stopped. Null if it is not worth interrupting for:
  /// a few seconds, or a switch to another hobby that passed no milestone.
  SessionResult? takeResult() {
    final result = _result;
    _result = null;
    if (result == null || result.milestone != null) return result;
    return running != null || result.worked < const Duration(minutes: 1) ? null : result;
  }

  SessionResult _resultOf(Session session) {
    final hobby = store.hobby(session.hobbyId);
    final worked = session.worked(session.end!);
    final total = store.finished(hobby.id);
    final work = store.work(session.end!, hobbyId: hobby.id);
    // A session past Sunday midnight counts towards the week it began in.
    final week = weekOf(session.start);
    final goal = hobby.weeklyGoal;
    return SessionResult(
      hobby,
      worked,
      total,
      milestone: milestonePassed(total - worked, total),
      goalReached:
          goal != null &&
          totalBetween(work, week, session.start) < goal &&
          totalBetween(work, week, addDays(week, 7)) >= goal,
      streak: streaks(byDay(work), session.end!).current,
    );
  }

  /// This week's time per hobby, including the running session.
  Map<int, Duration> weekTotals() {
    final week = weekOf(now());
    final totals = <int, Duration>{};
    for (final w in store.work(now(), from: week)) {
      final d = totalBetween([w], week, addDays(week, 7));
      totals.update(w.hobbyId, (x) => x + d, ifAbsent: () => d);
    }
    return totals;
  }

  Duration elapsed(Session session) => session.worked(now());

  /// Lifetime total, including the running session.
  Duration total(Hobby hobby) {
    final session = running;
    final finished = store.finished(hobby.id);
    return session?.hobbyId == hobby.id ? finished + elapsed(session!) : finished;
  }

  Future<void> start(Hobby hobby) => _change(() => store.start(hobby.id, now()));
  Future<void> pause() => _change(() => store.pause(now()));
  Future<void> resume() => _change(() => store.resume(now()));
  Future<void> stop() => _change(() => store.stop(now()));

  /// Any other change to the data, such as correcting a session.
  Future<void> edit(void Function(Store store) change) => _change(() => change(store));

  /// Run when the app opens or returns to the foreground.
  Future<void> sync() => _change(() {});

  Future<void> _change(void Function() change) async {
    // Lock-screen taps happened earlier, so they go first.
    final (actions, ids) = await live.pendingActions();
    final before = running;
    if (actions.isNotEmpty) {
      // Write first, then clear: if the app dies in between, they are applied again harmlessly.
      store.apply(actions);
      final stopped = before == null ? null : store.finishedSession(before.id);
      if (stopped != null) _result = _resultOf(stopped);
      await live.clearActions(ids);
    }
    final current = running;
    change();
    final ended = current == null ? null : store.finishedSession(current.id);
    if (ended != null) _result = _resultOf(ended);
    await _show();
  }

  Future<void> _show() async {
    notifyListeners();
    final session = running;
    if (session == null) {
      await live.hide();
      return;
    }
    final hobby = store.hobby(session.hobbyId);
    final answer = await live.show(hobby, session, store.finished(hobby.id));
    status = answer.startsWith('failed') ? 'Lock-screen timer $answer' : '';
    notifyListeners();
  }
}
