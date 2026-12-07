# Epic 01 — Foundation

> **Historical task record:** The commands and checkpoint scopes below describe the original implementation. For current checkout verification, use the root `AGENTS.md`, `docs/ci-cd.md` and `docs/blueprint-compatibility.md`. Do not recreate retired workflows, regenerate completed checkpoints or reset the current application to the historical baseline.

The app boots on Android and SQLite persists offline records.

| Field | Value |
|---|---|
| Epic | `01-foundation` |
| Tasks | `E1-T1`, `E1-T2` |
| Depends on | Start here |
| Unlocks | 02-capture, 03-results, 04-batch |
| Parallel with | Shared interfaces constrain execution order |

## Stack

Flutter 3.50.2 with bundled Dart 3.14.2. Material UI 1.12.0 and the other Dart packages are already resolved by the bootstrap. The tracked `pubspec.lock` governs transitive versions. Bootstrap records the root ignore rules before committing the scaffold and early iOS workflow. Run all task commands from the project root. For local progress use `$architect-next .architect/flutter-qr-scanner`.

| Task | Command |
|---|---|
| Restore the lockfile | `flutter pub get --enforce-lockfile` |
| Analyze | `flutter analyze --fatal-infos --fatal-warnings` |
| Host tests | `flutter test test` |
| Start dedicated Android emulator | `pwsh -NoProfile -File tool/start-emulator.ps1` |

## Directory subtree

```text
lib/main.dart
lib/data/scanner_database.dart
test/app_shell_test.dart
test/scanner_database_test.dart
```

## Data model touched here

The literal Step 2 DDL defines local history, created codes, named batch sessions, captured events, user settings and durable share receipts. Enable foreign keys on every connection. Treat scanner raw values as text, and keep SQL writes transactional. The current file has version 1. Opening a newer file fails safely.

## Contracts

| Produced | Signature / behavior |
|---|---|
| `lib/main.dart` | `main()` launches `ScannerApp(fixtureMode: bool)` |
| `lib/data/scanner_database.dart` | `Future<Database> openScannerDatabase(DatabaseFactory factory, String path)` |
| `scannerSchemaVersion` | Integer 1. SQLite migrator sets it during initial creation |
| Android app ID | `dev.scanner.qrscanner` and `dev.scanner.qrscanner/.MainActivity` |

## Conventions that bite in this area

Keep package imports under `package:qrscanner/`. The actual APK is installed and launched by the emitted helper. The adb AVD check keeps test writes inside the designated emulator. Test with a real SQLite file and inject the host FFI factory. Production uses the same schema with the platform sqflite factory.

## Tasks

### `E1-T1` — Start the app and launch its Android artifact

**Task** `E1-T1` · **Depends on** Start here · **Priority** `p0`

**Do**

Replace the template counter with the exact app shell and test printed in this epic. Use the emitted Android boot helper to install the actual debug APK, start MainActivity, and wait for the Scanner label on the designated emulator. Preserve the labeled camera entry when later gates add new features.

**Files**

- `lib/main.dart`
- `test/app_shell_test.dart`

**Acceptance**

1. WHEN the debug APK launches on the designated emulator THE SYSTEM SHALL render the Scanner route and expose its Scanner label
2. WHEN the shell is rebuilt at a narrow width and enlarged text scale before a scanner adapter exists THE SYSTEM SHALL retain the Scanner label with no Flutter layout exception

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/app_shell_test.dart
flutter build apk --debug --dart-define=QRSCANNER_TEST_MODE=true
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidBoot
```

**Checkpoint**

```powershell
git add -- 'lib/main.dart' 'test/app_shell_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T1 Start the app and launch its Android artifact' -- 'lib/main.dart' 'test/app_shell_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-01-app-shell
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

**Literal implementation**

**`lib/main.dart`**

```dart
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const fixtureMode = kDebugMode && bool.fromEnvironment('QRSCANNER_TEST_MODE');
  runApp(const ScannerApp(fixtureMode: fixtureMode));
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key, this.fixtureMode = false});

  final bool fixtureMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter QR Scanner',
      home: Scaffold(
        appBar: AppBar(title: const Text('Scanner')),
        body: const SafeArea(child: Center(child: Text('Camera preview'))),
      ),
    );
  }
}
```

**`test/app_shell_test.dart`**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/main.dart';

void main() {
  testWidgets('builds the Scanner route at normal size', (tester) async {
    await tester.pumpWidget(const ScannerApp(fixtureMode: true));
    expect(find.text('Scanner'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps Scanner visible at narrow and enlarged size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const ScannerApp(fixtureMode: true));

    expect(find.text('Scanner'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
```


---

### `E1-T2` — Build the transactional SQLite storage

**Task** `E1-T2` · **Depends on** `E1-T1` · **Priority** `p0`

**Do**

Implement the exact open/migrate code and schema printed in this epic. Run the same code through SQLite FFI on a real temporary file and through sqflite on the mobile app. Preserve raw text and leading zeros, guard enumerated values, enforce foreign keys on every connection, and keep schema writes transactional.

**Files**

- `lib/data/scanner_database.dart`
- `test/scanner_database_test.dart`

**Acceptance**

1. WHEN a fresh file is opened, written, closed and reopened THE SYSTEM SHALL retain the exact scan raw value and its favorite flag with the declared schema version
2. WHEN a batch with events is deleted or an event tries to reference a missing batch THE SYSTEM SHALL cascade the valid delete and reject the orphan insert with a foreign-key constraint error

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/scanner_database_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/data/scanner_database.dart' 'test/scanner_database_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T2 Build the transactional SQLite storage' -- 'lib/data/scanner_database.dart' 'test/scanner_database_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-02-sqlite-storage
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

**Literal implementation**

**`lib/data/scanner_database.dart`**

```dart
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
```

**`test/scanner_database_test.dart`**

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late String databasePath;
  Database? openedDatabase;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-db-');
    databasePath = path.join(directory.path, 'scanner.sqlite');
  });

  tearDown(() async {
    await openedDatabase?.close();
    openedDatabase = null;
    await directory.delete(recursive: true);
  });

  test('reopens exact raw values and favorite flags under schema v1', () async {
    final db = await openScannerDatabase(databaseFactoryFfi, databasePath);
    openedDatabase = db;
    await db.insert('history', {
      'format': 'ean_8',
      'kind': 'product',
      'raw': '00012345',
      'source': 'camera',
      'scanned_at_ms': 1000,
      'favorite': 1,
    });
    await db.close();
    openedDatabase = null;

    final reopened = await openScannerDatabase(
      databaseFactoryFfi,
      databasePath,
    );
    openedDatabase = reopened;
    expect(await reopened.getVersion(), scannerSchemaVersion);
    final row = (await reopened.query('history')).single;
    expect(row['raw'], '00012345');
    expect(row['favorite'], 1);
  });

  test('cascades valid batch deletes and rejects orphan events', () async {
    final db = await openScannerDatabase(databaseFactoryFfi, databasePath);
    openedDatabase = db;
    final session = await db.insert('batch_sessions', {
      'title': 'Fixture count',
      'duplicate_mode': 'count',
      'started_at_ms': 1000,
    });
    final event = <String, Object>{
      'session_id': session,
      'event_key': 'fixture-event-1',
      'format': 'qr',
      'raw': 'test',
      'scanned_at_ms': 1000,
    };
    await db.insert('batch_events', event);
    await db.delete('batch_sessions', where: 'id = ?', whereArgs: [session]);
    expect(await db.query('batch_events'), isEmpty);
    await expectLater(
      db.insert('batch_events', {...event, 'event_key': 'fixture-orphan'}),
      throwsA(
        isA<DatabaseException>().having(
          (error) => error.toString().toLowerCase(),
          'constraint message',
          contains('foreign key'),
        ),
      ),
    );
    expect(await db.query('batch_events'), isEmpty);
  });
}
```


## Epic acceptance

- WHEN the Android emulator launches the early APK THE SYSTEM SHALL expose the Scanner view and its accessibility label.
- WHEN a closed synthetic database is reopened, or a test attempts to write orphaned data THE SYSTEM SHALL retain intended saved values and reject orphaned events.

```powershell
flutter test test/app_shell_test.dart
flutter test test/scanner_database_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidBoot
```

## Pitfalls

Memory-only mocks cannot verify database reopening or foreign key behavior. The Flutter widget harness and Android smoke check each verify a different surface. The AVD must be running before the Android command.

## Before moving on

- [ ] Both task verify arrays passed in order and each checkpoint tag exists.
- [ ] The pinned manifest and lockfile are tracked. No signing vars are needed.
- [ ] The actual package launches on the isolated AVD.

## Precedence

`tasks.json` governs task dependencies, status and verify commands. This epic gives build implementation details. Acceptance wording stays identical across both.
