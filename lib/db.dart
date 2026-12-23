import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'backend.dart';
import 'models.dart';
import 'seed.dart';

/// One local SQLite database (`tbl.db`) is the only source of truth.
/// Android: the platform SQLite file. Browser: sqlite3 wasm kept by the
/// browser. Desktop launcher: the real tbl.db file next to the exe.
class Db {
  static Backend? _b;
  static Future<Backend>? _opening;

  /// The last startup problem, so a screen can show it instead of spinning.
  static String? lastError;
  static const dbName = 'tbl.db';
  static const schemaVersion = 1;

  static Future<Backend> backend() async {
    final existing = _b;
    if (existing != null) return existing;
    final opening = _opening;
    if (opening != null) return opening;
    final future = _open();
    _opening = future;
    try {
      return await future;
    } catch (e) {
      // Let the next attempt try again instead of handing every caller the
      // same failed future.
      _opening = null;
      lastError = '$e';
      rethrow;
    }
  }

  static Future<Backend> _open() async {
    final bridge = await findBridge();
    if (bridge != null) {
      await _createTablesOn(bridge);
      await _seedIfNeeded(bridge);
      _b = bridge;
      return bridge;
    }

    final Database db;
    final String label;
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
      db = await databaseFactory.openDatabase(
        dbName,
        options: OpenDatabaseOptions(version: schemaVersion, onConfigure: _configure, onCreate: _createTables),
      );
      label = 'Browser storage for this address (tbl.db, sqlite3 wasm)';
    } else {
      final dir = await getDatabasesPath();
      final path = p.join(dir, dbName);
      db = await openDatabase(path, version: schemaVersion, onConfigure: _configure, onCreate: _createTables);
      label = path;
    }
    final b = SqfliteBackend(db, label);
    // Repair a file left half-created by an interrupted first run, then seed.
    // Every statement is CREATE TABLE IF NOT EXISTS, so this is a no-op on a
    // healthy database.
    await _createTablesOn(b);
    // Seeding runs after the database is open. Doing ~150 inserts inside
    // onCreate keeps the open transaction busy and is what made the phone sit
    // on the loading spinner.
    await _seedIfNeeded(b);
    _b = b;
    return b;
  }

  static Future<void> _configure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
    // Write-ahead logging keeps reads fast while a session is writing answers.
    // Not every backend supports it (the browser build does not), so a refusal
    // here must not stop the app from opening.
    try {
      await db.execute('PRAGMA journal_mode = WAL');
      await db.execute('PRAGMA synchronous = NORMAL');
    } catch (_) {}
  }

  static Future<void> _createTables(Database db, int version) async {
    // One statement at a time: a batch inside onCreate keeps the open
    // transaction busy on Android.
    for (final sql in schema) {
      await db.execute(sql);
    }
  }

  static Future<void> _createTablesOn(Backend b) async {
    for (final sql in schema) {
      await b.execute(sql);
    }
    // Columns added after the first release. CREATE TABLE IF NOT EXISTS does
    // not add them to a database that already exists, so they are checked here
    // and added in place; no data is touched.
    try {
      final cols = await b.rawQuery('PRAGMA table_info(sessions)');
      final has = cols.any((c) => c['name'] == 'module_id');
      if (!has) {
        await b.execute('ALTER TABLE sessions ADD COLUMN module_id INTEGER REFERENCES modules(id) ON DELETE SET NULL');
      }
      final peerCols = await b.rawQuery('PRAGMA table_info(peer_ratings)');
      if (!peerCols.any((c) => c['name'] == 'criteria')) {
        await b.execute('ALTER TABLE peer_ratings ADD COLUMN criteria TEXT');
      }
      final sessionCols = await b.rawQuery('PRAGMA table_info(sessions)');
      if (!sessionCols.any((c) => c['name'] == 'peer_approved')) {
        await b.execute('ALTER TABLE sessions ADD COLUMN peer_approved TEXT');
      }
      final questionCols = await b.rawQuery('PRAGMA table_info(questions)');
      if (!questionCols.any((c) => c['name'] == 'review_flag')) {
        await b.execute('ALTER TABLE questions ADD COLUMN review_flag INTEGER NOT NULL DEFAULT 0');
      }
      final stepCols = await b.rawQuery('PRAGMA table_info(session_steps)');
      if (!stepCols.any((c) => c['name'] == 'gate_password')) {
        await b.execute('ALTER TABLE session_steps ADD COLUMN gate_password TEXT');
      }
    } catch (e) {
      lastError = 'migrate: $e';
    }
  }

  /// Puts the sample course in an empty database. Never blocks opening: a
  /// failure is recorded and the app still starts.
  static Future<void> _seedIfNeeded(Backend b) async {
    try {
      final courses = await b.rawQuery('SELECT COUNT(*) AS n FROM courses');
      final n = (courses.isEmpty ? 0 : (courses.first['n'] as num?)?.toInt()) ?? 0;
      if (n == 0) {
        await seedDatabase(b);
      } else {
        final rows = await b.rawQuery('SELECT COUNT(*) AS n FROM schedule_items');
        final s = (rows.isEmpty ? 0 : (rows.first['n'] as num?)?.toInt()) ?? 0;
        if (s == 0) await seedSchedule(b);
      }
    } catch (e) {
      lastError = 'seed: $e';
      try {
        await b.rawQuery('INSERT OR REPLACE INTO app_meta(key, value) VALUES(?, ?)', ['seed_error', '$e']);
      } catch (_) {}
    }
  }

  /// Deletes the local database and starts again. Used by the "Start fresh"
  /// button when a first run left a file the app cannot open.
  static Future<void> resetLocal() async {
    try {
      if (kIsWeb) {
        databaseFactory = databaseFactoryFfiWeb;
        await databaseFactory.deleteDatabase(dbName);
      } else {
        final dir = await getDatabasesPath();
        await deleteDatabase(p.join(dir, dbName));
      }
    } catch (_) {}
    _b = null;
    _opening = null;
    lastError = null;
  }

  static Future<void> upgrade() async {
    final b = await backend();
    await _createTablesOn(b);
  }

  static Future<List<Map<String, Object?>>> q(String sql, [List<Object?>? args]) async {
    final b = await backend();
    return b.rawQuery(sql, args);
  }

  static Future<void> exec(String sql, [List<Object?>? args]) async {
    final b = await backend();
    if (args == null || args.isEmpty) {
      await b.execute(sql);
    } else {
      await b.rawQuery(sql, args);
    }
  }

  /// Tables whose values are never written into the log: it records that an
  /// answer or a peer rating changed, not what it was.
  static const _quietTables = {'responses', 'team_responses', 'peer_ratings', 'preparation', 'attendance'};

  /// Rows that are part of another record (a step of a session, a question
  /// attached to it, a member of a team). Logging each one buries the entry the
  /// teacher cares about, so they are not logged on their own.
  static const _skipTables = {
    'session_questions',
    'session_steps',
    'team_members',
    'module_students',
    'enrollments',
    'question_options',
    'step_extensions',
    'session_reports',
    'app_meta',
  };

  /// One line in the activity log. Never throws: a failed log must not fail the
  /// write it describes.
  static Future<void> _audit(String action, String table, {Object? entityId, Map<String, Object?>? values, String? where}) async {
    if (table == 'audit_log' || _skipTables.contains(table)) return;
    try {
      final detail = values == null
          ? (where ?? '')
          : _quietTables.contains(table)
              ? '${values.keys.join(', ')} changed'
              : values.entries.where((e) => e.value != null).map((e) => '${e.key}=${e.value}').join(', ');
      await exec(
        'INSERT INTO audit_log(at, actor, action, entity, entity_id, detail) VALUES(?,?,?,?,?,?)',
        [
          DateTime.now().toIso8601String(),
          'teacher',
          action,
          table,
          entityId?.toString() ?? '',
          detail.length > 300 ? '${detail.substring(0, 300)}...' : detail,
        ],
      );
    } catch (_) {}
  }

  static Future<int> insert(String table, Map<String, Object?> values) async {
    final b = await backend();
    final id = await b.insert(table, values);
    await _audit('create', table, entityId: id, values: values);
    return id;
  }

  static Future<int> update(String table, Map<String, Object?> values, {String? where, List<Object?>? whereArgs}) async {
    final b = await backend();
    final n = await b.update(table, values, where: where, whereArgs: whereArgs);
    await _audit('update', table, entityId: whereArgs?.join(','), values: values);
    return n;
  }

  static Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) async {
    final b = await backend();
    final n = await b.delete(table, where: where, whereArgs: whereArgs);
    await _audit('delete', table, entityId: whereArgs?.join(','), values: null, where: where ?? '');
    return n;
  }

  /// Every table, parents first, so a restore can put them back in this order.
  static const backupTables = <String>[
    'courses',
    'modules',
    'materials',
    'students',
    'enrollments',
    'module_students',
    'questions',
    'question_options',
    'sessions',
    'session_steps',
    'session_questions',
    'teams',
    'team_members',
    'attendance',
    'preparation',
    'responses',
    'team_responses',
    'peer_ratings',
    'session_materials',
    'schedule_items',
    'step_extensions',
    'session_reports',
    'app_meta',
    'audit_log',
  ];

  /// The whole database as plain JSON, every table and every row. This is what
  /// has to survive an uninstall, so it is the file to take before removing the
  /// app.
  static Future<Map<String, Object?>> fullBackup() async {
    final tables = <String, Object?>{};
    for (final t in backupTables) {
      tables[t] = await q('SELECT * FROM $t');
    }
    return {
      'app': 'TBL',
      'format': 1,
      'taken_at': DateTime.now().toIso8601String(),
      'tables': tables,
    };
  }

  /// Puts a backup back: every table is emptied and refilled from the file.
  /// Returns how many rows went in, per table, so the caller can show it.
  static Future<Map<String, int>> restoreBackup(Map<String, Object?> data) async {
    final tables = (data['tables'] as Map?) ?? const {};
    final restored = <String, int>{};
    await exec('PRAGMA foreign_keys = OFF');
    try {
      for (final t in backupTables.reversed) {
        await exec('DELETE FROM $t');
      }
      for (final t in backupTables) {
        final rows = (tables[t] as List?) ?? const [];
        for (final row in rows) {
          if (row is! Map) continue;
          final values = <String, Object?>{};
          row.forEach((k, v) => values['$k'] = v);
          if (values.isEmpty) continue;
          final cols = values.keys.toList();
          final marks = List.filled(cols.length, '?').join(',');
          await exec('INSERT INTO $t(${cols.join(',')}) VALUES($marks)', values.values.toList());
        }
        restored[t] = rows.length;
      }
    } finally {
      await exec('PRAGMA foreign_keys = ON');
    }
    return restored;
  }

  /// The newest entries first, for the Settings screen.
  static Future<List<Map<String, Object?>>> auditLog({int limit = 100}) async =>
      q('SELECT * FROM audit_log ORDER BY id DESC LIMIT ?', [limit]);

  static Future<String> describe() async {
    final b = await backend();
    return b.describe();
  }

  static const schema = <String>[
    '''CREATE TABLE IF NOT EXISTS courses(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      code TEXT,
      term TEXT,
      description TEXT,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS modules(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      course_id INTEGER NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      position INTEGER NOT NULL DEFAULT 0
    )''',
    '''CREATE TABLE IF NOT EXISTS materials(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      module_id INTEGER NOT NULL REFERENCES modules(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      kind TEXT NOT NULL DEFAULT 'note',
      body TEXT,
      link TEXT,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS preparation(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      prepared_at TEXT NOT NULL,
      UNIQUE(session_id, student_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS session_materials(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      kind TEXT NOT NULL DEFAULT 'note',
      body TEXT,
      link TEXT,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS module_students(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      module_id INTEGER NOT NULL REFERENCES modules(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      UNIQUE(module_id, student_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS students(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      student_no TEXT,
      gender TEXT NOT NULL DEFAULT 'M',
      email TEXT,
      active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS enrollments(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      course_id INTEGER NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      UNIQUE(course_id, student_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS sessions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      course_id INTEGER NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
      module_id INTEGER REFERENCES modules(id) ON DELETE SET NULL,
      title TEXT NOT NULL,
      session_date TEXT,
      status TEXT NOT NULL DEFAULT 'planned',
      attendance_code TEXT,
      current_step INTEGER NOT NULL DEFAULT 0,
      peer_approved TEXT,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS session_steps(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      kind TEXT NOT NULL,
      title TEXT NOT NULL,
      position INTEGER NOT NULL DEFAULT 0,
      duration_min INTEGER NOT NULL DEFAULT 10,
      started_at TEXT,
      ended_at TEXT,
      gate_password TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS session_questions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      question_id INTEGER NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
      position INTEGER NOT NULL DEFAULT 0,
      phase TEXT NOT NULL DEFAULT 'irat',
      UNIQUE(session_id, question_id, phase)
    )''',
    '''CREATE TABLE IF NOT EXISTS questions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      course_id INTEGER REFERENCES courses(id) ON DELETE SET NULL,
      module_id INTEGER REFERENCES modules(id) ON DELETE SET NULL,
      type TEXT NOT NULL DEFAULT 'mcq',
      parent_id INTEGER REFERENCES questions(id) ON DELETE CASCADE,
      case_text TEXT,
      image TEXT,
      answer TEXT,
      tolerance REAL,
      stem TEXT NOT NULL,
      explanation TEXT,
      difficulty TEXT NOT NULL DEFAULT 'medium',
      points REAL NOT NULL DEFAULT 1,
      review_flag INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS question_options(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      question_id INTEGER NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
      label TEXT NOT NULL,
      text TEXT NOT NULL,
      pair TEXT,
      is_correct INTEGER NOT NULL DEFAULT 0,
      position INTEGER NOT NULL DEFAULT 0
    )''',
    '''CREATE TABLE IF NOT EXISTS teams(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      color TEXT NOT NULL DEFAULT '#4F46E5',
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS team_members(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      team_id INTEGER NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      UNIQUE(team_id, student_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS attendance(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      method TEXT NOT NULL DEFAULT 'manual',
      checked_in_at TEXT NOT NULL,
      UNIQUE(session_id, student_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS responses(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      question_id INTEGER NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      team_id INTEGER,
      phase TEXT NOT NULL DEFAULT 'irat',
      answer TEXT,
      is_correct INTEGER,
      score REAL,
      submitted_at TEXT NOT NULL,
      UNIQUE(session_id, question_id, student_id, phase)
    )''',
    '''CREATE TABLE IF NOT EXISTS team_responses(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      question_id INTEGER NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
      team_id INTEGER NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
      phase TEXT NOT NULL DEFAULT 'trat',
      answer TEXT,
      is_correct INTEGER,
      score REAL,
      submitted_by INTEGER,
      submitted_at TEXT NOT NULL,
      UNIQUE(session_id, question_id, team_id, phase)
    )''',
    '''CREATE TABLE IF NOT EXISTS peer_ratings(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      rater_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      ratee_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      score INTEGER NOT NULL,
      comment TEXT,
      criteria TEXT,
      created_at TEXT NOT NULL,
      UNIQUE(session_id, rater_id, ratee_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS schedule_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      course_id INTEGER REFERENCES courses(id) ON DELETE CASCADE,
      day TEXT NOT NULL,
      start_time TEXT NOT NULL,
      end_time TEXT,
      topic TEXT NOT NULL,
      place TEXT,
      university TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS step_extensions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      step_id INTEGER NOT NULL REFERENCES session_steps(id) ON DELETE CASCADE,
      student_id INTEGER NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      extra_min INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      UNIQUE(step_id, student_id)
    )''',
    '''CREATE TABLE IF NOT EXISTS session_reports(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
      kind TEXT NOT NULL,
      name TEXT NOT NULL,
      created_at TEXT NOT NULL
    )''',
    '''CREATE TABLE IF NOT EXISTS audit_log(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      at TEXT NOT NULL,
      actor TEXT NOT NULL DEFAULT 'teacher',
      action TEXT NOT NULL,
      entity TEXT NOT NULL,
      entity_id TEXT,
      detail TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS app_meta(
      key TEXT PRIMARY KEY,
      value TEXT
    )''',
    'CREATE INDEX IF NOT EXISTS idx_modules_course ON modules(course_id)',
    'CREATE INDEX IF NOT EXISTS idx_materials_module ON materials(module_id)',
    'CREATE INDEX IF NOT EXISTS idx_session_materials ON session_materials(session_id)',
    'CREATE INDEX IF NOT EXISTS idx_module_students ON module_students(module_id, student_id)',
    'CREATE INDEX IF NOT EXISTS idx_enrollments_course ON enrollments(course_id, student_id)',
    'CREATE INDEX IF NOT EXISTS idx_sessions_course ON sessions(course_id, session_date)',
    'CREATE INDEX IF NOT EXISTS idx_sessions_module ON sessions(module_id)',
    'CREATE INDEX IF NOT EXISTS idx_steps_session ON session_steps(session_id, position)',
    'CREATE INDEX IF NOT EXISTS idx_session_questions ON session_questions(session_id, position)',
    'CREATE INDEX IF NOT EXISTS idx_questions_course ON questions(course_id, module_id)',
    'CREATE INDEX IF NOT EXISTS idx_options_question ON question_options(question_id)',
    'CREATE INDEX IF NOT EXISTS idx_teams_session ON teams(session_id)',
    'CREATE INDEX IF NOT EXISTS idx_team_members ON team_members(team_id, student_id)',
    'CREATE INDEX IF NOT EXISTS idx_attendance_session ON attendance(session_id, student_id)',
    'CREATE INDEX IF NOT EXISTS idx_preparation_session ON preparation(session_id, student_id)',
    'CREATE INDEX IF NOT EXISTS idx_responses_session ON responses(session_id, phase, student_id)',
    'CREATE INDEX IF NOT EXISTS idx_team_responses_session ON team_responses(session_id, phase, team_id)',
    'CREATE INDEX IF NOT EXISTS idx_peer_session ON peer_ratings(session_id, ratee_id)',
    'CREATE INDEX IF NOT EXISTS idx_schedule_course ON schedule_items(course_id)',
    'CREATE INDEX IF NOT EXISTS idx_reports_session ON session_reports(session_id, created_at)',
    'CREATE INDEX IF NOT EXISTS idx_extensions_step ON step_extensions(step_id)',
  ];

  // ---------------------------------------------------------------- queries
  static Future<List<Course>> courses() async =>
      (await q('SELECT * FROM courses ORDER BY id')).map(Course.from).toList();

  static Future<Course?> course(int id) async {
    final rows = await q('SELECT * FROM courses WHERE id = ?', [id]);
    return rows.isEmpty ? null : Course.from(rows.first);
  }

  static Future<List<Module>> modules(int courseId) async =>
      (await q('SELECT * FROM modules WHERE course_id = ? ORDER BY position, id', [courseId])).map(Module.from).toList();

  static Future<List<TblMaterial>> materials(int moduleId) async =>
      (await q('SELECT * FROM materials WHERE module_id = ? ORDER BY id', [moduleId])).map(TblMaterial.from).toList();

  static Future<List<Student>> moduleStudents(int moduleId) async => (await q(
        'SELECT s.* FROM students s JOIN module_students m ON m.student_id = s.id WHERE m.module_id = ? AND s.active = 1 ORDER BY s.name',
        [moduleId],
      ))
          .map(Student.from)
          .toList();

  /// Student counts for every module at once, so a course page runs one query
  /// instead of one per module.
  static Future<Map<int, int>> moduleStudentCounts() async {
    final rows = await q('SELECT module_id, COUNT(*) AS n FROM module_students GROUP BY module_id');
    return {for (final r in rows) (r['module_id'] as int): ((r['n'] as num?) ?? 0).toInt()};
  }

  /// Materials for a set of modules in a single query.
  static Future<Map<int, List<TblMaterial>>> materialsFor(Iterable<int> moduleIds) async {
    final ids = moduleIds.toList();
    if (ids.isEmpty) return {};
    final marks = List.filled(ids.length, '?').join(',');
    final rows = await q('SELECT * FROM materials WHERE module_id IN ($marks) ORDER BY id', ids);
    final out = <int, List<TblMaterial>>{};
    for (final r in rows) {
      final m = TblMaterial.from(r);
      (out[m.moduleId] ??= <TblMaterial>[]).add(m);
    }
    return out;
  }

  /// Members of every team in one query, keyed by team id.
  static Future<Map<int, List<Student>>> teamMembersFor(Iterable<int> teamIds) async {
    final ids = teamIds.toList();
    if (ids.isEmpty) return {};
    final marks = List.filled(ids.length, '?').join(',');
    final rows = await q(
      'SELECT m.team_id AS team_id, s.* FROM team_members m JOIN students s ON s.id = m.student_id WHERE m.team_id IN ($marks) ORDER BY s.name',
      ids,
    );
    final out = <int, List<Student>>{};
    for (final r in rows) {
      (out[(r['team_id'] as int)] ??= <Student>[]).add(Student.from(r));
    }
    return out;
  }

  static Future<int> moduleStudentCount(int moduleId) async =>
      count('SELECT COUNT(*) FROM module_students WHERE module_id = ?', [moduleId]);

  static Future<void> setModuleStudent(int moduleId, int studentId, bool member) async {
    if (member) {
      await exec('INSERT OR IGNORE INTO module_students(module_id, student_id) VALUES(?, ?)', [moduleId, studentId]);
    } else {
      await exec('DELETE FROM module_students WHERE module_id = ? AND student_id = ?', [moduleId, studentId]);
    }
  }

  static Future<List<Student>> students() async =>
      (await q('SELECT * FROM students WHERE active = 1 ORDER BY name')).map(Student.from).toList();

  static Future<List<Student>> courseStudents(int courseId) async => (await q(
        'SELECT s.* FROM students s JOIN enrollments e ON e.student_id = s.id WHERE e.course_id = ? AND s.active = 1 ORDER BY s.name',
        [courseId],
      ))
          .map(Student.from)
          .toList();

  static Future<TblSession?> session_(int id) async {
    final rows = await q('SELECT * FROM sessions WHERE id = ?', [id]);
    return rows.isEmpty ? null : TblSession.from(rows.first);
  }

  static Future<List<Team>> teams_(int sessionId) async =>
      (await q('SELECT * FROM teams WHERE session_id = ? ORDER BY id', [sessionId])).map(Team.from).toList();

  static Future<List<TblSession>> sessions({int? courseId}) async {
    final rows = courseId == null
        ? await q('SELECT * FROM sessions ORDER BY session_date DESC, id DESC')
        : await q('SELECT * FROM sessions WHERE course_id = ? ORDER BY session_date DESC, id DESC', [courseId]);
    return rows.map(TblSession.from).toList();
  }

  static Future<List<TblSession>> sessionsForModule(int moduleId) async =>
      (await q('SELECT * FROM sessions WHERE module_id = ? ORDER BY session_date, id', [moduleId])).map(TblSession.from).toList();

  /// Material that belongs to one session, not to the whole module.
  static Future<List<TblMaterial>> sessionMaterials(int sessionId) async => (await q(
        'SELECT id, session_id AS module_id, title, kind, body, link FROM session_materials WHERE session_id = ? ORDER BY id',
        [sessionId],
      ))
          .map(TblMaterial.from)
          .toList();

  /// How many materials each session carries, in one query.
  static Future<Map<int, int>> sessionMaterialCounts() async {
    final rows = await q('SELECT session_id, COUNT(*) AS n FROM session_materials GROUP BY session_id');
    return {for (final r in rows) (r['session_id'] as int): ((r['n'] as num?) ?? 0).toInt()};
  }

  /// Every module's sessions in one query, keyed by module id.
  static Future<Map<int, List<TblSession>>> sessionsByModule() async {
    final rows = await q('SELECT * FROM sessions WHERE module_id IS NOT NULL ORDER BY session_date, id');
    final out = <int, List<TblSession>>{};
    for (final r in rows) {
      final s = TblSession.from(r);
      (out[s.moduleId!] ??= <TblSession>[]).add(s);
    }
    return out;
  }

  /// The marks a session is worth: the points of the questions attached to it.
  static Future<Map<int, double>> sessionMarks() async {
    final rows = await q(
      'SELECT sq.session_id AS session_id, SUM(q.points) AS m FROM session_questions sq '
      'JOIN questions q ON q.id = sq.question_id GROUP BY sq.session_id',
    );
    return {for (final r in rows) (r['session_id'] as int): ((r['m'] as num?) ?? 0).toDouble()};
  }

  /// A module's marks are the sum of its sessions' marks.
  static Future<Map<int, double>> moduleMarks() async {
    final rows = await q(
      'SELECT s.module_id AS module_id, SUM(q.points) AS m FROM sessions s '
      'JOIN session_questions sq ON sq.session_id = s.id '
      'JOIN questions q ON q.id = sq.question_id '
      'WHERE s.module_id IS NOT NULL GROUP BY s.module_id',
    );
    return {for (final r in rows) (r['module_id'] as int): ((r['m'] as num?) ?? 0).toDouble()};
  }

  /// How many sessions each module holds, in one query.
  static Future<Map<int, int>> sessionCountsByModule() async {
    final rows = await q('SELECT module_id, COUNT(*) AS n FROM sessions WHERE module_id IS NOT NULL GROUP BY module_id');
    return {for (final r in rows) (r['module_id'] as int): ((r['n'] as num?) ?? 0).toInt()};
  }

  /// Creates a session inside a module with the six TBL steps and the course's
  /// questions attached, so the teacher never builds those by hand.
  static Future<int> createSession({
    required int courseId,
    int? moduleId,
    required String title,
    required String code,
  }) async {
    final id = await insert('sessions', {
      'course_id': courseId,
      'module_id': moduleId,
      'title': title,
      'session_date': today(),
      'status': 'planned',
      'attendance_code': code,
      'current_step': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    const steps = <List<Object>>[
      ['irat', 'iRAT — individual readiness', 10],
      ['trat', 'tRAT — team readiness', 20],
      ['clarify', 'Clarification', 10],
      ['application', 'Application exercise', 25],
      ['peer', 'Peer evaluation', 5],
      ['wrap', 'Wrap-up & report', 5],
    ];
    for (var i = 0; i < steps.length; i++) {
      await insert('session_steps', {
        'session_id': id,
        'kind': steps[i][0],
        'title': steps[i][1],
        'position': i,
        'duration_min': steps[i][2],
      });
    }
    final attached = await questions(courseId: courseId);
    for (var i = 0; i < attached.length; i++) {
      await insert('session_questions', {'session_id': id, 'question_id': attached[i].id, 'position': i, 'phase': 'irat'});
    }
    return id;
  }

  /// Copies a session as a template for the next run: the same steps with
  /// their timings and gate passwords, the same questions in the same order,
  /// and the same session material. Teams, answers, check-ins and peer ratings
  /// are deliberately left behind - a template is the plan, not the history.
  static Future<int> copySession(int sessionId, {String? title, String? code}) async {
    final src = await session_(sessionId);
    if (src == null) throw Exception('That session no longer exists.');
    final newTitle = title?.trim().isNotEmpty == true ? title!.trim() : '${src.title} (copy)';
    final newCode = (code?.trim().isNotEmpty == true ? code!.trim() : src.code).toUpperCase();
    final id = await insert('sessions', {
      'course_id': src.courseId,
      'module_id': src.moduleId,
      'title': newTitle,
      'session_date': today(),
      'status': 'planned',
      'attendance_code': newCode,
      'current_step': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    for (final st in await steps(sessionId)) {
      await insert('session_steps', {
        'session_id': id,
        'kind': st.kind,
        'title': st.title,
        'position': st.position,
        'duration_min': st.durationMin,
        if ((st.gatePassword ?? '').isNotEmpty) 'gate_password': st.gatePassword,
      });
    }
    final attached = await q('SELECT question_id, position, phase FROM session_questions WHERE session_id = ? ORDER BY position, id', [sessionId]);
    for (final r in attached) {
      await insert('session_questions', {
        'session_id': id,
        'question_id': r['question_id'],
        'position': r['position'],
        'phase': r['phase'],
      });
    }
    final mats = await q('SELECT title, kind, body, link FROM session_materials WHERE session_id = ? ORDER BY id', [sessionId]);
    for (final m in mats) {
      await insert('session_materials', {
        'session_id': id,
        'title': m['title'],
        'kind': m['kind'],
        'body': m['body'],
        'link': m['link'],
        'created_at': DateTime.now().toIso8601String(),
      });
    }
    return id;
  }

  static Future<TblSession?> session(int id) async {
    final rows = await q('SELECT * FROM sessions WHERE id = ?', [id]);
    return rows.isEmpty ? null : TblSession.from(rows.first);
  }

  static Future<List<SessionStep>> steps(int sessionId) async =>
      (await q('SELECT * FROM session_steps WHERE session_id = ? ORDER BY position, id', [sessionId])).map(SessionStep.from).toList();

  static Future<List<Team>> teams(int sessionId) async =>
      (await q('SELECT * FROM teams WHERE session_id = ? ORDER BY id', [sessionId])).map(Team.from).toList();

  static Future<List<Student>> teamMembers(int teamId) async => (await q(
        'SELECT s.* FROM students s JOIN team_members m ON m.student_id = s.id WHERE m.team_id = ? ORDER BY s.name',
        [teamId],
      ))
          .map(Student.from)
          .toList();

  /// Every checked-in student must be in a team before the team readiness test.
  /// Creates teams (same gender together, four per team) when none exist and
  /// adds anyone still unassigned to the smallest team of their gender.
  static Future<int> ensureTeamsForSession(int sessionId, {int size = 4}) async {
    final session = await session_(sessionId);
    if (session == null) return 0;
    final attendees = (await q(
      'SELECT s.* FROM students s JOIN attendance a ON a.student_id = s.id WHERE a.session_id = ? ORDER BY s.name',
      [sessionId],
    ))
        .map(Student.from)
        .toList();
    if (attendees.isEmpty) return 0;
    final teams = await teams_(sessionId);
    final assigned = await teamOfStudent(sessionId);

    if (teams.isEmpty) {
      final males = attendees.where((s) => s.gender != 'F').toList()..shuffle();
      final females = attendees.where((s) => s.gender == 'F').toList()..shuffle();
      final groups = <List<Student>>[];
      for (final group in [males, females]) {
        for (var i = 0; i < group.length; i += size) {
          groups.add(group.sublist(i, min(i + size, group.length)));
        }
      }
      const colors = ['#4F46E5', '#0D9488', '#DB2777', '#F59E0B', '#2563EB', '#7C3AED'];
      for (var i = 0; i < groups.length; i++) {
        final id = await insert('teams', {
          'session_id': sessionId,
          'name': 'Team ${String.fromCharCode(65 + i)}',
          'color': colors[i % colors.length],
          'created_at': DateTime.now().toIso8601String(),
        });
        for (final st in groups[i]) {
          await insert('team_members', {'team_id': id, 'student_id': st.id});
        }
      }
      return groups.length;
    }

    final members = <int, List<Student>>{};
    for (final t in teams) {
      members[t.id] = await teamMembers(t.id);
    }
    for (final student in attendees) {
      if (assigned.containsKey(student.id)) continue;
      int? target;
      var best = 1 << 30;
      for (final t in teams) {
        final list = members[t.id] ?? const <Student>[];
        final sameGender = list.isNotEmpty && (list.first.gender == 'F') == (student.gender == 'F');
        if (list.isNotEmpty && !sameGender) continue;
        if (list.length < best) {
          best = list.length;
          target = t.id;
        }
      }
      target ??= teams.first.id;
      await insert('team_members', {'team_id': target, 'student_id': student.id});
      members[target] = [...(members[target] ?? const <Student>[]), student];
    }
    return teams.length;
  }

  static Future<Map<int, int>> teamOfStudent(int sessionId) async {
    final rows = await q(
      'SELECT m.student_id, m.team_id FROM team_members m JOIN teams t ON t.id = m.team_id WHERE t.session_id = ?',
      [sessionId],
    );
    return {for (final r in rows) (r['student_id'] as int): (r['team_id'] as int)};
  }

  static Future<List<Question>> questions({int? courseId, int? moduleId, String? type}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (courseId != null) {
      where.add('course_id = ?');
      args.add(courseId);
    }
    if (moduleId != null) {
      where.add('module_id = ?');
      args.add(moduleId);
    }
    if (type != null) {
      where.add('type = ?');
      args.add(type);
    }
    final sql = 'SELECT * FROM questions ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY id DESC';
    return (await q(sql, args)).map(Question.from).toList();
  }

  static Future<List<Option>> options(int questionId) async =>
      (await q('SELECT * FROM question_options WHERE question_id = ? ORDER BY position, id', [questionId])).map(Option.from).toList();

  /// The questions of a session in order. A case scenario is followed by its
  /// sub-questions so students see the scenario once and then each part.
  static Future<List<Question>> sessionQuestions(int sessionId) async {
    final roots = (await q(
      'SELECT q.* FROM questions q JOIN session_questions sq ON sq.question_id = q.id WHERE sq.session_id = ? ORDER BY sq.position, sq.id',
      [sessionId],
    ))
        .map(Question.from)
        .toList();
    final out = <Question>[];
    for (final root in roots) {
      out.add(root);
      if (root.type == 'case') {
        final children = await q('SELECT * FROM questions WHERE parent_id = ? ORDER BY id', [root.id]);
        out.addAll(children.map(Question.from));
      }
    }
    return out;
  }

  /// How one question has behaved every time it was used: which session, how
  /// many answered it in the iRAT, and the share who got it right.
  static Future<List<Map<String, Object?>>> questionHistory(int questionId) async => q(
        'SELECT r.session_id AS session_id, s.title AS title, s.session_date AS date, '
        'COUNT(*) AS answered, AVG(r.score) AS difficulty '
        'FROM responses r JOIN sessions s ON s.id = r.session_id '
        'WHERE r.question_id = ? AND r.phase = ? '
        'GROUP BY r.session_id ORDER BY s.session_date DESC, r.session_id DESC',
        [questionId, 'irat'],
      );

  /// Who marked themselves prepared before the session.
  static Future<Set<int>> prepared(int sessionId) async {
    final rows = await q('SELECT student_id FROM preparation WHERE session_id = ?', [sessionId]);
    return {for (final r in rows) r['student_id'] as int};
  }

  static Future<void> setPrepared(int sessionId, int studentId, bool prepared) async {
    if (prepared) {
      await exec('INSERT OR IGNORE INTO preparation(session_id, student_id, prepared_at) VALUES(?,?,?)',
          [sessionId, studentId, DateTime.now().toIso8601String()]);
    } else {
      await exec('DELETE FROM preparation WHERE session_id = ? AND student_id = ?', [sessionId, studentId]);
    }
  }

  /// A small key/value store for app-level flags.
  static Future<String?> meta(String key) async {
    final rows = await q('SELECT value FROM app_meta WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  static Future<void> setMeta(String key, String value) async {
    await exec('INSERT OR REPLACE INTO app_meta(key, value) VALUES(?, ?)', [key, value]);
  }

  /// The students checked in to a session, by name.
  static Future<List<Student>> attendeeStudents(int sessionId) async => (await q(
        'SELECT s.* FROM students s JOIN attendance a ON a.student_id = s.id WHERE a.session_id = ? ORDER BY s.name',
        [sessionId],
      ))
          .map(Student.from)
          .toList();

  /// Finds a student by their class number, or null.
  static Future<Student?> studentByNumber(String number) async {
    if (number.trim().isEmpty) return null;
    final rows = await q('SELECT * FROM students WHERE student_no = ? LIMIT 1', [number.trim()]);
    return rows.isEmpty ? null : Student.from(rows.first);
  }

  static Future<Set<int>> attendees(int sessionId) async {
    final rows = await q('SELECT student_id FROM attendance WHERE session_id = ?', [sessionId]);
    return {for (final r in rows) r['student_id'] as int};
  }

  static Future<void> checkIn(int sessionId, int studentId, {String method = 'manual'}) async {
    await exec(
      'INSERT OR IGNORE INTO attendance(session_id, student_id, method, checked_in_at) VALUES(?,?,?,?)',
      [sessionId, studentId, method, DateTime.now().toIso8601String()],
    );
  }

  static Future<void> checkOut(int sessionId, int studentId) async {
    await exec('DELETE FROM attendance WHERE session_id = ? AND student_id = ?', [sessionId, studentId]);
  }

  static Future<List<Map<String, Object?>>> schedule(int? courseId) async {
    if (courseId == null) return q('SELECT * FROM schedule_items ORDER BY id');
    return q('SELECT * FROM schedule_items WHERE course_id = ? ORDER BY id', [courseId]);
  }

  static Future<int> count(String sql, [List<Object?>? args]) async {
    final rows = await q(sql, args);
    if (rows.isEmpty) return 0;
    final v = rows.first.values.first;
    return (v as num?)?.toInt() ?? 0;
  }

  static Future<double> avg(String sql, [List<Object?>? args]) async {
    final rows = await q(sql, args);
    if (rows.isEmpty) return 0;
    final v = rows.first.values.first;
    return (v as num?)?.toDouble() ?? 0;
  }

  static String today() => DateTime.now().toIso8601String().substring(0, 10);
}
