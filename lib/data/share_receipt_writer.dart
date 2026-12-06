import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:sqflite/sqflite.dart';

/// Persist an explicitly saved iOS envelope before native acknowledgement.
/// The caller supplies receipt time; the native preview does not call this.
Future<bool> recordIosShareReceipt(
  Database database,
  IosSharedResult result, {
  required int recordedAtMs,
}) async {
  if (recordedAtMs < 0 || result.eventKey.isEmpty || result.captures.isEmpty) {
    throw ArgumentError('Invalid share receipt.');
  }
  final payloads = result.captures.map(parseCapture).toList();
  if (payloads.any((payload) => payload.isSensitive)) {
    throw ArgumentError('Sensitive share receipt.');
  }

  return database.transaction((transaction) async {
    final existing = await transaction.query(
      'share_receipts',
      columns: ['envelope_key'],
      where: 'envelope_key = ?',
      whereArgs: [result.eventKey],
      limit: 1,
    );
    if (existing.isNotEmpty) return false;

    for (var index = 0; index < payloads.length; index++) {
      final payload = payloads[index];
      final originKey = 'ios-share:${result.eventKey}:$index';
      final previous = await transaction.query(
        'history',
        columns: ['raw', 'format', 'kind', 'source'],
        where: 'origin_key = ?',
        whereArgs: [originKey],
        limit: 1,
      );
      if (previous.isNotEmpty) {
        final row = previous.single;
        if (row['raw'] != payload.raw ||
            row['format'] != payload.format ||
            row['kind'] != payload.kind.name ||
            row['source'] != 'share') {
          throw StateError('Conflicting share receipt.');
        }
        continue;
      }
      await transaction.insert('history', {
        'origin_key': originKey,
        'format': payload.format,
        'kind': payload.kind.name,
        'raw': payload.raw,
        'source': 'share',
        'scanned_at_ms': recordedAtMs,
      });
    }
    await transaction.insert('share_receipts', {
      'envelope_key': result.eventKey,
      'recorded_at_ms': recordedAtMs,
    });
    return true;
  });
}
