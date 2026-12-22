import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

/// One small interface over SQLite, so the same DAO code runs on three
/// backends:
///  * Android: the platform SQLite through sqflite.
///  * Plain browser: sqlite3 compiled to WebAssembly, stored by the browser.
///  * Desktop launcher: a real tbl.db file next to TBL.exe, reached through
///    the launcher's local bridge.
abstract class Backend {
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? args]);
  Future<List<Map<String, Object?>>> select(
    String table, {
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  });
  Future<int> insert(String table, Map<String, Object?> values);
  Future<int> update(String table, Map<String, Object?> values, {String? where, List<Object?>? whereArgs});
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs});
  Future<void> execute(String sql);

  /// Where the data actually lives, for the Settings screen.
  Future<String> describe();
}

class SqfliteBackend implements Backend {
  final Database db;
  final String label;
  SqfliteBackend(this.db, this.label);

  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? args]) => db.rawQuery(sql, args);

  @override
  Future<List<Map<String, Object?>>> select(String table,
          {List<String>? columns, String? where, List<Object?>? whereArgs, String? orderBy, int? limit}) =>
      db.query(table, columns: columns, where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);

  @override
  Future<int> insert(String table, Map<String, Object?> values) => db.insert(table, values);

  @override
  Future<int> update(String table, Map<String, Object?> values, {String? where, List<Object?>? whereArgs}) =>
      db.update(table, values, where: where, whereArgs: whereArgs);

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) =>
      db.delete(table, where: where, whereArgs: whereArgs);

  @override
  Future<void> execute(String sql) => db.execute(sql);

  @override
  Future<String> describe() async => label;
}

/// Talks to the desktop launcher. Every statement is executed by the launcher
/// against the real tbl.db file beside the exe.
class BridgeBackend implements Backend {
  final Uri base;
  final String dbPath;
  BridgeBackend(this.base, this.dbPath);

  Object? _encode(Object? v) {
    if (v is Uint8List) return {'\$b64': base64Encode(v)};
    if (v is List<int>) return {'\$b64': base64Encode(v)};
    return v;
  }

  Object? _decode(Object? v) {
    if (v is Map && v.containsKey('\$b64')) {
      return base64Decode(v['\$b64'] as String);
    }
    return v;
  }

  Future<Map<String, dynamic>> _post(String sql, [List<Object?>? args]) async {
    final res = await http.post(
      base.resolve('api/sql'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'sql': sql, 'args': (args ?? const []).map(_encode).toList()}),
    );
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['error'] != null) throw Exception(body['error']);
    return body;
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? args]) async {
    final body = await _post(sql, args);
    final rows = (body['rows'] as List).cast<Map<String, dynamic>>();
    return rows.map((r) => r.map((k, v) => MapEntry(k, _decode(v)))).toList();
  }

  @override
  Future<List<Map<String, Object?>>> select(String table,
      {List<String>? columns, String? where, List<Object?>? whereArgs, String? orderBy, int? limit}) {
    final cols = columns == null || columns.isEmpty ? '*' : columns.join(', ');
    final sql = StringBuffer('SELECT $cols FROM $table');
    if (where != null && where.trim().isNotEmpty) sql.write(' WHERE $where');
    if (orderBy != null && orderBy.trim().isNotEmpty) sql.write(' ORDER BY $orderBy');
    if (limit != null) sql.write(' LIMIT $limit');
    return rawQuery(sql.toString(), whereArgs);
  }

  @override
  Future<int> insert(String table, Map<String, Object?> values) async {
    if (values.isEmpty) return 0;
    final cols = values.keys.join(', ');
    final marks = List.filled(values.length, '?').join(', ');
    final body = await _post('INSERT INTO $table ($cols) VALUES ($marks)', values.values.toList());
    return (body['last_insert_id'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<int> update(String table, Map<String, Object?> values, {String? where, List<Object?>? whereArgs}) async {
    if (values.isEmpty) return 0;
    final sets = values.keys.map((k) => '$k = ?').join(', ');
    final sql = StringBuffer('UPDATE $table SET $sets');
    if (where != null && where.trim().isNotEmpty) sql.write(' WHERE $where');
    final args = [...values.values, ...(whereArgs ?? const [])];
    final body = await _post(sql.toString(), args);
    return (body['rows_affected'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) async {
    final sql = StringBuffer('DELETE FROM $table');
    if (where != null && where.trim().isNotEmpty) sql.write(' WHERE $where');
    final body = await _post(sql.toString(), whereArgs);
    return (body['rows_affected'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> execute(String sql) async {
    await _post(sql);
  }

  @override
  Future<String> describe() async => dbPath;
}

/// Looks for the desktop launcher before falling back to the browser database.
Future<BridgeBackend?> findBridge() async {
  if (!kIsWeb) return null;
  try {
    final res = await http
        .get(Uri.base.resolve('api/ping'))
        .timeout(const Duration(milliseconds: 900));
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['bridge'] != true) return null;
    return BridgeBackend(Uri.base, (body['db'] as String?) ?? 'tbl.db');
  } catch (_) {
    return null;
  }
}
