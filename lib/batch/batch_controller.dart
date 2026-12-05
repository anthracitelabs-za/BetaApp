import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';

class BatchController extends ChangeNotifier {
  BatchController({
    required this.repository,
    required BatchSnapshot initial,
    bool Function()? access,
    Listenable? accessChanges,
    String Function()? eventKey,
    DateTime Function()? clock,
    Future<void> Function()? feedback,
  }) : _snapshot = initial,
       _access = access,
       _accessChanges = accessChanges,
       _newKey = eventKey ?? _randomKey,
       _clock = clock ?? DateTime.now,
       _feedback = feedback ?? HapticFeedback.selectionClick {
    if (initial.last case final last?) _seen = (last.format, last.raw);
    _accessChanges?.addListener(_notify);
  }

  final BatchRepository repository;
  final bool Function()? _access;
  final Listenable? _accessChanges;
  final String Function() _newKey;
  final DateTime Function() _clock;
  final Future<void> Function() _feedback;
  final _pending = Queue<({String key, Capture capture, int time})>();

  BatchSnapshot _snapshot;
  (String, String)? _seen;
  Capture? _current;
  Future<void>? _work;
  bool _failed = false;
  bool _disposed = false;
  BatchDisposition? _disposition;

  BatchSnapshot get snapshot => _snapshot;
  BatchDisposition? get disposition => _disposition;
  bool get canCapture =>
      !_disposed &&
      (_access?.call() ?? true) &&
      _snapshot.session.closedAtMs == null;
  bool get canRetry => canCapture && _failed && _work == null;
  bool get canCountAgain =>
      canCapture &&
      !_failed &&
      _work == null &&
      _current != null &&
      _snapshot.session.mode == BatchMode.count;

  Future<void> observe(List<Capture> frame) {
    if (!canCapture || _failed || frame.isEmpty) return Future.value();
    final capture = frame.first;
    final payload = parseCapture(capture);
    if (payload.isSensitive) {
      _seen = null;
      _current = null;
      if (_disposition != BatchDisposition.sensitive) {
        _disposition = BatchDisposition.sensitive;
        _notify();
      }
      return Future.value();
    }
    final hadCurrent = _current != null;
    _current = capture;
    final observed = (payload.format, payload.raw);
    if (_seen == observed) {
      if (!hadCurrent) _notify();
      return _work ?? Future.value();
    }
    _seen = observed;
    return _enqueue(capture);
  }

  Future<void> countAgain() =>
      canCountAgain ? _enqueue(_current!) : Future.value();

  Future<void> retry() {
    if (!canRetry) return Future.value();
    _failed = false;
    return _flush();
  }

  Future<void> _enqueue(Capture capture) {
    _pending.add((
      key: _newKey(),
      capture: capture,
      time: _clock().millisecondsSinceEpoch,
    ));
    if (_failed) return Future.value();
    return _work ?? _flush();
  }

  Future<void> _flush() {
    final task = Future<void>.microtask(() async {
      try {
        while (_pending.isNotEmpty) {
          final event = _pending.first;
          final write = await repository.accept(
            sessionId: _snapshot.session.id,
            eventKey: event.key,
            capture: event.capture,
            capturedAtMs: event.time,
            access: _access,
          );
          _pending.removeFirst();
          _snapshot = write.snapshot;
          _disposition = write.disposition;
          if (write.disposition == BatchDisposition.accepted ||
              write.disposition == BatchDisposition.replayed) {
            try {
              if (!_disposed) await _feedback();
            } on PlatformException {
              // Feedback support does not affect the stored event.
            } on MissingPluginException {
              // A Flutter test or unsupported device may not expose haptics.
            }
          }
          _notify();
        }
      } catch (_) {
        _failed = true;
      } finally {
        _work = null;
        _notify();
      }
    });
    _work = task;
    _notify();
    return task;
  }

  Future<BatchSnapshot> stop() async {
    await settle();
    if (_failed)
      throw StateError('Retry the pending batch capture before stopping.');
    _snapshot = await repository.stop(_snapshot.session.id, access: _access);
    _notify();
    return _snapshot;
  }

  Future<void> settle() async {
    await _work;
  }

  static String _randomKey() {
    final random = Random.secure();
    return List.generate(
      4,
      (_) => random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0'),
    ).join();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _accessChanges?.removeListener(_notify);
    super.dispose();
  }
}
