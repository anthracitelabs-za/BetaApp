import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late Database database;
  late LibraryRepository library;
  const code = Capture(raw: '00012345', format: 'ean8');
  const wifi = Capture(
    raw: 'WIFI:S:Example;T:WPA;P:fixture;;',
    format: 'qrCode',
  );

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-library-');
    database = await openScannerDatabase(
      databaseFactoryFfi,
      path.join(directory.path, 'scanner.sqlite'),
    );
    library = LibraryRepository(openDatabase: () async => database);
  });
  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  test(
    'keeps exact searchable favorites and theme choices on reopening',
    () async {
      await library.setHistoryEnabled(true);
      await library.setAppearance(ScannerAppearance.dark);
      await library.setAccent(ScannerAccent.blue);
      final id = (await library.recordCamera(code))!;
      await library.setFavorite(id, true);

      final file = database.path;
      await database.close();
      database = await openScannerDatabase(databaseFactoryFfi, file);
      final reopened = LibraryRepository(openDatabase: () async => database);
      final matching = await reopened.search(
        query: '00012345',
        favoritesOnly: true,
      );
      expect(matching.single.raw, '00012345');
      expect(matching.single.favorite, isTrue);
      expect(matching.single.id, id);
      final preferences = await reopened.readPreferences();
      expect(preferences.historyEnabled, isTrue);
      expect(preferences.appearance, ScannerAppearance.dark);
      expect(preferences.accent, ScannerAccent.blue);
    },
  );

  test(
    'defaults history off and rejects Wi-Fi even for an explicit save',
    () async {
      expect((await library.readPreferences()).historyEnabled, isFalse);
      expect(await library.recordCamera(code), isNull);
      await library.setHistoryEnabled(true);
      expect(await library.recordCamera(wifi), isNull);
      expect(
        await library.saveExplicit(wifi, source: HistorySource.share),
        isNull,
      );
      expect(
        await library.recordCamera(
          const Capture(raw: '  wifi:invalid', format: 'qr'),
        ),
        isNull,
      );
      const padded = Capture(
        raw: '\u2060wifi:T:WPA;S:Example;P:fixture;;',
        format: 'qrCode',
      );
      expect(await library.recordCamera(padded), isNull);
      expect(
        await library.saveExplicit(padded, source: HistorySource.share),
        isNull,
      );
      expect(await library.search(), isEmpty);

      await library.setHistoryEnabled(false);
      expect(
        await library.saveExplicit(code, source: HistorySource.share),
        isNotNull,
      );
      expect((await library.search()).single.source, HistorySource.share);
    },
  );

  test(
    'binds search literals and pages stably through records at the same time',
    () async {
      const literal = Capture(raw: 'sample 100%_matched', format: 'qrCode');
      await library.saveExplicit(literal, source: HistorySource.share);
      for (var index = 0; index < 53; index++) {
        await library.saveExplicit(
          Capture(raw: 'sample 100abmatched $index', format: 'qrCode'),
          source: HistorySource.share,
        );
      }
      expect((await library.search(query: '%_')).single.raw, literal.raw);
      expect(await library.search(query: "' OR 1=1 --"), isEmpty);
      final page = await library.search();
      final next = await library.search(before: page.last);
      expect(page, hasLength(50));
      expect(next, hasLength(4));
      expect({
        ...page.map((row) => row.id),
        ...next.map((row) => row.id),
      }, hasLength(54));
      await library.deleteHistory(page.first.id);
      expect((await library.search()).first.id, isNot(page.first.id));
      await library.clearHistory();
      expect(await library.search(), isEmpty);
      expect((await library.readPreferences()).historyEnabled, isFalse);
    },
  );

  testWidgets(
    'asks before enabling history and applies appearance to the app',
    (tester) async {
      final repository = _PreferencesRepository();
      await tester.pumpWidget(
        ScannerApp(
          library: repository,
          cameraBuilder: (context) =>
              Scaffold(body: Text(Theme.of(context).brightness.name)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('History capture'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on history capture?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repository.preferences.historyEnabled, isFalse);

      await tester.tap(find.text('History capture'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(repository.preferences.historyEnabled, isTrue);

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();
      expect(repository.preferences.appearance, ScannerAppearance.dark);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('dark'), findsOneWidget);
    },
  );
}

class _PreferencesRepository extends LibraryRepository {
  LibraryPreferences preferences = const LibraryPreferences();

  @override
  Future<LibraryPreferences> readPreferences() async => preferences;

  @override
  Future<void> setHistoryEnabled(bool enabled) async {
    preferences = LibraryPreferences(
      historyEnabled: enabled,
      appearance: preferences.appearance,
    );
  }

  @override
  Future<void> setAppearance(ScannerAppearance appearance) async {
    preferences = LibraryPreferences(
      historyEnabled: preferences.historyEnabled,
      appearance: appearance,
    );
  }
}
