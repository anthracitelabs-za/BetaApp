import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show ColoredBox, Widget;
import 'package:mobile_scanner/mobile_scanner.dart';

class Capture {
  const Capture({
    required this.raw,
    required this.format,
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
  });

  final String raw;
  final String format;
  final double left;
  final double top;
  final double right;
  final double bottom;

  static int compareReadingOrder(Capture first, Capture second) {
    for (final order in [
      first.top.compareTo(second.top),
      first.left.compareTo(second.left),
      first.format.compareTo(second.format),
      first.raw.compareTo(second.raw),
    ]) {
      if (order != 0) return order;
    }
    return 0;
  }
}

enum CaptureFailure implements Exception { permissionDenied, unavailable }

abstract interface class CapturePort {
  Stream<List<Capture>> get captures;
  bool get hasTorch;
  Future<void> start();
  Future<void> stop();
  Future<void> setTorch(bool enabled);
  Future<void> setZoom(double value);
  Future<void> dispose();
}

class MobileCapturePort implements CapturePort {
  final _controller = MobileScannerController(autoStart: false);

  Widget buildPreview() => MobileScanner(
    controller: _controller,
    useAppLifecycleState: false,
    errorBuilder: (context, error) =>
        const ColoredBox(color: Color(0xFF101622)),
  );

  @override
  Stream<List<Capture>> get captures => _controller.barcodes.map((frame) {
    final captures = <Capture>[];
    for (final barcode in frame.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final bounds = _normalizedBounds(barcode);
      captures.add(
        Capture(
          raw: raw,
          format: barcode.format.name,
          left: bounds.left,
          top: bounds.top,
          right: bounds.right,
          bottom: bounds.bottom,
        ),
      );
    }
    return captures..sort(Capture.compareReadingOrder);
  });

  static Rect _normalizedBounds(Barcode barcode) {
    final points = barcode
        .scaleCorners(const Size(1, 1))
        .where((point) => point.isFinite);
    if (points.isEmpty) return Rect.zero;
    var left = 1.0;
    var top = 1.0;
    var right = 0.0;
    var bottom = 0.0;
    for (final point in points) {
      final x = point.dx.clamp(0.0, 1.0);
      final y = point.dy.clamp(0.0, 1.0);
      left = math.min(left, x);
      top = math.min(top, y);
      right = math.max(right, x);
      bottom = math.max(bottom, y);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  @override
  bool get hasTorch => _controller.value.torchState != TorchState.unavailable;

  @override
  Future<void> start() => _operate(() async {
    await _controller.start();
    // Initialization failures can be recorded on the controller instead of thrown.
    if (_controller.value.error case final error?) throw error;
    if (!_controller.value.isRunning) throw CaptureFailure.unavailable;
  });

  @override
  Future<void> stop() => _operate(_controller.stop);

  @override
  Future<void> setTorch(bool enabled) => _operate(() async {
    final state = _controller.value.torchState;
    if (state != TorchState.unavailable &&
        (state == TorchState.on) != enabled) {
      await _controller.toggleTorch();
    }
  });

  @override
  Future<void> setZoom(double value) =>
      _operate(() => _controller.setZoomScale(value));

  @override
  Future<void> dispose() => _operate(_controller.dispose);

  static Future<void> _operate(Future<void> Function() action) async {
    try {
      await action();
    } on MobileScannerException catch (error) {
      throw error.errorCode == MobileScannerErrorCode.permissionDenied
          ? CaptureFailure.permissionDenied
          : CaptureFailure.unavailable;
    } on MissingPluginException {
      throw CaptureFailure.unavailable;
    } on PlatformException {
      throw CaptureFailure.unavailable;
    } on UnsupportedError {
      throw CaptureFailure.unavailable;
    }
  }
}
