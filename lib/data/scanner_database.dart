import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

const scannerSchemaVersion = 1;
const scannerSchema = <String>[
  '''CREATE TABLE history (
  id INTEGER PRIMARY KEY,
  origin_key TEXT UNIQUE,
  format TEXT NOT NULL,
  kind TEXT NOT NULL,
  raw TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL CHECK (source IN ('camera','gallery','share','csv')),
  scanned_at_ms INTEGER NOT NULL CHECK (scanned_at_ms >= 0),
  favorite INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0,1))
)''',
  '''CREATE TABLE created_codes (
  id INTEGER PRIMARY KEY,
  kind TEXT NOT NULL,
  raw TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT '',
  foreground_argb INTEGER NOT NULL,
  background_argb INTEGER NOT NULL,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0)
)''',
  '''CREATE TABLE batch_sessions (
  id INTEGER PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(trim(title)) > 0),
  duplicate_mode TEXT NOT NULL CHECK (duplicate_mode IN ('count','ignore')),
  started_at_ms INTEGER NOT NULL CHECK (started_at_ms >= 0),
  closed_at_ms INTEGER CHECK (closed_at_ms >= started_at_ms)
)''',
  '''CREATE TABLE batch_events (
  id INTEGER PRIMARY KEY,
  event_key TEXT NOT NULL UNIQUE,
  session_id INTEGER NOT NULL REFERENCES batch_sessions(id) ON DELETE CASCADE,
  format TEXT NOT NULL,
  raw TEXT NOT NULL,
  scanned_at_ms INTEGER NOT NULL CHECK (scanned_at_ms >= 0)
)''',
  '''CREATE INDEX history_recent ON history(scanned_at_ms DESC,id DESC)''',
  '''CREATE INDEX history_favorite_recent ON history(favorite,scanned_at_ms DESC,id DESC)''',
  '''CREATE INDEX batch_events_lookup ON batch_events(session_id,format,raw,id)''',
  '''CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)''',
  '''CREATE TABLE share_receipts (
  envelope_key TEXT PRIMARY KEY,
  recorded_at_ms INTEGER NOT NULL CHECK (recorded_at_ms >= 0)
)''',
];

const _storageChannel = MethodChannel('dev.scanner.qrscanner/storage');

Future<Database> openProductionScannerDatabase({
  DatabaseFactory? factory,
}) async {
  final directory = await _storageChannel.invokeMethod<String>(
    'databaseDirectory',
  );
  if (directory == null || directory.isEmpty || !path.isAbsolute(directory)) {
    throw PlatformException(code: 'privateStorageUnavailable');
  }
  return openScannerDatabase(
    factory ?? databaseFactory,
    path.join(directory, 'scanner.sqlite'),
  );
}

Future<Database> openScannerDatabase(DatabaseFactory factory, String path) {
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: scannerSchemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final statement in scannerSchema) {
          await db.execute(statement);
        }
      },
      onDowngrade: (db, oldVersion, newVersion) async {
        throw StateError('Cannot downgrade the scanner database.');
      },
    ),
  );
}
