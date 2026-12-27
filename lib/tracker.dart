import 'package:flutter/foundation.dart';

import 'live_activity.dart';
import 'store.dart';

/// Connects the database, the lock-screen timer and the UI.
class Tracker extends ChangeNotifier {
  Tracker(this.store, this.live, {this.now = DateTime.now}) {
    live.onStopped(sync);
  }

  final Store store;
  final LiveActivity live;
  final DateTime Function() now;

  /// What the Live Activity last reported; shown on the home screen while this is being tested.
  String status = '';

  Session? get running => store.running();

  Duration elapsed(Session session) {
    final d = now().difference(session.start);
    return d.isNegative ? Duration.zero : d;
  }

  /// Lifetime total, including the running session.
  Duration total(Hobby hobby) {
    final session = running;
    final finished = store.finished(hobby.id);
    return session?.hobbyId == hobby.id ? finished + elapsed(session!) : finished;
  }

  Future<void> start(Hobby hobby) async {
    // A lock-screen stop that has not been applied yet must win over "now".
    await _applyPendingStop();
    store.start(hobby.id, now());
    await _show();
  }

  Future<void> stop() async {
    await _applyPendingStop();
    final session = running;
    if (session != null) store.stop(session.id, now());
    await _show();
  }

  /// Run when the app opens or returns to the foreground.
  Future<void> sync() async {
    await _applyPendingStop();
    await _show();
  }

  Future<void> _applyPendingStop() async {
    final stop = await live.pendingStop();
    if (stop == null) return;
    // Write first, then clear: if the app dies in between, the stop is applied again harmlessly.
    store.stop(stop.sessionId, stop.at);
    await live.clearStop(stop.sessionId);
    status = 'Stopped from the lock screen (${stop.source})';
  }

  Future<void> _show() async {
    notifyListeners();
    final session = running;
    if (session == null) {
      await live.hide();
      return;
    }
    final hobby = store.hobbies().firstWhere((h) => h.id == session.hobbyId);
    status = 'Lock-screen timer: ${await live.show(hobby, session, store.finished(hobby.id))}';
    notifyListeners();
  }
}
