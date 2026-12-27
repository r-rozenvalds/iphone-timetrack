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
  const Session(this.id, this.hobbyId, this.start, this.end);
  final int id;
  final int hobbyId;
  final DateTime start;

  /// Null while the timer is running.
  final DateTime? end;
}

/// All data. A running timer is just a session without an end, so nothing has to run in the background.
class Store {
  Store(String path) : this._(sqlite3.open(path));
  Store.inMemory() : this._(sqlite3.openInMemory());

  Store._(this._db) {
    _db.execute('PRAGMA foreign_keys = ON');
    if (_db.userVersion == 0) _create();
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
    return Session(r['id'] as int, r['hobby_id'] as int, _time(r['start_ms'] as int), null);
  }

  /// Starts a session, stopping whichever one is running.
  void start(int hobbyId, DateTime now) => _transaction(() {
    final current = running();
    if (current != null) stop(current.id, now);
    _db.execute('INSERT INTO sessions (hobby_id, start_ms) VALUES (?, ?)', [hobbyId, now.millisecondsSinceEpoch]);
  });

  /// Does nothing if the session has already ended, so a stop can safely be applied twice.
  void stop(int sessionId, DateTime at) => _db.execute(
    'UPDATE sessions SET end_ms = MAX(start_ms, ?) WHERE id = ? AND end_ms IS NULL',
    [at.millisecondsSinceEpoch, sessionId],
  );

  /// Time in finished sessions.
  Duration finished(int hobbyId) {
    final rows = _db.select(
      'SELECT COALESCE(SUM(end_ms - start_ms), 0) AS ms FROM sessions WHERE hobby_id = ? AND end_ms IS NOT NULL',
      [hobbyId],
    );
    return Duration(milliseconds: rows.first['ms'] as int);
  }

  void close() => _db.close();

  static DateTime _time(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
}
