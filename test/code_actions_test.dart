import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/platform/code_actions.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';

ParsedPayload payload(String raw, {String format = 'qrCode'}) =>
    parseCapture(Capture(raw: raw, format: format));

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late String nativeStatus;
  const actions = CodeActions();

  setUp(() {
    calls = [];
    nativeStatus = 'completed';
    messenger.setMockMethodCallHandler(codeActionsChannel, (call) async {
      calls.add(call);
      return {'status': nativeStatus};
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(codeActionsChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('sends the matching handler only its required typed fields', () async {
    const cases = [
      (
        'https://example.invalid/a%2Fb',
        'browser',
        {'url': 'https://example.invalid/a%2Fb'},
      ),
      ('geo:-33.5,18.25', 'maps', {'latitude': '-33.5', 'longitude': '18.25'}),
      ('tel:+12025550123', 'dial', {'number': '+12025550123'}),
      (
        'sms:+12025550123?body=Example%20message',
        'sms',
        {'number': '+12025550123', 'body': 'Example message'},
      ),
      (
        'mailto:tester@example.invalid?subject=Example',
        'email',
        {'recipient': 'tester@example.invalid', 'subject': 'Example'},
      ),
      (
        'MECARD:N:Example;EMAIL:tester@example.invalid;;',
        'contact',
        {'name': 'Example', 'email': 'tester@example.invalid'},
      ),
      (
        'WIFI:T:WPA;S:Example;P:fake-password;H:true;;',
        'wifi',
        {
          'ssid': 'Example',
          'security': 'WPA',
          'password': 'fake-password',
          'hidden': true,
        },
      ),
    ];
    for (final (raw, kind, args) in cases) {
      final result = payload(raw);
      final choice = actions.choiceFor(result);
      expect(choice, isNotNull);
      expect(await actions.perform(result, choice!), ActionStatus.completed);
      expect(calls.last.method, 'performAction');
      expect(calls.last.arguments, {'kind': kind, 'args': args});
    }
  });

  test('passes calendar dates as bounded typed timestamps', () async {
    final result = payload(
      'BEGIN:VEVENT\nDTSTART;VALUE=DATE:20261205\nSUMMARY:Example\nEND:VEVENT',
    );
    expect(
      await actions.perform(result, ActionChoice.calendar),
      ActionStatus.completed,
    );
    expect(calls.single.arguments, {
      'kind': 'calendar',
      'args': {
        'startMillis': DateTime.utc(2026, 12, 5).millisecondsSinceEpoch,
        'endMillis': DateTime.utc(2026, 12, 6).millisecondsSinceEpoch,
        'allDay': true,
        'title': 'Example',
      },
    });
  });

  test('honors explicit calendar duration', () async {
    final result = payload(
      'BEGIN:VEVENT\n'
      'DTSTART:20261207T090000Z\n'
      'DURATION:PT3H\n'
      'SUMMARY:Meeting\n'
      'END:VEVENT',
    );
    expect(actions.choiceFor(result), ActionChoice.calendar);
    expect(
      await actions.perform(result, ActionChoice.calendar),
      ActionStatus.completed,
    );
    final request = calls.single.arguments as Map<Object?, Object?>;
    final args = request['args'] as Map<Object?, Object?>;
    expect(
      args['startMillis'],
      DateTime.utc(2026, 12, 7, 9).millisecondsSinceEpoch,
    );
    expect(
      args['endMillis'],
      DateTime.utc(2026, 12, 7, 12).millisecondsSinceEpoch,
    );
  });

  test('does not invent a timed calendar end', () async {
    const raw = 'BEGIN:VEVENT\nDTSTART:20261207T090000Z\nEND:VEVENT';
    final result = payload(raw);
    expect(result.raw, raw);
    expect(actions.choiceFor(result), isNull);
    expect(
      await actions.perform(result, ActionChoice.calendar),
      ActionStatus.unsupported,
    );
    expect(calls, isEmpty);
  });

  test('rejects conflicting calendar end and duration', () {
    final result = payload(
      'BEGIN:VEVENT\n'
      'DTSTART:20261207T090000Z\n'
      'DTEND:20261207T100000Z\n'
      'DURATION:PT3H\n'
      'END:VEVENT',
    );
    expect(actions.choiceFor(result), isNull);
  });

  test('encodes product, ISBN, and coupon lookups in the query only', () async {
    final lookups = [
      (
        payload('0012345000058', format: 'ean13'),
        '012345000058 price comparison',
      ),
      (payload('ISBN 0-8044-2957-X'), 'ISBN 080442957X'),
      (payload('COUPON: SAVE 20'), 'coupon SAVE 20'),
    ];
    for (final (result, query) in lookups) {
      expect(actions.choiceFor(result), ActionChoice.search);
      await actions.perform(result, ActionChoice.search);
      final request = calls.last.arguments as Map<Object?, Object?>;
      final args = request['args'] as Map<Object?, Object?>;
      final url = Uri.parse(args['url']! as String);
      expect(request['kind'], 'browser');
      expect(url.scheme, 'https');
      expect(url.path, '/search');
      expect(url.queryParameters, {'q': query});
    }
  });

  test(
    'rejects mismatched actions and malformed scans before dispatch',
    () async {
      expect(
        await actions.perform(payload('tel:+12025550123'), ActionChoice.sms),
        ActionStatus.unsupported,
      );
      expect(
        await actions.perform(payload('javascript:example'), ActionChoice.open),
        ActionStatus.unsupported,
      );
      expect(
        await actions.perform(
          payload('WIFI:T:WPA;P:fake-password;;'),
          ActionChoice.search,
        ),
        ActionStatus.unsupported,
      );
      expect(calls, isEmpty);
    },
  );

  testWidgets('dispatches the dialer only after a user selects it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResultPreview(
            capture: const Capture(raw: 'tel:+12025550123', format: 'qrCode'),
          ),
        ),
      ),
    );
    expect(calls, isEmpty);
    await tester.tap(find.text('Open dialer'));
    await tester.pumpAndSettle();
    expect(calls.single.arguments, {
      'kind': 'dial',
      'args': {'number': '+12025550123'},
    });
  });

  testWidgets('keeps Wi-Fi results after denial or an older Android response', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const raw = 'WIFI:T:WPA;S:Example;P:fake-password;;';
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(
          (call.arguments as Map<Object?, Object?>)['text']! as String,
        );
      }
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResultPreview(
            capture: const Capture(raw: raw, format: 'qrCode'),
          ),
        ),
      ),
    );
    expect(calls, isEmpty);
    for (final status in ['denied', 'unsupported']) {
      nativeStatus = status;
      await tester.tap(find.text('Join Wi-Fi'));
      await tester.pumpAndSettle();
      expect(find.text(raw), findsOneWidget);
      expect(find.text('Open Wi-Fi settings'), findsOneWidget);
    }
    nativeStatus = 'completed';
    await tester.tap(find.text('Copy network name'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {
      'kind': 'copyWifiName',
      'args': {'ssid': 'Example'},
    });
    expect(copied, isEmpty);

    await tester.tap(find.text('Open Wi-Fi settings'));
    await tester.pumpAndSettle();
    expect(calls.last.arguments, {
      'kind': 'wifiSettings',
      'args': <String, Object>{},
    });
  });

  test('Android Wi-Fi copy has no generic fallback', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final clipboardCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      clipboardCalls.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(codeActionsChannel, (_) async {
      throw MissingPluginException();
    });
    expect(
      await actions.copy(payload('WIFI:T:WPA;S:Example;P:fixture-password;;')),
      ActionStatus.unsupported,
    );
    expect(clipboardCalls, isEmpty);
  });

  testWidgets('uses the local pasteboard action for iOS Wi-Fi copy', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final clipboardCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboardCalls.add(call);
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResultPreview(
            capture: const Capture(
              raw: 'WIFI:T:WPA;S:Example;P:fixture-password;;',
              format: 'qrCode',
            ),
          ),
        ),
      ),
    );
    expect(calls, isEmpty);
    await tester.tap(find.text('Copy network name'));
    await tester.pumpAndSettle();
    expect(calls.single.arguments, {
      'kind': 'copyWifiName',
      'args': {'ssid': 'Example'},
    });
    expect(clipboardCalls, isEmpty);

    messenger.setMockMethodCallHandler(codeActionsChannel, (_) async {
      throw MissingPluginException();
    });
    await tester.tap(find.text('Copy network name'));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(clipboardCalls, isEmpty);
  });

  testWidgets('retains the result and Copy when a native handler is missing', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(codeActionsChannel, (_) async {
      throw MissingPluginException();
    });
    const raw = 'mailto:tester@example.invalid';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ResultPreview(
            capture: const Capture(raw: raw, format: 'qrCode'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Compose email'));
    await tester.pumpAndSettle();
    expect(find.text(raw), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.textContaining('unavailable on this device'), findsOneWidget);
  });
}
