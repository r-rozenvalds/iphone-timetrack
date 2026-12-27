import 'package:sqlite3/sqlite3.dart';

class Hobby {
  const Hobby(this.id, this.name, this.emoji, this.color);
  final int id;
  final String name;
  final String emoji;

  /// 0xRRGGBB
  final int color;
}

class Session {
  const Session(this.id, this.hobbyId, this.start, {this.end, this.pausedAt, this.paused = Duration.zero});
  final int id;
  final int hobbyId;
  final DateTime start;

  /// Null while the timer is running.
  final DateTime? end;

  /// Set while the timer is paused.
  final DateTime? pausedAt;

  /// Length of the pauses that are over.
  final Duration paused;

  /// Time spent on the hobby: pauses do not count.
  Duration worked(DateTime now) {
    final d = (end ?? pausedAt ?? now).difference(start) - paused;
    return d.isNegative ? Duration.zero : d;
  }
}

enum ActionKind { pause, resume, stop }

/// A button tapped on the lock screen or in the Dynamic Island.
class TimerAction {
  const TimerAction(this.kind, this.sessionId, this.at);
  final ActionKind kind;
  final int sessionId;
  final DateTime at;
}

/// All data. A running timer is just a session without an end, so nothing has to run in the background.
class Store {
  Store(String path) : this.on(sqlite3.open(path));
  Store.inMemory() : this.on(sqlite3.openInMemory());

  Store.on(this._db) {
    _db.execute('PRAGMA foreign_keys = ON');
    if (_db.userVersion < 1) _create();
    if (_db.userVersion < 2) _addPauses();
  }

  final Database _db;

  void _create() => _transaction(() {
    _db.execute('''
      CREATE TABLE hobbies (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        emoji TEXT NOT NULL,
        color INTEGER NOT NULL,
        weekly_goal_minutes INTEGER,
        archived INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        hobby_id INTEGER NOT NULL REFERENCES hobbies(id),
        start_ms INTEGER NOT NULL,
        end_ms INTEGER CHECK (end_ms IS NULL OR end_ms >= start_ms),
        note TEXT
      );
      CREATE INDEX sessions_by_hobby ON sessions(hobby_id, start_ms);
      -- At most one running session.
      CREATE UNIQUE INDEX one_running ON sessions((end_ms IS NULL)) WHERE end_ms IS NULL;
      INSERT INTO hobbies (name, emoji, color) VALUES
        ('Japanese', '🇯🇵', ${0xFF5C7A}), ('Bass', '🎸', ${0x8B7BFF});
    ''');
    _db.userVersion = 1;
  });

  void _addPauses() => _transaction(() {
    _db.execute('''
      CREATE TABLE pauses (
        id INTEGER PRIMARY KEY,
        session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
        start_ms INTEGER NOT NULL,
        end_ms INTEGER CHECK (end_ms IS NULL OR end_ms >= start_ms)
      );
      CREATE INDEX pauses_by_session ON pauses(session_id);
      -- A session is paused at most once at a time.
      CREATE UNIQUE INDEX one_open_pause ON pauses(session_id) WHERE end_ms IS NULL;
    ''');
    _db.userVersion = 2;
  });

  void _transaction(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<Hobby> hobbies() => [
    for (final r in _db.select('SELECT * FROM hobbies WHERE archived = 0 ORDER BY id'))
      Hobby(r['id'] as int, r['name'] as String, r['emoji'] as String, r['color'] as int),
  ];

  Session? running() {
    final rows = _db.select('SELECT * FROM sessions WHERE end_ms IS NULL');
    if (rows.isEmpty) return null;
    final r = rows.first;
    final id = r['id'] as int;
    final pauses = _db.select(
      'SELECT COALESCE(SUM(end_ms - start_ms), 0) AS closed, MAX(CASE WHEN end_ms IS NULL THEN start_ms END) AS open '
      'FROM pauses WHERE session_id = ?',
      [id],
    ).first;
    final open = pauses['open'] as int?;
    return Session(
      id,
      r['hobby_id'] as int,
      _time(r['start_ms'] as int),
      pausedAt: open == null ? null : _time(open),
      paused: Duration(milliseconds: pauses['closed'] as int),
    );
  }

  /// Starts a session, stopping whichever one is running.
  void start(int hobbyId, DateTime now) => _transaction(() {
    final current = running();
    if (current != null) _stop(current, now);
    _db.execute('INSERT INTO sessions (hobby_id, start_ms) VALUES (?, ?)', [hobbyId, now.millisecondsSinceEpoch]);
  });

  void pause(DateTime at) => _transaction(() {
    final session = running();
    if (session != null) _pause(session, at);
  });

  void resume(DateTime at) => _transaction(() {
    final session = running();
    if (session != null) _resume(session, at);
  });

  void stop(DateTime at) => _transaction(() {
    final session = running();
    if (session != null) _stop(session, at);
  });

  /// Applies taps made outside the app and says whether anything changed. Taps for a session that is no longer
  /// running are ignored, and applying the same taps twice changes nothing.
  bool apply(List<TimerAction> actions) {
    var changed = false;
    _transaction(() {
      for (final action in actions) {
        final session = running();
        if (session == null || session.id != action.sessionId) continue;
        final paused = session.pausedAt != null;
        switch (action.kind) {
          case ActionKind.pause:
            if (paused || action.at.millisecondsSinceEpoch <= _lastChange(session)) continue;
            _pause(session, action.at);
          case ActionKind.resume:
            if (!paused) continue;
            _resume(session, action.at);
          case ActionKind.stop:
            _stop(session, action.at);
        }
        changed = true;
      }
    });
    return changed;
  }

  void _pause(Session session, DateTime at) {
    if (session.pausedAt != null) return;
    _db.execute('INSERT INTO pauses (session_id, start_ms) VALUES (?, ?)', [session.id, _after(session, at)]);
  }

  void _resume(Session session, DateTime at) => _db.execute(
    'UPDATE pauses SET end_ms = ? WHERE session_id = ? AND end_ms IS NULL',
    [_after(session, at), session.id],
  );

  /// Stopping while paused ends the session where the pause began.
  void _stop(Session session, DateTime at) {
    final end = session.pausedAt?.millisecondsSinceEpoch ?? _after(session, at);
    _db.execute('DELETE FROM pauses WHERE session_id = ? AND end_ms IS NULL', [session.id]);
    _db.execute('UPDATE sessions SET end_ms = ? WHERE id = ?', [end, session.id]);
  }

  /// When the session last started, paused or continued.
  int _lastChange(Session session) =>
      _db.select('SELECT MAX(MAX(start_ms, COALESCE(end_ms, start_ms))) AS ms FROM pauses WHERE session_id = ?', [
            session.id,
          ]).first['ms']
          as int? ??
      session.start.millisecondsSinceEpoch;

  /// Keeps times in order even if the phone's clock was set back.
  int _after(Session session, DateTime at) {
    final last = _lastChange(session);
    final ms = at.millisecondsSinceEpoch;
    return ms < last ? last : ms;
  }

  /// Time in finished sessions, without pauses.
  Duration finished(int hobbyId) {
    final rows = _db.select(
      '''
      SELECT COALESCE(SUM(s.end_ms - s.start_ms - COALESCE(
        (SELECT SUM(p.end_ms - p.start_ms) FROM pauses p WHERE p.session_id = s.id), 0)), 0) AS ms
      FROM sessions s WHERE s.hobby_id = ? AND s.end_ms IS NOT NULL''',
      [hobbyId],
    );
    return Duration(milliseconds: rows.first['ms'] as int);
  }

  void close() => _db.close();

  static DateTime _time(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
}
