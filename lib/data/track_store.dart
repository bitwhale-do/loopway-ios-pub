import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/track_point.dart';

/// 本地 SQLite 轨迹缓冲：采样点先落盘，再按 30s 批量上传。
/// 弱网未确认点保留 uploaded=0，下次请求凭 last_seq 增量补传。
class TrackStore {
  static const String _table = 'track_points';
  // v2：新增 is_mock / provider 列，保留插值补点标记（隧道补线）。
  static const int _dbVersion = 2;

  Database? _db;

  Future<void> open() async {
    if (_db != null) return;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'loopway_tracks.db'),
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_table (
            run_id TEXT NOT NULL,
            seq INTEGER NOT NULL,
            lng REAL NOT NULL,
            lat REAL NOT NULL,
            accuracy_m REAL NOT NULL,
            speed_mps REAL,
            recorded_at TEXT NOT NULL,
            uploaded INTEGER NOT NULL DEFAULT 0,
            is_mock INTEGER NOT NULL DEFAULT 0,
            provider TEXT,
            PRIMARY KEY (run_id, seq)
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_track_pending ON $_table (run_id, uploaded, seq)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE $_table ADD COLUMN is_mock INTEGER NOT NULL DEFAULT 0');
          await db.execute('ALTER TABLE $_table ADD COLUMN provider TEXT');
        }
      },
    );
  }

  Database get _database {
    final db = _db;
    if (db == null) throw StateError('TrackStore 尚未 open()');
    return db;
  }

  Future<void> insertPoint(String runId, TrackPoint point) async {
    await _database.insert(
      _table,
      point.toDb(runId),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> insertPoints(String runId, List<TrackPoint> points) async {
    if (points.isEmpty) return;
    final batch = _database.batch();
    for (final point in points) {
      batch.insert(
        _table,
        point.toDb(runId),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// 取未确认点（seq > afterSeq），单次不超过契约 maxItems=2000。
  Future<List<TrackPoint>> pendingPoints(
    String runId, {
    required int afterSeq,
    int limit = 2000,
  }) async {
    final rows = await _database.query(
      _table,
      where: 'run_id = ? AND seq > ? AND uploaded = 0',
      whereArgs: <Object?>[runId, afterSeq],
      orderBy: 'seq ASC',
      limit: limit,
    );
    return rows.map(TrackPoint.fromDb).toList(growable: false);
  }

  /// 服务端返回 last_seq 后，将 <= lastSeq 的点标记为已确认。
  Future<void> markUploaded(String runId, int lastSeq) async {
    await _database.update(
      _table,
      <String, Object?>{'uploaded': 1},
      where: 'run_id = ? AND seq <= ?',
      whereArgs: <Object?>[runId, lastSeq],
    );
  }

  Future<int> nextSeq(String runId) async {
    final rows = await _database.rawQuery(
      'SELECT MAX(seq) AS max_seq FROM $_table WHERE run_id = ?',
      <Object?>[runId],
    );
    final value = rows.first['max_seq'];
    return value == null ? 1 : (value as num).toInt() + 1;
  }

  Future<List<TrackPoint>> allPoints(String runId) async {
    final rows = await _database.query(
      _table,
      where: 'run_id = ?',
      whereArgs: <Object?>[runId],
      orderBy: 'seq ASC',
    );
    return rows.map(TrackPoint.fromDb).toList(growable: false);
  }

  Future<int> pendingCount(String runId) async {
    final rows = await _database.rawQuery(
      'SELECT COUNT(*) AS c FROM $_table WHERE run_id = ? AND uploaded = 0',
      <Object?>[runId],
    );
    return (rows.first['c'] as num).toInt();
  }

  Future<void> clearRun(String runId) async {
    await _database.delete(_table, where: 'run_id = ?', whereArgs: <Object?>[runId]);
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
