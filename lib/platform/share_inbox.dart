import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/payload.dart';

const _shareChannel = MethodChannel('dev.scanner.qrscanner/share');
const androidShareChannel = _shareChannel;

enum ShareImportFailure {
  unsupportedScheme,
  expiredAccess,
  imageTooLarge,
  imageTooManyPixels,
  unsupportedImage,
  tooManyImages,
  inboxFull,
  providerTimeout,
  analysisUnavailable,
  decodeFailed,
}

class ShareInbox {
  ShareInbox({
    required GalleryDecode decodeImage,
    required void Function(List<Capture>) onCaptures,
    required void Function(ShareImportFailure) onFailure,
    MethodChannel channel = androidShareChannel,
    bool Function()? access,
    bool Function()? canPreview,
  }) : _decodeImage = decodeImage,
       _onCaptures = onCaptures,
       _onFailure = onFailure,
       _channel = channel,
       _access = access,
       _canPreview = canPreview;

  final GalleryDecode _decodeImage;
  final void Function(List<Capture>) _onCaptures;
  final void Function(ShareImportFailure) _onFailure;
  final MethodChannel _channel;
  final bool Function()? _access;
  final bool Function()? _canPreview;
  final _processed = <String, bool>{};
  Future<void> _pending = Future<void>.value();
  bool get _allowed => _access?.call() ?? true;

  Future<void> drain() {
    final run = _pending.then((_) => _drainOnce());
    _pending = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _drainOnce() async {
    if (!_allowed) return;
    final tickets =
        await _channel.invokeListMethod<Object?>('takeSharedImages') ??
        const [];
    final pendingKeys = {
      for (final ticket in tickets)
        if (ticket case {'eventKey': final String key}) key,
    };
    // Native removes acknowledged or expired tickets from subsequent snapshots.
    _processed.removeWhere((key, _) => !pendingKeys.contains(key));
    for (final ticket in tickets) {
      if (!_allowed) return;
      if (ticket case {'eventKey': final String key} when key.isNotEmpty) {
        if (!_processed.containsKey(key)) {
          if (!await _deliver(ticket)) return;
          // Keep the outcome when cleanup needs a retry.
          _processed[key] = false;
        }
        if (!_allowed) return;
        if (!_processed[key]!) {
          final reply = await _channel.invokeMethod<bool>('acknowledgeShare', {
            'eventKey': key,
          });
          if (reply == null)
            throw PlatformException(code: 'missingAcknowledgement');
          // False means native cleanup has already removed the ticket.
          _processed[key] = true;
        }
      } else {
        _onFailure(ShareImportFailure.decodeFailed);
      }
    }
  }

  Future<bool> _deliver(Map<Object?, Object?> ticket) async {
    if (ticket['error'] case final String error) {
      _onFailure(
        ShareImportFailure.values.asNameMap()[error] ??
            ShareImportFailure.decodeFailed,
      );
      return true;
    }
    // This is a local filename supplied by native staging. URI strings never
    // reach File, and only native code owns deletion of this copy.
    final staged = ticket['path'];
    if (staged is! String || !path.isAbsolute(staged)) {
      _onFailure(ShareImportFailure.unsupportedScheme);
      return true;
    }
    // Leave staging and acknowledgement with native until review can accept it.
    if (_canPreview?.call() == false) return false;
    try {
      final captures = await _decodeImage(File(staged));
      if (!_allowed) return false;
      _onCaptures(captures);
    } on GalleryFailure catch (failure) {
      if (!_allowed) return false;
      _onFailure(switch (failure) {
        GalleryFailure.unsupportedImage => ShareImportFailure.unsupportedImage,
        GalleryFailure.imageTooLarge => ShareImportFailure.imageTooLarge,
        GalleryFailure.imageTooManyPixels =>
          ShareImportFailure.imageTooManyPixels,
        GalleryFailure.providerTimeout => ShareImportFailure.providerTimeout,
        GalleryFailure.analysisUnavailable =>
          ShareImportFailure.analysisUnavailable,
        GalleryFailure.decodeFailed => ShareImportFailure.decodeFailed,
      });
      // A busy or timed-out analyzer did not consume this image. Retry the
      // native ticket on a later drain instead of deleting its staged copy.
      if (failure == GalleryFailure.analysisUnavailable) return false;
    }
    return true;
  }
}

class IosSharedResult {
  const IosSharedResult._(this.eventKey, this.captures);

  final String eventKey;
  final List<Capture> captures;
}

class IosShareInbox {
  IosShareInbox({
    required Future<void> Function(IosSharedResult) recordReceipt,
    required void Function() onFailure,
    MethodChannel channel = _shareChannel,
    bool Function()? access,
  }) : _recordReceipt = recordReceipt,
       _onFailure = onFailure,
       _channel = channel,
       _access = access;

  final Future<void> Function(IosSharedResult) _recordReceipt;
  final void Function() _onFailure;
  final MethodChannel _channel;
  final bool Function()? _access;
  Future<void> _pending = Future<void>.value();
  bool get _allowed => _access?.call() ?? true;

  Future<void> drain() {
    final run = _pending.then((_) => _drainOnce());
    _pending = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _drainOnce() async {
    if (!_allowed) return;
    final results = await readPending(channel: _channel, onInvalid: _onFailure);
    final acknowledged = <String>{};
    for (final result in results) {
      if (!_allowed) return;
      if (acknowledged.contains(result.eventKey)) continue;
      try {
        await _recordReceipt(result);
        if (!_allowed) return;
        final reply = await _channel.invokeMethod<bool>('acknowledgeShare', {
          'eventKey': result.eventKey,
        });
        if (reply == null) {
          throw PlatformException(code: 'missingAcknowledgement');
        }
        acknowledged.add(result.eventKey);
      } on Object {
        _onFailure();
      }
    }
  }

  static Future<List<IosSharedResult>> readPending({
    required void Function() onInvalid,
    MethodChannel channel = _shareChannel,
  }) async {
    final tickets = await channel.invokeListMethod<Object?>(
      'takeSharedResults',
    );
    final results = <IosSharedResult>[];
    for (final ticket in tickets ?? const <Object?>[]) {
      try {
        results.add(_readResult(ticket));
      } on PlatformException {
        onInvalid();
      }
    }
    return List<IosSharedResult>.unmodifiable(results);
  }

  static IosSharedResult _readResult(Object? ticket) {
    if (ticket
        case {
          'eventKey': final String key,
          'captures': final List<Object?> captures,
        }
        when key.isNotEmpty && captures.isNotEmpty) {
      return IosSharedResult._(
        key,
        List<Capture>.unmodifiable(captures.map(_readCapture)),
      );
    }
    throw PlatformException(code: 'invalidSharedResult');
  }

  static Capture _readCapture(Object? capture) {
    if (capture
        case {
          'raw': final String raw,
          'format': final String format,
          'left': final num left,
          'top': final num top,
          'right': final num right,
          'bottom': final num bottom,
        }
        when raw.isNotEmpty &&
            format.isNotEmpty &&
            !isWifiCredential(raw) &&
            0 <= left &&
            left <= right &&
            right <= 1 &&
            0 <= top &&
            top <= bottom &&
            bottom <= 1) {
      return Capture(
        raw: raw,
        format: format,
        left: left.toDouble(),
        top: top.toDouble(),
        right: right.toDouble(),
        bottom: bottom.toDouble(),
      );
    }
    throw PlatformException(code: 'invalidSharedCapture');
  }
}
