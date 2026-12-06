import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/shared_image_flow_view_model.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('test/shared-image-flow');
  const capture = Capture(raw: '00012345', format: 'qrCode');
  final androidTicket = {
    'eventKey': 'android-share',
    'path': File('shared.png').absolute.path,
  };
  Map<String, Object> iosEnvelope(String key, String raw, {String? extra}) => {
    'eventKey': key,
    'captures': [
      for (final code in [raw, if (extra != null) extra])
        {
          'raw': code,
          'format': capture.format,
          'left': 0.0,
          'top': 0.0,
          'right': 1.0,
          'bottom': 1.0,
        },
    ],
  };
  late bool allowed;
  late List<MethodCall> calls;
  late _FakeLibrary library;
  late List<ShareImportFailure> importFailures;
  late int saveFailures;

  setUp(() {
    allowed = true;
    calls = [];
    library = _FakeLibrary();
    importFailures = [];
    saveFailures = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'takeSharedImages' => [androidTicket],
        'takeSharedResults' => [
          if (!calls.any((call) => call.method == 'acknowledgeShare'))
            iosEnvelope('ios-share', capture.raw),
        ],
        'acknowledgeShare' => true,
        _ => throw StateError('Unexpected share method'),
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  SharedImageFlowViewModel create({
    TargetPlatform platform = TargetPlatform.android,
    LibraryRepository? receiptLibrary,
  }) => SharedImageFlowViewModel(
    platform: platform,
    decodeImage: (_) async => [capture],
    library: receiptLibrary ?? library,
    hasAccess: () => allowed,
    onImportFailure: importFailures.add,
    onSaveFailure: () => saveFailures++,
    channel: channel,
  );

  test('blocks native reads and drains on access restoration', () async {
    allowed = false;
    final model = create();
    addTearDown(model.dispose);
    await model.drain();
    expect(model.snapshot.allowed, isFalse);
    expect(model.snapshot.captures, isNull);
    expect(calls, isEmpty);

    final delivered = Completer<void>();
    model.addListener(() {
      if (model.snapshot.captures != null && !delivered.isCompleted) {
        delivered.complete();
      }
    });
    allowed = true;
    model.accessChanged();
    await delivered.future;
    await model.drain();

    expect(model.snapshot.allowed, isTrue);
    final snapshot = model.snapshot;
    expect(snapshot.captures, [capture]);
    expect(snapshot.captures!.clear, throwsUnsupportedError);
    expect(() => snapshot.saved.add(capture), throwsUnsupportedError);
    expect(() => snapshot.saving.add(capture), throwsUnsupportedError);
    expect(
      calls.where((call) => call.method == 'acknowledgeShare'),
      hasLength(1),
    );
    model.select(capture);
    expect(model.snapshot.selected, same(capture));
    model.clearSelection();
    expect(model.snapshot.selected, isNull);
    model.clearResults();
    expect(model.snapshot.captures, isNull);
    expect(snapshot.captures, [capture]);
  });

  test('pauses Android previews with later tickets still staged', () async {
    final pending = {
      for (var index = 0; index < 20; index++)
        'image-$index': androidTicket['path']!,
    };
    final acknowledgements = <String>[];
    final resumed = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takeSharedImages') {
        return [
          for (final entry in pending.entries)
            {'eventKey': entry.key, 'path': entry.value},
        ];
      }
      expect(call.method, 'acknowledgeShare');
      final key = call.arguments['eventKey'] as String;
      acknowledgements.add(key);
      final removed = pending.remove(key) != null;
      if (key == 'later-image' && removed) resumed.complete();
      return removed;
    });
    final model = create();
    addTearDown(model.dispose);
    await model.drain();
    expect(model.snapshot.captures, hasLength(20));
    expect(model.snapshot.previewFull, isTrue);
    expect(acknowledgements, hasLength(20));

    pending['later-image'] = androidTicket['path']!;
    await model.drain();
    expect(pending.keys, ['later-image']);
    expect(model.snapshot.captures, hasLength(20));

    model.clearResults();
    await resumed.future.timeout(const Duration(seconds: 5));
    expect(pending, isEmpty);
    expect(acknowledgements.where((key) => key == 'later-image'), hasLength(1));
    expect(model.snapshot.previewFull, isFalse);
    expect(model.snapshot.captures, [capture]);
  });

  test('pauses dense Android previews without splitting images', () async {
    final pending = {
      'dense-image': androidTicket['path']!,
      'later-image': androidTicket['path']!,
    };
    final acknowledged = <String>[];
    final resumed = Completer<void>();
    final raw = List.filled(4096, 'x').join();
    final dense = [
      for (var i = 0; i < 128; i++) Capture(raw: raw, format: 'qrCode'),
    ];
    var decodes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takeSharedImages') {
        return [
          for (final entry in pending.entries)
            {'eventKey': entry.key, 'path': entry.value},
        ];
      }
      expect(call.method, 'acknowledgeShare');
      final key = call.arguments['eventKey'] as String;
      acknowledged.add(key);
      final removed = pending.remove(key) != null;
      if (key == 'later-image' && removed) resumed.complete();
      return removed;
    });
    final model = SharedImageFlowViewModel(
      platform: TargetPlatform.android,
      decodeImage: (_) async => decodes++ == 0 ? dense : [capture],
      library: library,
      hasAccess: () => allowed,
      onImportFailure: importFailures.add,
      onSaveFailure: () => saveFailures++,
      channel: channel,
    );
    addTearDown(model.dispose);

    await model.drain();
    expect(model.snapshot.captures, dense);
    expect(model.snapshot.previewFull, isTrue);
    expect(acknowledged, ['dense-image']);
    expect(pending.keys, ['later-image']);
    await model.drain();
    expect(decodes, 1);

    model.clearResults();
    await resumed.future.timeout(const Duration(seconds: 5));
    expect(model.snapshot.captures, [capture]);
    expect(model.snapshot.previewFull, isFalse);
    expect(acknowledged, ['dense-image', 'later-image']);
    expect(pending, isEmpty);
  });

  test('keeps undelivered Android tickets staged after dispose', () async {
    final started = Completer<void>();
    final decoded = Completer<List<Capture>>();
    final acknowledgements = <String>[];
    final pending = {
      'android-share': androidTicket,
      'later-image': {...androidTicket, 'eventKey': 'later-image'},
    };
    var decodes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'takeSharedImages') {
        return pending.values.toList();
      }
      expect(call.method, 'acknowledgeShare');
      final key = call.arguments['eventKey'] as String;
      acknowledgements.add(key);
      return pending.remove(key) != null;
    });
    final model = SharedImageFlowViewModel(
      platform: TargetPlatform.android,
      decodeImage: (_) {
        decodes++;
        if (!started.isCompleted) started.complete();
        return decoded.future;
      },
      library: library,
      hasAccess: () => allowed,
      onImportFailure: importFailures.add,
      onSaveFailure: () => saveFailures++,
      channel: channel,
    );
    final draining = model.drain();
    await started.future;
    model.dispose();
    decoded.complete([capture]);
    await draining;

    expect(decodes, 1);
    expect(model.snapshot.captures, isNull);
    expect(acknowledgements, isEmpty);
    expect(pending.keys, ['android-share', 'later-image']);
    expect(importFailures, isEmpty);

    final replacement = create();
    addTearDown(replacement.dispose);
    await replacement.drain();
    expect(replacement.snapshot.captures, [capture, capture]);
    expect(acknowledgements, ['android-share', 'later-image']);
    expect(pending, isEmpty);
  });

  test(
    'pauses iOS acknowledgement when access changes during persistence',
    () async {
      final model = create(platform: TargetPlatform.iOS);
      addTearDown(model.dispose);

      final draining = model.drain();
      await library.receiptStarted.future;
      expect(calls.map((call) => call.method), ['takeSharedResults']);
      allowed = false;
      model.accessChanged();
      library.receipt.complete(true);
      await draining;

      expect(model.snapshot.captures, isNull);
      expect(model.snapshot.saved, isEmpty);
      expect(calls.map((call) => call.method), ['takeSharedResults']);
      allowed = true;
      model.accessChanged();
      await model.drain();
      expect(model.snapshot.captures, isNull);
      expect(
        calls.where((call) => call.method == 'acknowledgeShare'),
        hasLength(1),
      );
      expect(importFailures, isEmpty);
    },
  );

  test(
    'bounds saved iOS previews while preserving selection and receipts',
    () async {
      final receipts = _RecordingReceiptLibrary();
      final pending = {
        for (var index = 0; index < 20; index++)
          'ios-$index': iosEnvelope(
            'ios-$index',
            'code-$index',
            extra: index == 1 ? 'second-code-in-envelope' : null,
          ),
      };
      final acknowledgements = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'takeSharedResults') return pending.values.toList();
        expect(call.method, 'acknowledgeShare');
        final key = call.arguments['eventKey'] as String;
        expect(receipts.committed, contains(key));
        acknowledgements.add(key);
        return pending.remove(key) != null;
      });
      final model = create(
        platform: TargetPlatform.iOS,
        receiptLibrary: receipts,
      );
      addTearDown(model.dispose);
      await model.drain();
      expect(model.snapshot.olderResultsInLibrary, isFalse);
      expect(model.snapshot.captures, hasLength(21));
      final selected = model.snapshot.captures!.first;
      model.select(selected);

      pending['ios-20'] = iosEnvelope('ios-20', 'code-20');
      pending['ios-21'] = iosEnvelope('ios-21', 'code-21');
      await model.drain();
      expect(model.snapshot.selected, same(selected));
      expect(model.snapshot.captures!.map((capture) => capture.raw), [
        'code-0',
        for (var index = 3; index < 22; index++) 'code-$index',
      ]);
      expect(model.snapshot.saved, model.snapshot.captures!.toSet());
      expect(model.snapshot.olderResultsInLibrary, isTrue);
      expect(receipts.committed, hasLength(22));
      expect(acknowledgements, hasLength(22));
      expect(pending, isEmpty);

      model.clearResults();
      expect(model.snapshot.captures, isNull);
      expect(model.snapshot.saved, isEmpty);
      expect(model.snapshot.olderResultsInLibrary, isFalse);
    },
  );

  test('coalesces an in-flight save and publishes its completion', () async {
    final model = create();
    addTearDown(model.dispose);
    await model.drain();
    final saving = model.save(capture);
    final beforeCompletion = model.snapshot;
    await model.save(capture);
    expect(library.saves, 1);
    expect(beforeCompletion.saving, {capture});

    library.write.complete(1);
    await saving;
    expect(model.snapshot.saving, isEmpty);
    expect(model.snapshot.saved, {capture});
    expect(beforeCompletion.saved, isEmpty);
    expect(saveFailures, 0);
  });

  test('ignores save failures that complete after disposal', () async {
    final model = create();
    await model.drain();
    final saving = model.save(capture);
    final snapshot = model.snapshot;
    var notifications = 0;
    model.addListener(() => notifications++);
    model.dispose();

    library.write.completeError(StateError('write failed'));
    await saving;
    expect(model.snapshot, same(snapshot));
    expect(notifications, 0);
    expect(saveFailures, 0);
    expect(importFailures, isEmpty);
  });
}

class _RecordingReceiptLibrary extends LibraryRepository {
  final committed = <String>{};

  @override
  Future<bool> recordIosEnvelope(IosSharedResult result) async =>
      committed.add(result.eventKey);
}

class _FakeLibrary extends LibraryRepository {
  final receiptStarted = Completer<void>();
  final receipt = Completer<bool>();
  final write = Completer<int?>();
  int saves = 0;

  @override
  Future<bool> recordIosEnvelope(IosSharedResult result) {
    if (receiptStarted.isCompleted) return Future.value(false);
    receiptStarted.complete();
    return receipt.future;
  }

  @override
  Future<int?> saveExplicit(
    Capture capture, {
    required HistorySource source,
    String? originKey,
  }) {
    expect(source, HistorySource.share);
    saves++;
    return write.future;
  }
}
