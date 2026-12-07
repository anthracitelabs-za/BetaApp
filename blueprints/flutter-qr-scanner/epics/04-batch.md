# Epic 04 — Batches and interchange

> **Historical task record:** The commands and checkpoint scopes below describe the original implementation. For current checkout verification, use the root `AGENTS.md`, `docs/ci-cd.md` and `docs/blueprint-compatibility.md`. Do not recreate retired workflows, regenerate completed checkpoints or reset the current application to the historical baseline.

Users can count, undo, recover, import and export reliably.

| Field | Value |
|---|---|
| Epic | `04-batch` |
| Tasks | `E4-T1`, `E4-T2`, `E4-T3` |
| Depends on | 01-foundation, 02-capture, 03-results |
| Unlocks | 05-shipping |
| Parallel with | Shared interfaces constrain execution order |

## Stack

Flutter 3.50.2 and bundled Dart 3.14.2 use the committed `pubspec.lock`. Material UI handles shared widgets, Navigator handles navigation and local SQLite persists records. Run from the project root after applying the workspace. Use Android SDK 36 on the designated Android AVD and Xcode 26.5 from the macOS lane for iOS. Local purchase tests use injected fakes.

| Intent | Command |
|---|---|
| Restore locked dependencies | `flutter pub get --enforce-lockfile` |
| Analyze | `flutter analyze --fatal-infos --fatal-warnings` |
| Host test suite | `flutter test test` |
| Android emulator | `pwsh -NoProfile -File tool/start-emulator.ps1` |

## Directory subtree

```text
lib/batch/batch_controller.dart
lib/batch/batch_page.dart
lib/batch/batch_repository.dart
lib/exchange/exchange_page.dart
lib/exchange/scan_exchange.dart
lib/library/library_page.dart
lib/main.dart
lib/scanner/camera_page.dart
test/batch_capture_test.dart
test/batch_review_test.dart
test/scan_exchange_test.dart
```

## Data model touched here

Use `batch_sessions` and `batch_events` with the durable local schema. Rows use stable event keys and UTC millisecond times. Count mode allows multiple unique event IDs with the same format/raw pair. Ignore mode checks existing pair in the same transaction. Undo deletes the greatest row ID in the selected session, then recomputes total and distinct counts. Database reopen reconstructs the view. The Library keeps imports and exports associated with the explicit scope.

## Contracts

| Interface | Behavior |
|---|---|
| `BatchRepository` | `accept(sessionId,eventKey,format,raw,capturedAtMs)` decides duplicates transactionally and returns typed disposition. `undoLast(sessionId)` deletes one prior event and returns updated totals |
| `BatchController` | Holds selected session mode, current detection and last accepted key. Exposes Count again, Stop, Resume and undo after verifying access |
| `ScanExchange.preview(File, Mapping)` | Parses an entire bounded file and produces row-addressable typed validation data with no writes |
| `ScanExchange.commit(preview,access)` | Rechecks lease access then commits the validated file in one transaction, or leaves prior state unchanged |
| `ScanExchange.export(scope,format)` | Produces CSV or TXT through a bounded, private temporary path before an explicit share |

The camera plugin reports detections. It does not promise an empty-frame event when a code leaves view. Latch stable repeated callbacks for the same visible key. A distinct observed replacement rearms. The visible, accessible Count again action explicitly accepts one next identical item. Use the stable queue ID for retries. Give first-capture and intentional-repeat feedback once each. In Ignore mode the same pair stays unique regardless of callbacks. Use a required, bounded session title and keep an unfinished session resumable.

CSV has these canonical headers in order for both scopes: `format,raw,label,scanned_at_utc,quantity`. For history, quantity is 1. Batch aggregates duplicate counts and exports the latest timestamp for each pair. Emit UTF-8 with documented line endings and parse incoming UTF-8 with optional BOM and safe comma, semicolon and tab detection. Accept known aliases (raw/value/data/content, format/type/symbology) and offer manual column mapping for unfamiliar exports. Pure text begins in `raw` and never goes through numeric type coercion. The time input is optional and defaults to the local import time if unset. Normalize explicit timestamps to UTC. Validate quantity as a bounded positive integer when supplied. Process up to 10 MiB or 25,000 rows. Reject invalid mapping, unsupported line structure, Wi-Fi credential payloads and rows exceeding limits with row-specific errors. Review the whole file then preserve raw values in SQLite. For app-origin batch aggregates imported into the History destination, show and require explicit choice between expanding the accepted quantity into records or using one row per imported line. Enforce the row cap after expansion.

In spreadsheet CSV, prefix potentially executable cells with a literal apostrophe on export, including optional whitespace before =, +, - or @, or a starting tab/carriage return. Preserve the original in SQLite. Use reversible TXT escaping by escaping backslash first, then newline, carriage return and tab to the corresponding two-character escape. Each exported line represents one selected capture or aggregate with format, raw and quantity as tab-separated escaped fields. Use `file_selector` for open and `share_plus` with a private export file for share or Save to Files. Closing a share sheet does not delete durable user records. Delete the temporary file after handing off and prune stale copies on the next launch.

## Tasks

### `E4-T1` — Record continuous and deduplicated batch captures

**Task** `E4-T1` · **Depends on** `E1-T2`, `E2-T1`, `E3-T1` · **Priority** `p0`

**Do**

Use a named durable batch session with explicit Count or Ignore mode. Accept a stable detection once. For an observed replacement code, arm a new scan. For consecutive identical labels expose Count again with haptic feedback and an accessible action. The detection stream is not a signal that a barcode left the frame. Use one unique event ID for queued retries. Serialize writes and exclude secret-bearing rows.

**Files**

- `lib/batch/batch_repository.dart`
- `lib/batch/batch_controller.dart`
- `lib/scanner/camera_page.dart`
- `test/batch_capture_test.dart`

**Acceptance**

1. WHEN the same code stays in frame and Count again is then explicitly selected in Count mode THE SYSTEM SHALL persist one first capture and exactly one additional event after re-arming
2. WHEN Ignore mode sees a genuine repeat or an earlier write is retried with the same event ID THE SYSTEM SHALL keep one stored event and leave totals stable across reopen

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/batch_capture_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/batch/batch_repository.dart' 'lib/batch/batch_controller.dart' 'lib/scanner/camera_page.dart' 'test/batch_capture_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E4-T1 Record continuous and deduplicated batch captures' -- 'lib/batch/batch_repository.dart' 'lib/batch/batch_controller.dart' 'lib/scanner/camera_page.dart' 'test/batch_capture_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-11-batch-capture
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

### `E4-T2` — Review, recover and undo batch sessions

**Task** `E4-T2` · **Depends on** `E4-T1`, `E3-T4` · **Priority** `p0`

**Do**

Show running item and unique-code totals, the last capture and a review list. Implement undo in one transaction against the exact latest accepted event. Reopen an unfinished session after process death and allow rename, stop and explicit resume where entitlement allows. Preserve previous records for inspection and export when access lapses.

**Files**

- `lib/batch/batch_page.dart`
- `lib/main.dart`
- `test/batch_review_test.dart`

**Acceptance**

1. WHEN a user reopens a partially complete session after restart and undoes its last capture THE SYSTEM SHALL restore its totals and mode before undo, remove its exact last accepted event and recompute totals
2. WHEN undo is tapped on an empty or read-only expired session THE SYSTEM SHALL leave every row unchanged and communicate that undo is unavailable

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/batch_review_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/batch/batch_page.dart' 'lib/main.dart' 'test/batch_review_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E4-T2 Review, recover and undo batch sessions' -- 'lib/batch/batch_page.dart' 'lib/main.dart' 'test/batch_review_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-12-batch-review
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

### `E4-T3` — Import CSV and export CSV or TXT

**Task** `E4-T3` · **Depends on** `E4-T2`, `E3-T4` · **Priority** `p0`

**Do**

Use csv 8 with a string-preserving decoder. Accept UTF-8 with optional BOM, comma/semicolon/tab, quoted multiline data and import preview with header alias or manual mapping. Validate the full file before any transaction. Export valid rows from history or a batch via a temporary app-private file and native share. Protective CSV serialization escapes formula-like text without changing the stored raw value. TXT uses reversible control escaping.

**Files**

- `lib/exchange/scan_exchange.dart`
- `lib/exchange/exchange_page.dart`
- `lib/library/library_page.dart`
- `lib/batch/batch_page.dart`
- `test/scan_exchange_test.dart`

**Acceptance**

1. WHEN a CSV containing a BOM, quoted commas, embedded newlines and leading zeros is mapped and confirmed THE SYSTEM SHALL import all mapped valid values exactly in one transaction and export selected records as CSV or TXT
2. WHEN an import row is malformed or an exported text value could be interpreted as a spreadsheet formula THE SYSTEM SHALL identify the bad row and commit no import on error, and neutralize the formula on export while preserving the source value

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/scan_exchange_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/exchange/scan_exchange.dart' 'lib/exchange/exchange_page.dart' 'lib/library/library_page.dart' 'lib/batch/batch_page.dart' 'test/scan_exchange_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E4-T3 Import CSV and export CSV or TXT' -- 'lib/exchange/scan_exchange.dart' 'lib/exchange/exchange_page.dart' 'lib/library/library_page.dart' 'lib/batch/batch_page.dart' 'test/scan_exchange_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-13-scan-exchange
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


## Epic acceptance

Every task in this epic is marked done only after its stated behavior has passed the exact corresponding verify array and it has a scoped checkpoint tag. The combined commands are:

```powershell
flutter test test/batch_capture_test.dart
flutter test test/batch_review_test.dart
flutter test test/scan_exchange_test.dart
```

## Pitfalls

Do not derive quantities from frame count. Any export view may include values originating in third-party labels, so preserve raw in SQLite and apply CSV formula treatment to exported cells.

## Before moving on

- [ ] All tasks passed in order and the checkpoint tags exist.
- [ ] Prior gates remain valid. Any native gate ran on its designated lane.
- [ ] The produced interfaces in this epic are available to the dependent task files.

## Precedence

`tasks.json` governs graph, status and verify commands. This epic governs implementation detail. Acceptance wording matches the task array.
