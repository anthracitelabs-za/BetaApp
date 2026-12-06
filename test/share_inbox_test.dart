import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late Directory directory;
  late List<String> acknowledgements;
  late List<List<Capture>> results;
  late List<ShareImportFailure> failures;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-share-test-');
    acknowledgements = [];
    results = [];
    failures = [];
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(androidShareChannel, null);
    await directory.delete(recursive: true);
  });

  ShareInbox inbox(GalleryDecode decode) => ShareInbox(
    decodeImage: decode,
    onCaptures: results.add,
    onFailure: failures.add,
  );

  Future<File> staged(String name) =>
      File(path.join(directory.path, name)).writeAsBytes([1, 2, 3]);

  test('drains cold and warm shares once even when a ticket repeats', () async {
    final first = await staged('cold.img');
    final second = await staged('warm.img');
    const cold = 'cold-key';
    const warm = 'warm-key';
    final coldTicket = {'eventKey': cold, 'path': first.path};
    final warmTicket = {'eventKey': warm, 'path': second.path};
    var read = 0;
    final decoded = <String>[];

    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedImages') {
        return read++ == 0
            ? [coldTicket]
            : [coldTicket, warmTicket, warmTicket];
      }
      expect(call.method, 'acknowledgeShare');
      final key = call.arguments['eventKey'] as String;
      acknowledgements.add(key);
      await (key == cold ? first : second).delete();
      return true;
    });

    final reader = inbox((image) async {
      expect(await image.exists(), isTrue);
      decoded.add(image.path);
      return [Capture(raw: path.basename(image.path), format: 'qrCode')];
    });

    await Future.wait([reader.drain(), reader.drain()]);

    expect(decoded, [first.path, second.path]);
    expect(results.map((result) => result.single.raw), [
      'cold.img',
      'warm.img',
    ]);
    expect(acknowledgements, [cold, warm]);
    expect(failures, isEmpty);
    expect(await directory.list().toList(), isEmpty);
  });

  test('surfaces typed import errors and clears rejected staging', () async {
    final oversized = await staged('oversized.img');
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedImages') {
        return [
          {'eventKey': 'external', 'path': 'file:///shared/unsafe.png'},
          {'eventKey': 'expired', 'error': 'expiredAccess'},
          {'eventKey': 'oversized-source', 'error': 'imageTooLarge'},
          {'eventKey': 'oversized-copy', 'path': oversized.path},
        ];
      }

      expect(call.method, 'acknowledgeShare');
      final key = call.arguments['eventKey'] as String;
      acknowledgements.add(key);
      if (key == 'oversized-copy') await oversized.delete();
      return true;
    });

    final reader = inbox((image) async {
      expect(image.path, oversized.path);
      throw GalleryFailure.imageTooLarge;
    });

    await reader.drain();
    await reader.drain();

    expect(failures, [
      ShareImportFailure.unsupportedScheme,
      ShareImportFailure.expiredAccess,
      ShareImportFailure.imageTooLarge,
      ShareImportFailure.imageTooLarge,
    ]);
    expect(results, isEmpty);
    expect(acknowledgements, [
      'external',
      'expired',
      'oversized-source',
      'oversized-copy',
    ]);
    expect(await directory.list().toList(), isEmpty);
  });

  test('retries a failed acknowledgement without decoding again', () async {
    final image = await staged('image.img');
    var decodes = 0;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedImages') {
        return [
          {'eventKey': 'retry-key', 'path': image.path},
        ];
      }

      expect(call.method, 'acknowledgeShare');
      acknowledgements.add(call.arguments['eventKey'] as String);
      if (acknowledgements.length == 1) {
        throw PlatformException(code: 'cleanupFailed');
      }
      await image.delete();
      return true;
    });

    final reader = inbox((_) async {
      decodes++;
      return const [Capture(raw: 'original', format: 'qrCode')];
    });

    await expectLater(reader.drain(), throwsA(isA<PlatformException>()));
    await reader.drain();

    expect(decodes, 1);
    expect(results.single.single.raw, 'original');
    expect(acknowledgements, ['retry-key', 'retry-key']);
    expect(failures, isEmpty);
    expect(await directory.list().toList(), isEmpty);
  });

  test('retains a share while image analysis is unavailable', () async {
    final image = await staged('busy.img');
    var busy = true;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedImages') {
        return [
          {'eventKey': 'busy-key', 'path': image.path},
        ];
      }
      expect(call.method, 'acknowledgeShare');
      acknowledgements.add(call.arguments['eventKey'] as String);
      await image.delete();
      return true;
    });
    final reader = inbox((_) async {
      if (busy) throw GalleryFailure.analysisUnavailable;
      return const [Capture(raw: 'recovered', format: 'qrCode')];
    });

    await reader.drain();
    expect(acknowledgements, isEmpty);
    expect(results, isEmpty);
    expect(failures, [ShareImportFailure.analysisUnavailable]);
    expect(await image.exists(), isTrue);

    busy = false;
    await reader.drain();
    expect(acknowledgements, ['busy-key']);
    expect(results.single.single.raw, 'recovered');
    expect(await image.exists(), isFalse);
  });

  test('iOS reader continues after an invalid ticket', () async {
    var invalid = 0;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      expect(call.method, 'takeSharedResults');
      return [
        {
          'eventKey': 'invalid',
          'captures': [
            {
              'raw': 'invalid geometry',
              'format': 'qrCode',
              'left': 0.9,
              'top': 0.1,
              'right': 0.2,
              'bottom': 0.4,
            },
          ],
        },
        {
          'eventKey': 'sensitive',
          'captures': [
            {
              'raw': '\u2060wifi:T:WPA;S:Example;P:fixture;;',
              'format': 'qrCode',
              'left': 0.1,
              'top': 0.2,
              'right': 0.3,
              'bottom': 0.4,
            },
          ],
        },
        {
          'eventKey': 'valid',
          'captures': [
            {
              'raw': 'valid result',
              'format': 'qrCode',
              'left': 0.1,
              'top': 0.2,
              'right': 0.3,
              'bottom': 0.4,
            },
          ],
        },
      ];
    });
    final received = await IosShareInbox.readPending(
      onInvalid: () => invalid++,
    );
    expect(invalid, 2);
    expect(received, hasLength(1));
    expect(received.single.eventKey, 'valid');
    expect(received.single.captures.single.left, 0.1);
    expect(received.single.captures.single.bottom, 0.4);
  });

  test('iOS retries acknowledgement without duplicate receipts', () async {
    final receipts = <String>{};
    var attempts = 0;
    var failureCount = 0;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedResults') {
        return [
          {
            'eventKey': 'retry',
            'captures': [
              {
                'raw': 'example',
                'format': 'qrCode',
                'left': 0.0,
                'top': 0.0,
                'right': 1.0,
                'bottom': 1.0,
              },
            ],
          },
        ];
      }
      expect(call.method, 'acknowledgeShare');
      expect(receipts.contains('retry'), isTrue);
      attempts++;
      if (attempts == 1) {
        throw PlatformException(code: 'cleanupFailed');
      }
      return true;
    });
    final reader = IosShareInbox(
      recordReceipt: (result) async {
        receipts.add(result.eventKey);
      },
      onFailure: () => failureCount++,
    );
    await reader.drain();
    await reader.drain();
    expect(receipts, {'retry'});
    expect(attempts, 2);
    expect(failureCount, 1);
  });
}
