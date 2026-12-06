import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';

@immutable
class SharedImageFlowSnapshot {
  const SharedImageFlowSnapshot._({
    required this.allowed,
    required this.captures,
    required this.selected,
    required this.saved,
    required this.saving,
    required this.previewFull,
    required this.olderResultsInLibrary,
  });

  final bool allowed;
  final List<Capture>? captures;
  final Capture? selected;
  final Set<Capture> saved;
  final Set<Capture> saving;
  final bool previewFull;
  final bool olderResultsInLibrary;
}

class SharedImageFlowViewModel extends ChangeNotifier {
  SharedImageFlowViewModel({
    required TargetPlatform platform,
    required GalleryDecode decodeImage,
    required LibraryRepository library,
    required bool Function() hasAccess,
    required void Function(ShareImportFailure) onImportFailure,
    required VoidCallback onSaveFailure,
    MethodChannel channel = androidShareChannel,
  }) : _library = library,
       _hasAccess = hasAccess,
       _onImportFailure = onImportFailure,
       _onSaveFailure = onSaveFailure {
    _snapshot = SharedImageFlowSnapshot._(
      allowed: hasAccess(),
      captures: null,
      selected: null,
      saved: const {},
      saving: const {},
      previewFull: false,
      olderResultsInLibrary: false,
    );
    _drainInbox = platform == TargetPlatform.android
        ? ShareInbox(
            decodeImage: decodeImage,
            onCaptures: (captures) {
              _previewedImages++;
              for (final capture in captures) {
                _previewPayloadBytes +=
                    2 * (capture.raw.length + capture.format.length) + 32;
              }
              _appendCaptures(captures);
            },
            onFailure: _reportImportFailure,
            channel: channel,
            // A disposed view cannot present a decoded result. Leave the
            // native ticket staged for the next review instead.
            access: () => !_disposed && _hasAccess(),
            canPreview: () => !_disposed && !_previewFull,
          ).drain
        : IosShareInbox(
            recordReceipt: _recordIosReceipt,
            onFailure: _reportDecodeFailure,
            channel: channel,
            access: () => !_disposed && _hasAccess(),
          ).drain;
  }

  final LibraryRepository _library;
  final bool Function() _hasAccess;
  final void Function(ShareImportFailure) _onImportFailure;
  final VoidCallback _onSaveFailure;
  late final Future<void> Function() _drainInbox;
  late SharedImageFlowSnapshot _snapshot;
  final _saved = <Capture>{};
  final _saving = <Capture>{};
  // One preview session can display as many images as the native inbox holds.
  static const _previewImageLimit = 20;
  // Use the native iOS envelope limit as a conservative Android preview
  // budget. Count UTF-16 payload units and four 64-bit coordinates, not
  // actual heap usage. Always accept a whole image before pausing.
  static const _previewPayloadBudget = 1024 * 1024;
  // iOS stores up to 20 saved envelopes in its native inbox.
  static const _iosPreviewLimit = 20;
  final _iosPreviews = <List<Capture>>[];
  bool _olderResultsInLibrary = false;
  int _previewedImages = 0;
  int _previewPayloadBytes = 0;
  List<Capture>? _captures;
  Capture? _selected;
  bool _disposed = false;

  bool get _previewFull =>
      _previewedImages >= _previewImageLimit ||
      _previewPayloadBytes >= _previewPayloadBudget;

  SharedImageFlowSnapshot get snapshot => _snapshot;

  Future<void> drain() async {
    if (_disposed) return;
    if (_snapshot.allowed != _hasAccess()) _publish();
    if (_disposed || !_hasAccess()) return;
    try {
      await _drainInbox();
    } on PlatformException {
      _reportDecodeFailure();
    } on MissingPluginException {
      _reportDecodeFailure();
    }
  }

  void accessChanged() {
    if (_disposed || _snapshot.allowed == _hasAccess()) return;
    _publish();
    if (_snapshot.allowed) unawaited(drain());
  }

  void select(Capture capture) {
    if (_disposed || !(_captures?.contains(capture) ?? false)) return;
    _selected = capture;
    _publish();
  }

  void clearSelection() {
    if (_disposed || _selected == null) return;
    _selected = null;
    _publish();
  }

  void clearResults() {
    if (_disposed) return;
    final resumeInbox = _previewFull;
    _previewedImages = 0;
    _previewPayloadBytes = 0;
    _captures = null;
    _selected = null;
    _saved.clear();
    _iosPreviews.clear();
    _olderResultsInLibrary = false;
    _publish();
    if (resumeInbox) unawaited(drain());
  }

  Future<void> save(Capture capture) async {
    if (_disposed ||
        !_hasAccess() ||
        _saved.contains(capture) ||
        !(_captures?.contains(capture) ?? false) ||
        !_saving.add(capture)) {
      return;
    }
    _publish();
    try {
      if (_disposed || !_hasAccess()) return;
      final saved = await _library.saveExplicit(
        capture,
        source: HistorySource.share,
      );
      if (!_disposed &&
          saved != null &&
          (_captures?.contains(capture) ?? false)) {
        _saved.add(capture);
      }
    } catch (_) {
      if (!_disposed) _onSaveFailure();
    } finally {
      _saving.remove(capture);
      _publish();
    }
  }

  Future<void> _recordIosReceipt(IosSharedResult result) async {
    final added = await _library.recordIosEnvelope(result);
    if (!added || _disposed || !_hasAccess()) return;
    _iosPreviews.add(result.captures);
    if (_iosPreviews.length > _iosPreviewLimit) {
      final oldest = _iosPreviews.indexWhere(
        (captures) => !captures.contains(_selected),
      );
      _iosPreviews.removeAt(oldest);
      _olderResultsInLibrary = true;
    }
    final captures = [for (final preview in _iosPreviews) ...preview];
    _captures = captures;
    _saved
      ..clear()
      ..addAll(captures);
    _publish();
  }

  void _appendCaptures(List<Capture> captures) {
    if (_disposed) return;
    _captures = [...?_captures, ...captures];
    _publish();
  }

  void _reportDecodeFailure() =>
      _reportImportFailure(ShareImportFailure.decodeFailed);

  void _reportImportFailure(ShareImportFailure failure) {
    if (!_disposed) _onImportFailure(failure);
  }

  void _publish() {
    if (_disposed) return;
    final captures = _captures;
    _snapshot = SharedImageFlowSnapshot._(
      allowed: _hasAccess(),
      captures: captures == null ? null : List<Capture>.unmodifiable(captures),
      selected: _selected,
      saved: Set<Capture>.unmodifiable(_saved),
      saving: Set<Capture>.unmodifiable(_saving),
      previewFull: _previewFull,
      olderResultsInLibrary: _olderResultsInLibrary,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
