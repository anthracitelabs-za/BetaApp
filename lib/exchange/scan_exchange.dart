import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:sqflite/sqflite.dart';

enum ExchangeFormat { csv, txt }

enum HistoryQuantity { expand, onePerRow }

class ExchangeScope {
  const ExchangeScope.history({this.recordId}) : batchId = null;
  const ExchangeScope.batch(int id) : batchId = id, recordId = null;

  final int? batchId;
  final int? recordId;
}

class ExchangeMapping {
  const ExchangeMapping({
    required this.raw,
    this.format,
    this.label,
    this.scannedAt,
    this.quantity,
  });

  final int raw;
  final int? format;
  final int? label;
  final int? scannedAt;
  final int? quantity;

  Iterable<int> get columns => [raw, ?format, ?label, ?scannedAt, ?quantity];
}

class ExchangeIssue implements Exception {
  const ExchangeIssue(this.row, this.message);

  final int? row;
  final String message;
}

class ExchangeDocument {
  ExchangeDocument._(List<List<String>> rows)
    : headings = List.unmodifiable(rows.first),
      _rows = List.unmodifiable(rows.skip(1).map(List<String>.unmodifiable));

  final List<String> headings;
  final List<List<String>> _rows;

  ExchangeMapping? get suggestedMapping {
    int? find(Set<String> names) {
      for (final (index, heading) in headings.indexed) {
        if (names.contains(heading.trim().toLowerCase())) return index;
      }
      return null;
    }

    final raw = find({'raw', 'value', 'data', 'content'});
    if (raw == null) return null;
    return ExchangeMapping(
      raw: raw,
      format: find({'format', 'type', 'symbology'}),
      label: find({'label', 'name'}),
      scannedAt: find({'scanned_at_utc', 'scanned_at', 'timestamp'}),
      quantity: find({'quantity', 'count', 'qty'}),
    );
  }
}

class ExchangeRecord {
  const ExchangeRecord._(
    this.row,
    this.payload,
    this.label,
    this.scannedAtMs,
    this.quantity,
  );

  final int row;
  final ParsedPayload payload;
  final String label;
  final int scannedAtMs;
  final int quantity;
  String get raw => payload.raw;
  String get format => payload.format;
}

class ExchangePreview {
  ExchangePreview._(
    String key,
    List<ExchangeRecord> records,
    List<ExchangeIssue> issues,
  ) : _key = key,
      records = List.unmodifiable(records),
      issues = List.unmodifiable(issues);

  final String _key;
  final List<ExchangeRecord> records;
  final List<ExchangeIssue> issues;
  bool get needsQuantityChoice => records.any((record) => record.quantity > 1);
}

class ScanExchange {
  ScanExchange({
    Future<Database> Function()? openDatabase,
    Future<Directory> Function()? temporaryDirectory,
    DateTime Function()? clock,
  }) : _openDatabase = openDatabase ?? openProductionScannerDatabase,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _clock = clock ?? DateTime.now;

  static const maxBytes = 10 * 1024 * 1024;
  static const maxRows = 25000;
  static const headings = [
    'format',
    'raw',
    'label',
    'scanned_at_utc',
    'quantity',
  ];
  static final _spreadsheetFormula = RegExp(r'^(?:[\t\r]|\s*[=+\-@])');
  static final _quantity = RegExp(r'^[0-9]+$');
  static final _pickerDirectory = RegExp(
    r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  );
  static final _timestamp = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[Tt ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,6})?)?(?:[Zz]|[+-](\d{2}):?(\d{2}))$',
  );

  final Future<Database> Function() _openDatabase;
  final Future<Directory> Function() _temporaryDirectory;
  final DateTime Function() _clock;

  Future<ExchangeDocument> readDocument(File file) async {
    if (await file.length() > maxBytes)
      throw const ExchangeIssue(null, 'Choose a CSV of 10 MiB or less.');
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in file.openRead(0, maxBytes + 1)) {
      if (buffer.length + chunk.length > maxBytes) {
        throw const ExchangeIssue(null, 'Choose a CSV of 10 MiB or less.');
      }
      buffer.add(chunk);
    }
    final String text;
    try {
      text = utf8.decode(buffer.takeBytes());
    } on FormatException {
      throw const ExchangeIssue(null, 'Choose a UTF-8 CSV.');
    }
    final delimiter = _detectDelimiter(text);
    _validateStructure(text, delimiter);
    final rows = Csv(
      fieldDelimiter: delimiter,
      autoDetect: false,
      skipEmptyLines: false,
    ).decode(text).map((row) => row.cast<String>()).toList(growable: false);
    if (rows.length < 2)
      throw const ExchangeIssue(
        null,
        'The CSV needs a header and at least one data row.',
      );
    return ExchangeDocument._(rows);
  }

  Future<void> releasePickedFile(File file) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final copy = await file.resolveSymbolicLinks();
      final cache = await (await _temporaryDirectory()).resolveSymbolicLinks();
      if (Platform.isAndroid) {
        final parts = path.split(path.relative(copy, from: cache));
        // The Android file selector puts each copy in a UUID cache directory.
        if (!path.isWithin(cache, copy) ||
            parts.length != 2 ||
            !_pickerDirectory.hasMatch(parts.first)) {
          return;
        }
      } else {
        final temp = await Directory.systemTemp.resolveSymbolicLinks();
        if (!path.isWithin(cache, copy) && !path.isWithin(temp, copy)) return;
      }
      await file.delete();
    } on FileSystemException {
      // The system may remove a temporary copy before this cleanup runs.
    }
  }

  Future<ExchangePreview> preview(File file, [ExchangeMapping? mapping]) async {
    final source = await readDocument(file);
    final resolved = mapping ?? source.suggestedMapping;
    if (resolved == null) {
      throw const ExchangeIssue(
        1,
        'Select the column containing the raw code.',
      );
    }
    return mapDocument(source, resolved);
  }

  ExchangePreview mapDocument(
    ExchangeDocument source,
    ExchangeMapping mapping,
  ) {
    final columns = mapping.columns.toList();
    if (columns.any((index) => index < 0 || index >= source.headings.length) ||
        columns.toSet().length != columns.length) {
      return ExchangePreview._(_id(), [], [
        const ExchangeIssue(
          1,
          'Map each field to a different column in the header.',
        ),
      ]);
    }
    final records = <ExchangeRecord>[];
    final issues = <ExchangeIssue>[];
    final time = _clock().millisecondsSinceEpoch;
    for (final (index, row) in source._rows.indexed) {
      final number = index + 2;
      if (row.length != source.headings.length) {
        issues.add(
          ExchangeIssue(
            number,
            'The number of columns differs from the header.',
          ),
        );
        continue;
      }
      String field(int? column) => column == null ? '' : row[column];
      final raw = field(mapping.raw);
      final givenFormat = field(mapping.format).trim();
      final label = field(mapping.label);
      final payload = parseCapture(
        Capture(raw: raw, format: givenFormat.isEmpty ? 'qrCode' : givenFormat),
      );
      final quantityText = field(mapping.quantity).trim();
      final quantity = quantityText.isEmpty
          ? 1
          : _quantity.hasMatch(quantityText)
          ? int.tryParse(quantityText)
          : null;
      final timestamp = field(mapping.scannedAt).trim();
      final scannedAt = timestamp.isEmpty ? time : _parseTimestamp(timestamp);
      if (raw.isEmpty) {
        issues.add(ExchangeIssue(number, 'The raw code is empty.'));
      } else if (payload.isSensitive) {
        issues.add(
          ExchangeIssue(number, 'Wi-Fi credential records cannot be imported.'),
        );
      } else if (quantity == null || quantity < 1 || quantity > maxRows) {
        issues.add(
          ExchangeIssue(
            number,
            'Quantity must be a whole number from 1 to 25,000.',
          ),
        );
      } else if (scannedAt == null || scannedAt < 0) {
        issues.add(
          ExchangeIssue(
            number,
            'Enter an ISO 8601 date and time with a time zone.',
          ),
        );
      } else {
        records.add(
          ExchangeRecord._(number, payload, label, scannedAt, quantity),
        );
      }
    }
    return ExchangePreview._(_id(), records, issues);
  }

  Future<int> commit(
    ExchangePreview preview,
    ExchangeScope destination, {
    required bool Function() access,
    HistoryQuantity? quantity,
  }) async {
    if (preview.issues.isNotEmpty) throw preview.issues.first;
    if (destination.recordId != null || preview.records.isEmpty) {
      throw const ExchangeIssue(null, 'Select a valid import destination.');
    }
    if (destination.batchId == null &&
        preview.needsQuantityChoice &&
        quantity == null) {
      throw const ExchangeIssue(
        null,
        'Choose how to import rows with a quantity greater than one.',
      );
    }
    final onePerRow =
        destination.batchId == null && quantity != HistoryQuantity.expand;
    final rowCount = preview.records.fold(
      0,
      (sum, row) => sum + (onePerRow ? 1 : row.quantity),
    );
    if (rowCount > maxRows)
      throw const ExchangeIssue(
        null,
        'The import exceeds 25,000 expanded rows.',
      );
    _checkAccess(access);
    final database = await _openDatabase();
    return database.transaction((transaction) async {
      _checkAccess(access);
      final batchId = destination.batchId;
      final prefix = 'csv:${preview._key}:${batchId ?? 'history'}:';
      Set<(String, String)>? existing;
      if (batchId != null) {
        final sessions = await transaction.query(
          'batch_sessions',
          columns: ['duplicate_mode', 'closed_at_ms'],
          where: 'id = ?',
          whereArgs: [batchId],
        );
        if (sessions.isEmpty || sessions.single['closed_at_ms'] != null) {
          throw const ExchangeIssue(
            null,
            'Resume the batch before importing captures.',
          );
        }
        if (sessions.single['duplicate_mode'] == 'ignore') {
          final rows = await transaction.rawQuery(
            'SELECT DISTINCT format, raw FROM batch_events WHERE session_id = ?',
            [batchId],
          );
          existing = {
            for (final row in rows)
              (row['format'] as String, row['raw'] as String),
          };
        }
      }

      final writes = transaction.batch();
      for (final row in preview.records) {
        if (existing != null && !existing.add((row.format, row.raw))) continue;
        final count = onePerRow || existing != null ? 1 : row.quantity;
        for (var index = 0; index < count; index++) {
          final key = '$prefix${row.row}:$index';
          if (batchId == null) {
            writes.insert('history', {
              'origin_key': key,
              'format': row.format,
              'kind': row.payload.kind.name,
              'raw': row.raw,
              'label': row.label,
              'source': 'csv',
              'scanned_at_ms': row.scannedAtMs,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
          } else {
            writes.insert('batch_events', {
              'event_key': key,
              'session_id': batchId,
              'format': row.format,
              'raw': row.raw,
              'scanned_at_ms': row.scannedAtMs,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      }
      _checkAccess(access);
      await writes.commit(noResult: true);
      _checkAccess(access);
      final table = batchId == null ? 'history' : 'batch_events';
      final key = batchId == null ? 'origin_key' : 'event_key';
      return Sqflite.firstIntValue(
            await transaction.rawQuery(
              'SELECT COUNT(*) FROM $table WHERE $key LIKE ?',
              ['$prefix%'],
            ),
          ) ??
          0;
    });
  }

  Future<File> export(ExchangeScope scope, ExchangeFormat format) async {
    final database = await _openDatabase();
    final batchId = scope.batchId;
    final List<Map<String, Object?>> records;
    if (batchId == null) {
      records = await database.query(
        'history',
        columns: ['format', 'raw', 'label', 'scanned_at_ms'],
        where: scope.recordId == null ? null : 'id = ?',
        whereArgs: scope.recordId == null ? null : [scope.recordId],
        orderBy: 'scanned_at_ms DESC, id DESC',
        limit: maxRows + 1,
      );
    } else {
      records = await database.rawQuery(
        '''
        SELECT format, raw, MAX(scanned_at_ms) AS scanned_at_ms, COUNT(*) AS quantity
        FROM batch_events WHERE session_id = ? GROUP BY format, raw
        ORDER BY scanned_at_ms DESC, MAX(id) DESC LIMIT ?
      ''',
        [batchId, maxRows + 1],
      );
    }
    if (records.length > maxRows)
      throw const ExchangeIssue(null, 'The export exceeds 25,000 rows.');

    await pruneExports();
    final directory = await _exportDirectory();
    await directory.create(recursive: true);
    final file = File(
      path.join(directory.path, 'qr-export-${_id()}.${format.name}'),
    );
    final output = await file.open(mode: FileMode.writeOnly);
    try {
      try {
        var size = 0;
        Future<void> writeLine(List<String> fields) async {
          final text = format == ExchangeFormat.csv
              ? '${csv.encode([fields.map(_safeCell).toList()])}\r\n'
              : '${fields.map(_escapeText).join('\t')}\n';
          final bytes = utf8.encode(text);
          size += bytes.length;
          if (size > maxBytes)
            throw const ExchangeIssue(null, 'The export exceeds 10 MiB.');
          await output.writeFrom(bytes);
        }

        if (format == ExchangeFormat.csv) await writeLine(headings);
        for (final record in records) {
          final raw = record['raw'] as String;
          final symbology = record['format'] as String;
          if (parseCapture(Capture(raw: raw, format: symbology)).isSensitive)
            continue;
          final quantity = (record['quantity'] as int? ?? 1).toString();
          await writeLine([
            symbology,
            raw,
            if (format == ExchangeFormat.csv) ...[
              record['label'] as String? ?? '',
              DateTime.fromMillisecondsSinceEpoch(
                record['scanned_at_ms'] as int,
                isUtc: true,
              ).toIso8601String(),
            ],
            quantity,
          ]);
        }
      } finally {
        await output.close();
      }
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
    return file;
  }

  Future<void> pruneExports() async {
    final directory = await _exportDirectory();
    if (!await directory.exists()) return;
    final oldest = _clock().subtract(const Duration(hours: 24));
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is File && path.basename(entry.path).startsWith('qr-export-')) {
        try {
          if ((await entry.lastModified()).isBefore(oldest))
            await entry.delete();
        } on FileSystemException {
          // Another export may finish and remove its file while pruning.
        }
      }
    }
  }

  Future<Directory> _exportDirectory() async => Directory(
    path.join((await _temporaryDirectory()).path, 'qrscanner-exports'),
  );

  static void _checkAccess(bool Function() access) {
    if (!access())
      throw const ExchangeIssue(
        null,
        'Import is unavailable without active access.',
      );
  }

  static String _id() {
    final random = Random.secure();
    return List.generate(
      4,
      (_) => random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    ).join();
  }

  static String _safeCell(String value) =>
      _spreadsheetFormula.hasMatch(value) ? "'$value" : value;
  static String _escapeText(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\t', r'\t');

  static int? _parseTimestamp(String text) {
    final match = _timestamp.firstMatch(text);
    if (match == null) return null;
    int part(int position) => int.parse(match[position] ?? '0');
    final civil = DateTime.utc(part(1), part(2), part(3));
    if (civil.year != part(1) ||
        civil.month != part(2) ||
        civil.day != part(3) ||
        part(4) > 23 ||
        part(5) > 59 ||
        part(6) > 59 ||
        part(7) > 23 ||
        part(8) > 59) {
      return null;
    }
    return DateTime.tryParse(text)?.millisecondsSinceEpoch;
  }

  static String _detectDelimiter(String text) {
    final counts = {',': 0, ';': 0, '\t': 0};
    var quoted = false;
    for (var index = 0; index < text.length; index++) {
      final character = text[index];
      if (character == '"') {
        quoted = !quoted;
      } else if (!quoted) {
        if (character == '\r' || character == '\n') break;
        if (counts.containsKey(character))
          counts[character] = counts[character]! + 1;
      }
    }
    final best = counts.values.reduce(max);
    if (best == 0) return ',';
    final matches = counts.entries.where((entry) => entry.value == best);
    if (matches.length != 1)
      throw const ExchangeIssue(1, 'The CSV separator is ambiguous.');
    return matches.single.key;
  }

  static void _validateStructure(String text, String delimiter) {
    if (text.startsWith('sep=')) {
      throw const ExchangeIssue(1, 'Use a column header as the first CSV row.');
    }
    var quoted = false;
    var closed = false;
    var empty = true;
    var row = 1;
    for (var index = 0; index < text.length; index++) {
      final character = text[index];
      if (quoted) {
        if (character != '"') continue;
        if (index + 1 < text.length && text[index + 1] == '"') {
          index++;
        } else {
          quoted = false;
          closed = true;
        }
        continue;
      }
      if (character == delimiter || character == '\r' || character == '\n') {
        if (character != delimiter) {
          if (character == '\r' &&
              index + 1 < text.length &&
              text[index + 1] == '\n')
            index++;
          row++;
          if (row > maxRows + 1 && index + 1 < text.length) {
            throw ExchangeIssue(row, 'The CSV exceeds 25,000 data rows.');
          }
        }
        closed = false;
        empty = true;
        continue;
      }
      if (closed || character == '"' && !empty) {
        throw ExchangeIssue(
          row,
          'A CSV field contains misplaced quotation marks.',
        );
      }
      if (character == '"') quoted = true;
      empty = false;
    }
    if (quoted) throw ExchangeIssue(row, 'A quoted CSV field is not closed.');
  }
}
