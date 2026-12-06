import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/data/share_receipt_writer.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:sqflite/sqflite.dart';

enum ScannerAppearance { system, light, dark }

enum ScannerAccent { teal, blue }

enum HistorySource { camera, gallery, share, csv }

class LibraryPreferences {
  const LibraryPreferences({
    this.historyEnabled = false,
    this.appearance = ScannerAppearance.system,
    this.accent = ScannerAccent.teal,
  });

  final bool historyEnabled;
  final ScannerAppearance appearance;
  final ScannerAccent accent;
}

class HistoryRecord {
  HistoryRecord._(Map<String, Object?> row)
    : id = row['id'] as int,
      raw = row['raw'] as String,
      format = row['format'] as String,
      label = row['label'] as String,
      source = HistorySource.values.byName(row['source'] as String),
      scannedAtMs = row['scanned_at_ms'] as int,
      favorite = row['favorite'] == 1;

  final int id;
  final String raw;
  final String format;
  final String label;
  final HistorySource source;
  final int scannedAtMs;
  final bool favorite;

  Capture get capture => Capture(raw: raw, format: format);
}

class CreatedCode {
  CreatedCode._(Map<String, Object?> row)
    : id = row['id'] as int,
      raw = row['raw'] as String,
      kind = row['kind'] as String,
      label = row['label'] as String,
      foregroundArgb = row['foreground_argb'] as int,
      backgroundArgb = row['background_argb'] as int,
      createdAtMs = row['created_at_ms'] as int;

  final int id;
  final String raw;
  final String kind;
  final String label;
  final int foregroundArgb;
  final int backgroundArgb;
  final int createdAtMs;
}

class LibraryRepository {
  LibraryRepository({
    Future<Database> Function()? openDatabase,
    DateTime Function()? clock,
  }) : _openDatabase = openDatabase ?? openProductionScannerDatabase,
       _clock = clock ?? DateTime.now;

  static const pageSize = 50;
  static const _historyEnabled = 'history_enabled';
  static const _appearance = 'theme_mode';
  static const _accent = 'accent';

  final Future<Database> Function() _openDatabase;
  final DateTime Function() _clock;

  Future<LibraryPreferences> readPreferences() async {
    final database = await _openDatabase();
    final rows = await database.query(
      'settings',
      where: 'key IN (?, ?, ?)',
      whereArgs: [_historyEnabled, _appearance, _accent],
    );
    final values = {for (final row in rows) row['key']: row['value']};
    return LibraryPreferences(
      historyEnabled: values[_historyEnabled] == 'true',
      appearance:
          ScannerAppearance.values.asNameMap()[values[_appearance]] ??
          ScannerAppearance.system,
      accent:
          ScannerAccent.values.asNameMap()[values[_accent]] ??
          ScannerAccent.teal,
    );
  }

  Future<void> setHistoryEnabled(bool enabled) =>
      _setPreference(_historyEnabled, enabled.toString());

  Future<void> setAppearance(ScannerAppearance appearance) =>
      _setPreference(_appearance, appearance.name);

  Future<void> setAccent(ScannerAccent accent) =>
      _setPreference(_accent, accent.name);

  Future<void> _setPreference(String key, String value) async {
    final database = await _openDatabase();
    await database.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int?> recordCamera(Capture capture) async {
    final payload = parseCapture(capture);
    if (payload.isSensitive || capture.raw.isEmpty) return null;
    final timestamp = _clock().millisecondsSinceEpoch;
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      final rows = await transaction.query(
        'settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [_historyEnabled],
      );
      if (rows.isEmpty || rows.single['value'] != 'true') return null;
      return _insert(transaction, payload, HistorySource.camera, timestamp);
    });
  }

  Future<bool> recordIosEnvelope(IosSharedResult result) async {
    final database = await _openDatabase();
    return recordIosShareReceipt(
      database,
      result,
      recordedAtMs: _clock().millisecondsSinceEpoch,
    );
  }

  Future<int?> saveExplicit(
    Capture capture, {
    required HistorySource source,
    String? originKey,
  }) async {
    final payload = parseCapture(capture);
    if (payload.isSensitive || capture.raw.isEmpty) return null;
    final timestamp = _clock().millisecondsSinceEpoch;
    final database = await _openDatabase();
    if (originKey == null) return _insert(database, payload, source, timestamp);
    return database.transaction((transaction) async {
      final existing = await transaction.query(
        'history',
        columns: ['id'],
        where: 'origin_key = ?',
        whereArgs: [originKey],
        limit: 1,
      );
      if (existing.isNotEmpty) return existing.single['id'] as int;
      return _insert(
        transaction,
        payload,
        source,
        timestamp,
        originKey: originKey,
      );
    });
  }

  Future<int> _insert(
    DatabaseExecutor executor,
    ParsedPayload payload,
    HistorySource source,
    int timestamp, {
    String? originKey,
  }) => executor.insert('history', {
    'format': payload.format,
    'kind': payload.kind.name,
    'raw': payload.raw,
    'source': source.name,
    'scanned_at_ms': timestamp,
    if (originKey != null) 'origin_key': originKey,
  });

  Future<List<HistoryRecord>> search({
    String query = '',
    bool favoritesOnly = false,
    HistoryRecord? before,
  }) async {
    final database = await _openDatabase();
    final clauses = <String>[
      if (favoritesOnly) 'favorite = 1',
      if (before != null)
        '(scanned_at_ms < ? OR (scanned_at_ms = ? AND id < ?))',
    ];
    final arguments = <Object?>[
      if (before != null) ...[
        before.scannedAtMs,
        before.scannedAtMs,
        before.id,
      ],
    ];
    final terms = query.trim();
    if (terms.isNotEmpty) {
      final literal = terms
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      final match = '%$literal%';
      clauses.add(
        r"(raw LIKE ? ESCAPE '\' OR label LIKE ? ESCAPE '\' OR kind LIKE ? ESCAPE '\' OR format LIKE ? ESCAPE '\')",
      );
      arguments.addAll(List.filled(4, match));
    }
    final rows = await database.query(
      'history',
      where: clauses.isEmpty ? null : clauses.join(' AND '),
      whereArgs: arguments,
      orderBy: 'scanned_at_ms DESC, id DESC',
      limit: pageSize,
    );
    return rows.map(HistoryRecord._).toList(growable: false);
  }

  Future<void> setFavorite(int id, bool favorite) async {
    final database = await _openDatabase();
    await database.update(
      'history',
      {'favorite': favorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteHistory(int id) async {
    final database = await _openDatabase();
    await database.delete('history', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearHistory() async {
    final database = await _openDatabase();
    await database.delete('history');
  }

  Future<List<CreatedCode>> createdCodes({CreatedCode? before}) async {
    final database = await _openDatabase();
    final rows = await database.query(
      'created_codes',
      where: before == null
          ? null
          : '(created_at_ms < ? OR (created_at_ms = ? AND id < ?))',
      whereArgs: before == null
          ? null
          : [before.createdAtMs, before.createdAtMs, before.id],
      orderBy: 'created_at_ms DESC, id DESC',
      limit: pageSize,
    );
    return rows.map(CreatedCode._).toList(growable: false);
  }

  Future<void> deleteCreatedCode(int id) async {
    final database = await _openDatabase();
    await database.delete('created_codes', where: 'id = ?', whereArgs: [id]);
  }
}
