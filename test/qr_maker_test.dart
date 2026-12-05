import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/create/qr_maker.dart';
import 'package:qrscanner/create/qr_page.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';

void main() {
  const maker = QrMaker();

  test(
    'preserves raw text and rasterizes whole modules with a quiet zone',
    () async {
      final artifact = maker.build(
        const QrFormData(PayloadKind.text, {'text': '  Café  '}),
      );
      expect(artifact.raw, '  Café  ');
      expect(artifact.modules.first.first, isTrue);
      expect(() => artifact.modules.first.clear(), throwsUnsupportedError);

      final codec = await ui.instantiateImageCodec(await artifact.toPng());
      addTearDown(codec.dispose);
      final image = (await codec.getNextFrame()).image;
      addTearDown(image.dispose);
      expect((image.width, image.height), (1024, 1024));
      final pixels = (await image.toByteData())!;
      int intensity(int x, int y) => pixels.getUint8((y * image.width + x) * 4);

      final scale = 1024 ~/ (artifact.modules.length + 8);
      final start = (1024 - scale * artifact.modules.length) ~/ 2;
      expect(start, greaterThanOrEqualTo(4 * scale));
      expect(intensity(start - 1, start), 255);
      expect(intensity(start, start - 1), 255);
      for (var row = 0; row < artifact.modules.length; row++) {
        for (var column = 0; column < artifact.modules.length; column++) {
          expect(
            intensity(start + column * scale, start + row * scale),
            artifact.modules[row][column] ? 0 : 255,
          );
        }
      }
    },
  );

  test(
    'encodes structured payloads and excludes Wi-Fi from saved QR codes',
    () {
      const examples = <PayloadKind, Map<String, String>>{
        PayloadKind.web: {'url': 'https://example.invalid/a'},
        PayloadKind.phone: {'phone': '+27000000000'},
        PayloadKind.sms: {'phone': '+27000000000', 'body': 'Wait & see?'},
        PayloadKind.email: {
          'email': 'qr@example.invalid',
          'subject': 'Hello & bye',
        },
        PayloadKind.location: {'latitude': '-26.2', 'longitude': '28.04'},
        PayloadKind.wifi: {
          'ssid': 'Guest;Net',
          'security': 'WPA',
          'password': r'toy\;pass',
        },
        PayloadKind.contact: {'name': 'Example Person', 'phone': '01234'},
        PayloadKind.calendar: {
          'name': 'Meeting',
          'start': '2026-12-05 14:00',
          'end': '2026-12-05 15:00',
        },
      };
      for (final entry in examples.entries) {
        final artifact = maker.build(QrFormData(entry.key, entry.value));
        final parsed = parseCapture(
          Capture(raw: artifact.raw, format: 'qrCode'),
        );
        expect(parsed.kind, entry.key);
        expect(artifact.canSave, entry.key != PayloadKind.wifi);
        if (entry.key == PayloadKind.wifi) {
          final fields = (parsed.action! as UseFields).values;
          expect(fields['ssid'], 'Guest;Net');
          expect(fields['password'], r'toy\;pass');
        }
      }
      expect(
        maker
            .build(
              const QrFormData(PayloadKind.text, {'text': '  wifi:invalid'}),
            )
            .canSave,
        isFalse,
      );
    },
  );

  test('rejects invalid range, dates, low contrast and oversized content', () {
    for (final form in [
      const QrFormData(PayloadKind.location, {
        'latitude': '91',
        'longitude': '0',
      }),
      const QrFormData(PayloadKind.calendar, {
        'name': 'Test',
        'start': '2026-02-30 14:00',
        'end': '2026-03-01 15:00',
      }),
      const QrFormData(PayloadKind.text, {
        'text': 'hello',
      }, foreground: Color(0xff999999)),
      QrFormData(PayloadKind.text, {'text': 'é' * 1500}),
    ]) {
      expect(() => maker.build(form), throwsA(isA<QrValidationError>()));
    }
  });

  testWidgets('opens QR creation from the scanner', (tester) async {
    await tester.pumpWidget(
      ScannerApp(
        cameraBuilder: (_) => const Scaffold(body: Text('Test scanner')),
      ),
    );
    await tester.tap(find.byTooltip('Create QR code'));
    await tester.pumpAndSettle();
    expect(find.byType(QrPage), findsOneWidget);
  });

  testWidgets(
    'only taps read the clipboard and only valid previews can be shared or saved',
    (tester) async {
      var clipboardReads = 0;
      var saves = 0;
      var shares = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: QrPage(
            readClipboard: () async {
              clipboardReads++;
              return 'Example';
            },
            save: (_) async {
              saves++;
            },
            share: (_, _) async {
              shares++;
            },
          ),
        ),
      );
      await tester.tap(find.text('Generate QR code'));
      await tester.pump();
      expect(find.text('Enter text.'), findsOneWidget);
      expect(clipboardReads, 0);
      expect(saves, 0);
      expect(shares, 0);
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
      expect(clipboardReads, 1);
      await tester.tap(find.text('Generate QR code'));
      await tester.pumpAndSettle();
      final formScroll = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final share = find.text('Share PNG');
      await tester.scrollUntilVisible(share, 200, scrollable: formScroll);
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(shares, 1);
      await tester.tap(find.text('Save code'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      final text = find.widgetWithText(TextFormField, 'Text to encode');
      await tester.scrollUntilVisible(text, -200, scrollable: formScroll);
      await tester.enterText(text, 'Changed');
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(share, findsNothing);
    },
  );
}
