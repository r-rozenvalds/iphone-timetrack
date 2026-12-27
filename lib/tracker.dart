import 'package:flutter/foundation.dart';

import 'live_activity.dart';
import 'store.dart';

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
    if (actions.isNotEmpty) {
      // Write first, then clear: if the app dies in between, they are applied again harmlessly.
      store.apply(actions);
      await live.clearActions(ids);
    }
    change();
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
