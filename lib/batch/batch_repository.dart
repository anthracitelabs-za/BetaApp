import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:sqflite/sqflite.dart';

enum BatchMode { count, ignore }

enum BatchDisposition { accepted, replayed, duplicate, sensitive, unavailable }

class BatchSession {
  BatchSession._(Map<String, Object?> row)
    : id = row['id'] as int,
      title = row['title'] as String,
      mode = BatchMode.values.byName(row['duplicate_mode'] as String),
      startedAtMs = row['started_at_ms'] as int,
      closedAtMs = row['closed_at_ms'] as int?;

  final int id;
  final String title;
  final BatchMode mode;
  final int startedAtMs;
  final int? closedAtMs;
}

class BatchEvent {
  BatchEvent._(Map<String, Object?> row)
    : id = row['id'] as int,
      eventKey = row['event_key'] as String,
      format = row['format'] as String,
      raw = row['raw'] as String,
      scannedAtMs = row['scanned_at_ms'] as int;

  final int id;
  final String eventKey;
  final String format;
  final String raw;
  final int scannedAtMs;
}

class BatchSnapshot {
  const BatchSnapshot({
    required this.session,
    required this.total,
    required this.distinct,
    this.last,
  });

  final BatchSession session;
  final int total;
  final int distinct;
  final BatchEvent? last;
}

class BatchWrite {
  const BatchWrite(this.disposition, this.snapshot);

  final BatchDisposition disposition;
  final BatchSnapshot snapshot;
}

class BatchRepository {
  BatchRepository({
    Future<Database> Function()? openDatabase,
    DateTime Function()? clock,
  }) : _openDatabase = openDatabase ?? openProductionScannerDatabase,
       _clock = clock ?? DateTime.now;

  static const titleLimit = 80;

  final Future<Database> Function() _openDatabase;
  final DateTime Function() _clock;

  static String validateTitle(String input) {
    final title = input.trim();
    if (title.isEmpty || title.runes.length > titleLimit) {
      throw const FormatException(
        'Enter a batch title with 1 to 80 characters.',
      );
    }
    return title;
  }

  Future<BatchSnapshot> start(
    String title,
    BatchMode mode, {
    bool Function()? access,
  }) async {
    final name = validateTitle(title);
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      _requireAccess(access);
      final id = await transaction.insert('batch_sessions', {
        'title': name,
        'duplicate_mode': mode.name,
        'started_at_ms': _clock().millisecondsSinceEpoch,
      });
      return _snapshot(transaction, await _session(transaction, id));
    });
  }

  Future<List<BatchSession>> sessions() async {
    final database = await _openDatabase();
    final rows = await database.query('batch_sessions', orderBy: 'id DESC');
    return rows.map(BatchSession._).toList(growable: false);
  }

  Future<void> deleteSession(int sessionId) async {
    final database = await _openDatabase();
    // SQLite removes the session and its events in this single statement.
    await database.delete(
      'batch_sessions',
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<List<BatchEvent>> events(int sessionId, {int? beforeId}) async {
    final database = await _openDatabase();
    final rows = await database.query(
      'batch_events',
      where: beforeId == null ? 'session_id = ?' : 'session_id = ? AND id < ?',
      whereArgs: [sessionId, if (beforeId != null) beforeId],
      limit: 50,
      orderBy: 'id DESC',
    );
    return rows.map(BatchEvent._).toList(growable: false);
  }

  Future<BatchSnapshot> read(int sessionId) async {
    final database = await _openDatabase();
    return database.transaction(
      (transaction) async =>
          _snapshot(transaction, await _session(transaction, sessionId)),
    );
  }

  Future<BatchWrite> accept({
    required int sessionId,
    required String eventKey,
    required Capture capture,
    required int capturedAtMs,
    bool Function()? access,
  }) async {
    if (eventKey.isEmpty ||
        capturedAtMs < 0 ||
        capture.raw.isEmpty ||
        capture.format.trim().isEmpty) {
      throw ArgumentError('Invalid batch event.');
    }
    final payload = parseCapture(capture);
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      final session = await _session(transaction, sessionId);
      Future<BatchWrite> finish(BatchDisposition result) async =>
          BatchWrite(result, await _snapshot(transaction, session));
      if (payload.isSensitive) return finish(BatchDisposition.sensitive);

      final earlier = await transaction.query(
        'batch_events',
        columns: ['session_id', 'format', 'raw'],
        where: 'event_key = ?',
        whereArgs: [eventKey],
        limit: 1,
      );
      if (earlier.isNotEmpty) {
        final event = earlier.single;
        if (event['session_id'] != sessionId ||
            event['format'] != payload.format ||
            event['raw'] != payload.raw) {
          throw StateError('The batch event ID is already in use.');
        }
        return finish(BatchDisposition.replayed);
      }

      if (session.closedAtMs != null || access?.call() == false) {
        return finish(BatchDisposition.unavailable);
      }
      if (session.mode == BatchMode.ignore) {
        final duplicates = await transaction.query(
          'batch_events',
          columns: ['id'],
          where: 'session_id = ? AND format = ? AND raw = ?',
          whereArgs: [sessionId, payload.format, payload.raw],
          limit: 1,
        );
        if (duplicates.isNotEmpty) return finish(BatchDisposition.duplicate);
      }
      if (access?.call() == false) return finish(BatchDisposition.unavailable);
      await transaction.insert('batch_events', {
        'event_key': eventKey,
        'session_id': sessionId,
        'format': payload.format,
        'raw': payload.raw,
        'scanned_at_ms': capturedAtMs,
      });
      return finish(BatchDisposition.accepted);
    });
  }

  Future<BatchSnapshot> rename(
    int sessionId,
    String title, {
    bool Function()? access,
  }) => _updateSession(sessionId, {'title': validateTitle(title)}, access);

  Future<BatchSnapshot> resume(int sessionId, {bool Function()? access}) =>
      _updateSession(sessionId, {'closed_at_ms': null}, access);

  Future<BatchSnapshot> stop(int sessionId, {bool Function()? access}) async {
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      final session = await _session(transaction, sessionId);
      _requireAccess(access);
      if (session.closedAtMs != null) return _snapshot(transaction, session);
      final now = _clock().millisecondsSinceEpoch;
      await transaction.update(
        'batch_sessions',
        {'closed_at_ms': now < session.startedAtMs ? session.startedAtMs : now},
        where: 'id = ?',
        whereArgs: [sessionId],
      );
      return _snapshot(transaction, await _session(transaction, sessionId));
    });
  }

  Future<BatchSnapshot> undoLast(
    int sessionId, {
    bool Function()? access,
  }) async {
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      final session = await _session(transaction, sessionId);
      final before = await _snapshot(transaction, session);
      final last = before.last;
      if (last == null || access?.call() == false) return before;
      await transaction.delete(
        'batch_events',
        where: 'session_id = ? AND id = ?',
        whereArgs: [sessionId, last.id],
      );
      return _snapshot(transaction, session);
    });
  }

  Future<BatchSnapshot> _updateSession(
    int id,
    Map<String, Object?> values,
    bool Function()? access,
  ) async {
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      _requireAccess(access);
      final changed = await transaction.update(
        'batch_sessions',
        values,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (changed != 1) throw StateError('Batch session is unavailable.');
      return _snapshot(transaction, await _session(transaction, id));
    });
  }

  static void _requireAccess(bool Function()? access) {
    if (access?.call() == false)
      throw StateError('Batch changes are unavailable.');
  }

  Future<BatchSession> _session(DatabaseExecutor executor, int id) async {
    final rows = await executor.query(
      'batch_sessions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Batch session is unavailable.');
    return BatchSession._(rows.single);
  }

  Future<BatchSnapshot> _snapshot(
    DatabaseExecutor executor,
    BatchSession session,
  ) async {
    final totals = await executor.rawQuery(
      '''
      SELECT COALESCE(SUM(quantity), 0) AS total, COUNT(*) AS unique_count
      FROM (
        SELECT COUNT(*) AS quantity FROM batch_events
        WHERE session_id = ? GROUP BY format, raw
      )
    ''',
      [session.id],
    );
    final recent = await executor.query(
      'batch_events',
      where: 'session_id = ?',
      whereArgs: [session.id],
      orderBy: 'id DESC',
      limit: 1,
    );
    return BatchSnapshot(
      session: session,
      total: totals.single['total'] as int,
      distinct: totals.single['unique_count'] as int,
      last: recent.isEmpty ? null : BatchEvent._(recent.first),
    );
  }
}
