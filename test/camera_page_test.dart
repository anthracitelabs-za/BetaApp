import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';

void main() {
  const code = Capture(raw: '00012345', format: 'ean8');
  late _FakeCapturePort port;

  setUp(() => port = _FakeCapturePort());

  Future<void> openCamera(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: CameraPage(capturePort: port)));
    await tester.pumpAndSettle();
  }

  testWidgets('developer device testing opens the scanner, not the fixture', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await tester.pumpWidget(
        ScannerApp(deviceTestMode: true, capturePort: () => port),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CameraPage), findsOneWidget);
      expect(find.byTooltip('Create QR code'), findsOneWidget);
      expect(find.byTooltip('Subscription'), findsNothing);
      expect(port.starts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('selects a single result and pauses until Scan again', (
    tester,
  ) async {
    await openCamera(tester);
    expect(port.starts, 1);

    port.emit([code]);
    port.emit([code]);
    await tester.pumpAndSettle();

    expect(find.text('00012345'), findsOneWidget);
    expect(port.stops, 1);

    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();
    expect(find.text('00012345'), findsNothing);
    expect(port.starts, 2);

    port.emit([code]);
    await tester.pumpAndSettle();
    expect(find.text('00012345'), findsOneWidget);
    expect(port.stops, 2);
  });

  testWidgets('keeps the route usable when camera permission is denied', (
    tester,
  ) async {
    port.startFailure = CaptureFailure.permissionDenied;
    await openCamera(tester);

    expect(find.text('Scanner'), findsOneWidget);
    expect(find.textContaining('Camera access is required'), findsOneWidget);
    expect(find.text('Retry camera'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);

    port.startFailure = null;
    await tester.tap(find.text('Retry camera'));
    await tester.pumpAndSettle();

    expect(port.starts, 2);
    expect(find.text('Retry camera'), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('stops on background and resumes through the same port', (
    tester,
  ) async {
    await openCamera(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    port.emit([code]);
    await tester.pump();
    expect(port.stops, 1);
    expect(find.text('00012345'), findsNothing);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(port.starts, 2);
    expect(port.listens, 1);
    expect(port.disposals, 0);
  });

  testWidgets('stops a start that finishes after the camera backgrounds', (
    tester,
  ) async {
    final allowStart = Completer<void>();
    port.startDelay = allowStart.future;
    await openCamera(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    allowStart.complete();
    await tester.pump();
    expect(port.starts, 1);
    expect(port.stops, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(port.starts, 2);
    expect(port.listens, 1);
  });

  testWidgets('forwards torch and zoom from explicit camera controls', (
    tester,
  ) async {
    await openCamera(tester);
    await tester.tap(find.byTooltip('Turn torch on'));
    await tester.pumpAndSettle();
    expect(port.torchEnabled, isTrue);
    expect(find.byTooltip('Turn torch off'), findsOneWidget);

    final slider = find.byType(Slider);
    await tester.tapAt(tester.getCenter(slider));
    await tester.pumpAndSettle();
    expect(port.zoom, closeTo(0.5, 0.1));
  });
}

class _FakeCapturePort implements CapturePort {
  late final _frames = StreamController<List<Capture>>.broadcast(
    onListen: () => listens++,
  );
  int listens = 0;
  int starts = 0;
  int stops = 0;
  int disposals = 0;
  bool torchEnabled = false;
  double zoom = 0;
  CaptureFailure? startFailure;
  Future<void>? startDelay;

  @override
  Stream<List<Capture>> get captures => _frames.stream;

  @override
  bool get hasTorch => true;

  void emit(List<Capture> captures) => _frames.add(captures);

  @override
  Future<void> start() async {
    starts++;
    await startDelay;
    if (startFailure case final failure?) throw failure;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> setTorch(bool enabled) async => torchEnabled = enabled;

  @override
  Future<void> setZoom(double value) async => zoom = value;

  @override
  Future<void> dispose() async {
    disposals++;
    await _frames.close();
  }
}
