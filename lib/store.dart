import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'stats.dart';

class Hobby {
  const Hobby(this.id, this.name, this.emoji, this.color, {this.archived = false, this.weeklyGoal});
  final int id;
  final String name;
  final String emoji;

  /// 0xRRGGBB
  final int color;
  final bool archived;

  /// Null when there is no goal.
  final Duration? weeklyGoal;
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
    if (_db.userVersion < 3) _addSettings();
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

  void _addSettings() => _transaction(() {
    _db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    _db.userVersion = 3;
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
    for (final r in _db.select('SELECT * FROM hobbies WHERE archived = 0 ORDER BY id')) _hobby(r),
  ];

  List<Hobby> archivedHobbies() => [
    for (final r in _db.select('SELECT * FROM hobbies WHERE archived = 1 ORDER BY id')) _hobby(r),
  ];

  /// Any hobby, archived or not.
  Hobby hobby(int id) => _hobby(_db.select('SELECT * FROM hobbies WHERE id = ?', [id]).first);

  static Hobby _hobby(Row r) => Hobby(
    r['id'] as int,
    r['name'] as String,
    r['emoji'] as String,
    r['color'] as int,
    archived: r['archived'] == 1,
    weeklyGoal: r['weekly_goal_minutes'] == null ? null : Duration(minutes: r['weekly_goal_minutes'] as int),
  );

  void addHobby(String name, String emoji, int color, {Duration? goal}) => _db.execute(
    'INSERT INTO hobbies (name, emoji, color, weekly_goal_minutes) VALUES (?, ?, ?, ?)',
    [name, emoji, color, goal?.inMinutes],
  );

  void updateHobby(int id, String name, String emoji, int color, {Duration? goal}) => _db.execute(
    'UPDATE hobbies SET name = ?, emoji = ?, color = ?, weekly_goal_minutes = ? WHERE id = ?',
    [name, emoji, color, goal?.inMinutes, id],
  );

  void setArchived(int id, bool archived) =>
      _db.execute('UPDATE hobbies SET archived = ? WHERE id = ?', [archived ? 1 : 0, id]);

  /// A finished session, or null if it is still running or does not exist.
  Session? finishedSession(int id) => sessions().where((s) => s.id == id).firstOrNull;

  /// Finished sessions, newest first.
  List<Session> sessions({int? hobbyId}) => [
    for (final r in _db.select(
      '''
      SELECT s.*, COALESCE((SELECT SUM(p.end_ms - p.start_ms) FROM pauses p WHERE p.session_id = s.id), 0) AS paused
      FROM sessions s WHERE s.end_ms IS NOT NULL AND (?1 IS NULL OR s.hobby_id = ?1)
      ORDER BY s.start_ms DESC, s.id DESC''',
      [hobbyId],
    ))
      Session(
        r['id'] as int,
        r['hobby_id'] as int,
        _time(r['start_ms'] as int),
        end: _time(r['end_ms'] as int),
        paused: Duration(milliseconds: r['paused'] as int),
      ),
  ];

  /// Every stretch of work without its pauses, oldest first. A running session counts until [now].
  List<Work> work(DateTime now, {int? hobbyId, DateTime? from}) {
    final args = [hobbyId, from?.millisecondsSinceEpoch];
    const which = '(?1 IS NULL OR s.hobby_id = ?1) AND (?2 IS NULL OR s.end_ms IS NULL OR s.end_ms > ?2)';
    final pauses = <int, List<(DateTime, DateTime)>>{};
    for (final r in _db.select(
      'SELECT p.* FROM pauses p JOIN sessions s ON s.id = p.session_id WHERE $which ORDER BY p.start_ms',
      args,
    )) {
      final end = r['end_ms'] as int?;
      (pauses[r['session_id'] as int] ??= []).add((_time(r['start_ms'] as int), end == null ? now : _time(end)));
    }
    final result = <Work>[];
    for (final r in _db.select('SELECT s.* FROM sessions s WHERE $which ORDER BY s.start_ms', args)) {
      final hobby = r['hobby_id'] as int;
      final endMs = r['end_ms'] as int?;
      var start = _time(r['start_ms'] as int);
      void add(DateTime end) {
        if (end.isAfter(start)) result.add(Work(hobby, start, end));
      }

      for (final (from, to) in pauses[r['id']] ?? const <(DateTime, DateTime)>[]) {
        add(from);
        start = to;
      }
      add(endMs == null ? now : _time(endMs));
    }
    return result;
  }

  /// The session's pauses in order. One that is still open lasts until [now].
  List<(DateTime, DateTime)> pauses(int sessionId, DateTime now) => [
    for (final r in _db.select('SELECT * FROM pauses WHERE session_id = ? ORDER BY start_ms', [sessionId]))
      (_time(r['start_ms'] as int), r['end_ms'] == null ? now : _time(r['end_ms'] as int)),
  ];

  void addSession(int hobbyId, DateTime start, DateTime end) => _db.execute(
    'INSERT INTO sessions (hobby_id, start_ms, end_ms) VALUES (?, ?, ?)',
    [hobbyId, start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
  );

  /// Corrects a session. A running one ends here. Pauses are cut to fit the new times.
  void updateSession(int id, int hobbyId, DateTime start, DateTime end) => _transaction(() {
    final from = start.millisecondsSinceEpoch;
    final to = end.millisecondsSinceEpoch;
    _db.execute('DELETE FROM pauses WHERE session_id = ? AND (start_ms >= ? OR end_ms <= ?)', [id, to, from]);
    _db.execute(
      'UPDATE pauses SET start_ms = MAX(start_ms, ?), end_ms = MIN(COALESCE(end_ms, ?), ?) WHERE session_id = ?',
      [from, to, to, id],
    );
    _db.execute('UPDATE sessions SET hobby_id = ?, start_ms = ?, end_ms = ? WHERE id = ?', [hobbyId, from, to, id]);
  });

  void deleteSession(int id) => _db.execute('DELETE FROM sessions WHERE id = ?', [id]);

  DateTime? get lastBackup {
    final rows = _db.select("SELECT value FROM settings WHERE key = 'last_backup_ms'");
    return rows.isEmpty ? null : _time(int.parse(rows.first['value'] as String));
  }

  set lastBackup(DateTime? at) =>
      _db.execute("INSERT OR REPLACE INTO settings VALUES ('last_backup_ms', ?)", ['${at!.millisecondsSinceEpoch}']);

  /// Hobbies and finished sessions as JSON. A running timer is left out.
  String exportJson(DateTime now) => const JsonEncoder.withIndent(' ').convert({
    'format': _backupFormat,
    'version': 1,
    'exportedAt': now.toUtc().toIso8601String(),
    'hobbies': [
      for (final r in _db.select('SELECT * FROM hobbies ORDER BY id'))
        {
          'id': r['id'],
          'name': r['name'],
          'emoji': r['emoji'],
          'color': r['color'],
          'weeklyGoalMinutes': r['weekly_goal_minutes'],
          'archived': r['archived'] == 1,
        },
    ],
    'sessions': [
      for (final r in _db.select('SELECT * FROM sessions WHERE end_ms IS NOT NULL ORDER BY id'))
        {
          'id': r['id'],
          'hobbyId': r['hobby_id'],
          'startMs': r['start_ms'],
          'endMs': r['end_ms'],
          'note': r['note'],
          'pauses': [
            for (final (start, end) in pauses(r['id'] as int, now))
              [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
          ],
        },
    ],
  });

  static const _backupFormat = 'timetrack-backup';

  /// How many sessions a backup holds. Throws a [FormatException] if the text is not a backup.
  static int sessionsInBackup(String text) => (_decode(text)['sessions'] as List).length;

  static Map<String, Object?> _decode(String text) {
    final data = jsonDecode(text);
    if (data is! Map<String, Object?> ||
        data['format'] != _backupFormat ||
        data['hobbies'] is! List ||
        data['sessions'] is! List) {
      throw const FormatException('This is not a Timetrack backup');
    }
    if (data['version'] != 1) throw const FormatException('This backup is from a newer version of the app');
    return data;
  }

  /// Replaces everything with the backup. If anything in it is wrong, nothing changes.
  void importJson(String text) {
    final data = _decode(text);
    _transaction(() {
      if (running() != null) throw StateError('Stop the timer first');
      _db.execute('DELETE FROM pauses; DELETE FROM sessions; DELETE FROM hobbies;');
      for (final h in (data['hobbies']! as List).cast<Map<String, Object?>>()) {
        _db.execute(
          'INSERT INTO hobbies (id, name, emoji, color, weekly_goal_minutes, archived) VALUES (?, ?, ?, ?, ?, ?)',
          [h['id'], h['name'], h['emoji'], h['color'], h['weeklyGoalMinutes'], h['archived'] == true ? 1 : 0],
        );
      }
      for (final s in (data['sessions']! as List).cast<Map<String, Object?>>()) {
        // A missing end would become a running timer.
        if (s['endMs'] is! int) throw const FormatException('A session in this backup has no end');
        _db.execute('INSERT INTO sessions (id, hobby_id, start_ms, end_ms, note) VALUES (?, ?, ?, ?, ?)', [
          s['id'],
          s['hobbyId'],
          s['startMs'],
          s['endMs'],
          s['note'],
        ]);
        for (final p in (s['pauses']! as List).cast<List<Object?>>()) {
          _db.execute('INSERT INTO pauses (session_id, start_ms, end_ms) VALUES (?, ?, ?)', [s['id'], p[0], p[1]]);
        }
      }
    });
  }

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
