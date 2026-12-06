import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart' as scanner;
import 'package:path/path.dart' as path;
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAAAAABX3VL4AAAAEUlEQVR4AQEGAPn/AP//AP//C/sD/RhLuWEAAAAASUVORK5CYII=';
const _largeDimensions =
    'iVBORw0KGgoAAAANSUhEUgAAE4kAABOJCAAAAABcbWCMAAAAEUlEQVR4AQEGAPn/AP//AP//C/sD/RhLuWEAAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory sandbox;
  late Directory staging;
  late File original;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('gallery-test-');
    staging = await Directory(path.join(sandbox.path, 'staging')).create();
    original = File(path.join(sandbox.path, 'original'));
  });

  tearDown(() => sandbox.delete(recursive: true));

  GalleryDecoder decoder(
    Future<scanner.BarcodeCapture?> Function(String) reply,
  ) {
    return GalleryDecoder(
      analyzeImage: reply,
      temporaryDirectory: () async => staging,
    );
  }

  test(
    'keeps distinct detections in reading order and deletes the staged image',
    () async {
      await original.writeAsBytes(base64Decode(_png));
      const first = scanner.Barcode(
        rawValue: '00012345',
        format: scanner.BarcodeFormat.ean8,
        corners: [Offset(0, 0), Offset(0.5, 0.5)],
      );
      const second = scanner.Barcode(
        rawValue: 'second',
        format: scanner.BarcodeFormat.qrCode,
        corners: [Offset(1, 0), Offset(2, 1)],
      );
      final gallery = decoder((stagedPath) async {
        expect(stagedPath, endsWith('.png'));
        expect(path.isWithin(staging.path, stagedPath), isTrue);
        expect(await File(stagedPath).readAsBytes(), base64Decode(_png));
        return const scanner.BarcodeCapture(barcodes: [second, first, first]);
      });

      final captures = await gallery.decode(original);

      expect(captures.map((capture) => capture.raw), ['00012345', 'second']);
      expect(captures.first.format, 'ean8');
      expect(captures.last.left, 0.5);
      expect(captures.last.right, 1);
      expect(await staging.list().toList(), isEmpty);
      expect(await original.exists(), isTrue);
    },
  );

  test(
    'rejects corrupt and oversized input before calling the analyzer',
    () async {
      final gallery = decoder((_) async {
        fail('Invalid images must not reach the barcode analyzer.');
      });

      await original.writeAsBytes([1, 2, 3]);
      await expectLater(
        gallery.decode(original),
        throwsA(GalleryFailure.unsupportedImage),
      );

      await original.writeAsBytes(base64Decode(_png).sublist(0, 21));
      await expectLater(
        gallery.decode(original),
        throwsA(GalleryFailure.decodeFailed),
      );

      await original.writeAsBytes(base64Decode(_largeDimensions));
      await expectLater(
        gallery.decode(original),
        throwsA(GalleryFailure.imageTooManyPixels),
      );

      final handle = await original.open(mode: FileMode.append);
      try {
        await handle.truncate(10 * 1024 * 1024 + 1);
      } finally {
        await handle.close();
      }
      await expectLater(
        gallery.decode(original),
        throwsA(GalleryFailure.imageTooLarge),
      );

      expect(await staging.list().toList(), isEmpty);
      expect(await original.exists(), isTrue);
    },
  );

  test('cleans up the staged file when the native scanner fails', () async {
    await original.writeAsBytes(base64Decode(_png));
    final gallery = decoder((stagedPath) async {
      expect(await File(stagedPath).exists(), isTrue);
      throw scanner.MobileScannerBarcodeException('synthetic codec failure');
    });

    await expectLater(
      gallery.decode(original),
      throwsA(GalleryFailure.decodeFailed),
    );
    expect(await staging.list().toList(), isEmpty);
    expect(await original.exists(), isTrue);
  });

  test('prunes only abandoned gallery staging', () async {
    final now = DateTime.now();
    final stale = now.subtract(const Duration(hours: 25));
    Future<File> stagedFile(
      String folder,
      String name,
      DateTime modified,
    ) async {
      final directory = Directory(path.join(staging.path, folder));
      await directory.create();
      final file = File(path.join(directory.path, name));
      await file.writeAsBytes(base64Decode(_png));
      await file.setLastModified(modified);
      return file;
    }

    final abandoned = await stagedFile(
      'qrscanner-gallery-abandoned',
      'selected.png',
      stale,
    );
    final active = await stagedFile(
      'qrscanner-gallery-$pid-active',
      'selected.jpg',
      stale,
    );
    final recent = await stagedFile(
      'qrscanner-gallery-recent',
      'selected.heic',
      now,
    );
    final unrelated = await stagedFile('other-cache', 'selected.png', stale);
    final unknown = await stagedFile(
      'qrscanner-gallery-unknown',
      'other.png',
      stale,
    );
    final gallery = decoder((_) async => null);
    await gallery.pruneStaging(now: now);

    expect(await abandoned.exists(), isFalse);
    expect(await abandoned.parent.exists(), isFalse);
    for (final retained in [active, recent, unrelated, unknown]) {
      expect(await retained.exists(), isTrue);
    }
  });

  test('times out without deleting an active native image', () async {
    await original.writeAsBytes(base64Decode(_png));
    final started = Completer<String>();
    final reply = Completer<scanner.BarcodeCapture?>();
    var calls = 0;
    final gallery = GalleryDecoder(
      analyzeImage: (stagedPath) {
        if (calls++ == 0) {
          started.complete(stagedPath);
          return reply.future;
        }
        return Future.value(null);
      },
      temporaryDirectory: () async => staging,
      analysisTimeout: const Duration(seconds: 1),
    );
    final timedOut = expectLater(
      gallery.decode(original),
      throwsA(GalleryFailure.analysisUnavailable),
    );
    final staged = File(await started.future);
    await timedOut;
    expect(await staged.exists(), isTrue);
    expect(await original.exists(), isTrue);

    await expectLater(
      gallery.decode(original),
      throwsA(GalleryFailure.analysisUnavailable),
    );
    expect(calls, 1);
    reply.completeError(
      scanner.MobileScannerBarcodeException('late synthetic failure'),
    );

    // A late error must release staging and allow a later request to run.
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (true) {
      try {
        expect(await gallery.decode(original), isEmpty);
        break;
      } on GalleryFailure catch (failure) {
        expect(failure, GalleryFailure.analysisUnavailable);
        if (DateTime.now().isAfter(deadline)) {
          fail('The native analysis guard did not recover.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
    expect(calls, 2);
    expect(await staging.list().toList(), isEmpty);
    expect(await original.exists(), isTrue);
  });

  testWidgets(
    'lets users select image results and keeps them after a failed import',
    (tester) async {
      const captures = [
        Capture(raw: 'first value', format: 'qrCode'),
        Capture(raw: 'second value', format: 'ean8'),
      ];
      var imports = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CameraPage(
            capturePort: _IdleCamera(),
            pickImage: () async => GallerySelection(original),
            decodeImage: (_) async {
              if (imports++ == 0) return captures;
              throw GalleryFailure.decodeFailed;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Scan from image'));
      await tester.pumpAndSettle();
      expect(find.text('first value'), findsOneWidget);
      expect(find.text('second value'), findsOneWidget);

      await tester.tap(find.text('second value'));
      await tester.pumpAndSettle();
      expect(find.text('Scan result'), findsOneWidget);
      expect(find.text('Back to codes'), findsOneWidget);

      await tester.tap(find.byTooltip('Scan from image'));
      await tester.pumpAndSettle();
      expect(find.text('Could not read this image.'), findsOneWidget);
      expect(find.text('second value'), findsOneWidget);

      await tester.tap(find.text('Back to codes'));
      await tester.pumpAndSettle();
      expect(find.text('first value'), findsOneWidget);
      expect(find.text('second value'), findsOneWidget);
    },
  );
}

class _IdleCamera implements CapturePort {
  @override
  Stream<List<Capture>> get captures => const Stream.empty();

  @override
  bool get hasTorch => false;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setTorch(bool enabled) async {}

  @override
  Future<void> setZoom(double value) async {}

  @override
  Future<void> dispose() async {}
}
