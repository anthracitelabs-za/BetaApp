import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';

ParsedPayload parse(String raw, {String format = 'qrCode'}) =>
    parseCapture(Capture(raw: raw, format: format));

void main() {
  test('preserves URL encoding and warns on the actual encoded host', () {
    const raw = 'https://example.invalid@xn--bcher-kva.invalid/a%2Fb?q=x%20y';
    final payload = parse(raw, format: 'VNBarcodeSymbologyQR');

    expect(payload.raw, raw);
    expect(payload.format, 'qrCode');
    expect(payload.kind, PayloadKind.web);
    expect(payload.display, 'xn--bcher-kva.invalid');
    expect(payload.localCues, [LinkCue.userInfo, LinkCue.punycode]);
    expect((payload.action as OpenLink).uri, Uri.parse(raw));
    expect(parse('http://192.0.2.1/').localCues, [
      LinkCue.unencrypted,
      LinkCue.ipAddress,
    ]);
    expect(parse('https://[2001:db8::1]/').localCues, [LinkCue.ipAddress]);
    expect(parse('https://bit.ly./abc').localCues, [LinkCue.shortened]);
    expect(parse('https://bit.ly.example.invalid/').localCues, isEmpty);
  });

  test('preserves exact text and suppresses unsafe or malformed actions', () {
    const samples = [
      '  javascript:alert(1)  ',
      'data:text/plain,example',
      'file:///tmp/example',
      'custom-app://example.invalid',
      'https:///missing-host',
      r'https://example.invalid\@other.invalid/',
      'https://example.invalid%40other.invalid/',
      'https://example.invalid/a%ZZ',
      'https://example.invalid:99999/',
      'https://127.1/',
      'http://0x7f000001/',
      'mailto:broken',
      'mailto:tester@example.invalid?subject=x%0Abcc:y',
      'sms:+12025550123?body=one&body=two',
      'sms:+12025550123?body=one%00two',
      'geo:91,12',
      'WIFI:T:WPA;P:example;;',
      'BEGIN:VCARD\nVERSION:3.0\nFN:Example',
      'BEGIN:VEVENT\nDTSTART:20260230T130000Z\nEND:VEVENT',
      'ISBN 978-0-306-40615-8',
      'ISBN-13: 0-8044-2957-X',
    ];
    for (final raw in samples) {
      final payload = parse(raw);
      expect(payload.kind, PayloadKind.text, reason: raw);
      expect(payload.raw, raw);
      expect(payload.display, raw);
      expect(payload.action, isNull);
    }
    expect(parse('  WIFI:S:example;T:WPA;;  ').isSensitive, isTrue);
  });

  test('protects Wi-Fi with invisible prefix padding', () {
    for (final prefix in ['\u0000', '\u200b', '\u202e', '\u2060']) {
      final raw = '${prefix}wifi:T:WPA;S:Example;P:fixture;;';
      final payload = parse(raw);
      expect(payload.isSensitive, isTrue);
      expect(payload.raw, raw);
      expect(payload.action, isNull);
    }
    expect(parse('\u2060ordinary text').isSensitive, isFalse);
    expect(parse('Notes about WIFI: networks').isSensitive, isFalse);
  });

  test(
    'validates product and book checksums and keeps the original format',
    () {
      final isbn = parse('ISBN 0-8044-2957-X');
      expect(isbn.kind, PayloadKind.isbn);
      expect((isbn.action as LookupCode).value, '080442957X');
      expect(parse('9780306406157', format: 'ean13').kind, PayloadKind.isbn);
      expect(parse('9780306406158', format: 'ean13').action, isNull);

      final ean = parse('0012345000058', format: 'EAN_13');
      expect(ean.kind, PayloadKind.product);
      expect(ean.raw, '0012345000058');
      expect(ean.format, 'ean13');
      expect((ean.action as LookupCode).value, '012345000058');
      final upcE = parse('01234558', format: 'UPC-E');
      expect(upcE.raw, '01234558');
      expect((upcE.action as LookupCode).value, '012345000058');
      expect(parse('01234559', format: 'UPC-E').action, isNull);
      expect(parse('012345000058').action, isNull);
    },
  );

  test('extracts allowlisted action fields and handles escaped Wi-Fi data', () {
    final wifi = parse(r'WIFI:T:WPA;S:Example\;WiFi;P:a\:b\\c;H:true;;');
    expect(wifi.kind, PayloadKind.wifi);
    expect(wifi.isSensitive, isTrue);
    expect((wifi.action as UseFields).values, {
      'ssid': 'Example;WiFi',
      'security': 'WPA',
      'password': r'a:b\c',
      'hidden': 'true',
    });
    final fixtures = <String, PayloadKind>{
      'tel:+12025550123': PayloadKind.phone,
      'sms:+12025550123?body=Hello%20there': PayloadKind.sms,
      'mailto:tester@example.invalid?subject=Hello': PayloadKind.email,
      'geo:-33.925,18.424': PayloadKind.location,
      'MECARD:N:Example;EMAIL:tester@example.invalid;;': PayloadKind.contact,
      'BEGIN:VCARD\nVERSION:3.0\nFN:Example\nEND:VCARD': PayloadKind.contact,
      'BEGIN:VCALENDAR\nVERSION:2.0\nBEGIN:VEVENT\n'
              'SUMMARY:Example\nDTSTART:20261205T130000Z\n'
              'DTEND:20261205T140000Z\nEND:VEVENT\nEND:VCALENDAR':
          PayloadKind.calendar,
    };
    for (final entry in fixtures.entries) {
      final payload = parse(entry.key);
      expect(payload.kind, entry.value, reason: entry.key);
      expect(payload.action, isA<UseFields>());
      expect(payload.raw, entry.key);
    }
  });

  test('selects preferred repeated vCard properties', () {
    const raw =
        'BEGIN:VCARD\n'
        'VERSION:4.0\n'
        'FN:Example Contact\n'
        'TEL;PREF=2:+27110000001\n'
        'TEL;PREF=1:+27110000002\n'
        'EMAIL;PREF=2:home@example.invalid\n'
        'EMAIL;PREF=1:work@example.invalid\n'
        'END:VCARD';
    final result = parse(raw);
    expect(result.kind, PayloadKind.contact);
    expect(result.raw, raw);
    expect((result.action as UseFields).values, {
      'name': 'Example Contact',
      'number': '+27110000002',
      'email': 'work@example.invalid',
    });
  });

  test('uses the first repeated field when preference is absent', () {
    const raw =
        'BEGIN:VCARD\n'
        'VERSION:3.0\n'
        'FN:Example Contact\n'
        'TEL;TYPE=HOME:+27110000001\n'
        'TEL;TYPE=WORK:+27110000002\n'
        'END:VCARD';
    final result = parse(raw);
    expect(result.kind, PayloadKind.contact);
    expect(result.raw, raw);
    expect((result.action as UseFields).values['number'], '+27110000001');
  });

  testWidgets('shows the encoded host and exact link before Open and Copy', (
    tester,
  ) async {
    const raw = 'https://xn--bcher-kva.invalid/a%2Fb?q=x%20y';
    final launched = <Uri>[];
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(
          (call.arguments as Map<Object?, Object?>)['text']! as String,
        );
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResultPreview(
            capture: const Capture(raw: raw, format: 'qrCode'),
            openLink: (uri) async {
              launched.add(uri);
              return true;
            },
          ),
        ),
      ),
    );
    final host = find.text('xn--bcher-kva.invalid');
    final original = find.text(raw);
    final open = find.text('Open');
    expect(
      tester.getTopLeft(host).dy,
      lessThan(tester.getTopLeft(original).dy),
    );
    expect(
      tester.getTopLeft(original).dy,
      lessThan(tester.getTopLeft(open).dy),
    );
    expect(find.text('This host uses punycode.'), findsOneWidget);
    expect(launched, isEmpty);
    expect(copied, isEmpty);

    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, [raw]);
    expect(launched, isEmpty);
    await tester.tap(open);
    expect(launched, [Uri.parse(raw)]);
  });

  testWidgets('keeps malformed results copyable with large text', (
    tester,
  ) async {
    const raw = '  javascript:example  ';
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: ResultPreview(
              capture: const Capture(raw: raw, format: 'qrCode'),
            ),
          ),
        ),
      ),
    );
    expect(find.text(raw), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('previews saved iOS results after durable acknowledgement', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const url = 'https://example.invalid/p%2Fa';
    final calls = <String>[];
    final library = _PreviewRepository();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      calls.add(call.method);
      if (call.method == 'acknowledgeShare') {
        expect(library.committed, ['synthetic-result']);
        expect(call.arguments['eventKey'], 'synthetic-result');
        return true;
      }
      expect(call.method, 'takeSharedResults');
      return [
        {
          'eventKey': 'synthetic-result',
          'captures': [
            {
              'raw': url,
              'format': 'qrCode',
              'left': 0.1,
              'top': 0.1,
              'right': 0.4,
              'bottom': 0.4,
            },
            {
              'raw': '00012345',
              'format': 'ean8',
              'left': 0.5,
              'top': 0.5,
              'right': 0.9,
              'bottom': 0.9,
            },
          ],
        },
      ];
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(androidShareChannel, null),
    );
    await tester.pumpWidget(
      ScannerApp(library: library, cameraBuilder: (_) => const Scaffold()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(url));
    await tester.pumpAndSettle();
    expect(find.text('example.invalid'), findsOneWidget);
    expect(find.text(url), findsOneWidget);
    await tester.tap(find.text('Back to codes'));
    await tester.pumpAndSettle();
    expect(find.text('00012345'), findsOneWidget);
    expect(calls, ['takeSharedResults', 'acknowledgeShare']);
  });
}

class _PreviewRepository extends LibraryRepository {
  final committed = <String>[];

  @override
  Future<LibraryPreferences> readPreferences() async =>
      const LibraryPreferences();

  @override
  Future<bool> recordIosEnvelope(IosSharedResult result) async {
    if (committed.contains(result.eventKey)) return false;
    committed.add(result.eventKey);
    return true;
  }
}
