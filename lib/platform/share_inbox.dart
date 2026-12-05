import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';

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
  decodeFailed,
}

class ShareInbox {
  ShareInbox({
    required GalleryDecode decodeImage,
    required void Function(List<Capture>) onCaptures,
    required void Function(ShareImportFailure) onFailure,
    MethodChannel channel = androidShareChannel,
  }) : _decodeImage = decodeImage,
       _onCaptures = onCaptures,
       _onFailure = onFailure,
       _channel = channel;

  final GalleryDecode _decodeImage;
  final void Function(List<Capture>) _onCaptures;
  final void Function(ShareImportFailure) _onFailure;
  final MethodChannel _channel;
  final _processed = <String, bool>{};
  Future<void> _pending = Future<void>.value();

  Future<void> drain() {
    final run = _pending.then((_) => _drainOnce());
    _pending = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _drainOnce() async {
    final tickets = await _channel.invokeListMethod<Object?>(
      'takeSharedImages',
    );
    for (final ticket in tickets ?? const <Object?>[]) {
      if (ticket case {'eventKey': final String key} when key.isNotEmpty) {
        if (!_processed.containsKey(key)) {
          await _deliver(ticket);
          // Keep the outcome when cleanup needs a retry.
          _processed[key] = false;
        }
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

  Future<void> _deliver(Map<Object?, Object?> ticket) async {
    if (ticket['error'] case final String error) {
      _onFailure(
        ShareImportFailure.values.asNameMap()[error] ??
            ShareImportFailure.decodeFailed,
      );
      return;
    }
    // This is a local filename supplied by native staging. URI strings never
    // reach File, and only native code owns deletion of this copy.
    final staged = ticket['path'];
    if (staged is! String || !path.isAbsolute(staged)) {
      _onFailure(ShareImportFailure.unsupportedScheme);
      return;
    }
    try {
      _onCaptures(await _decodeImage(File(staged)));
    } on GalleryFailure catch (failure) {
      _onFailure(switch (failure) {
        GalleryFailure.unsupportedImage => ShareImportFailure.unsupportedImage,
        GalleryFailure.imageTooLarge => ShareImportFailure.imageTooLarge,
        GalleryFailure.imageTooManyPixels =>
          ShareImportFailure.imageTooManyPixels,
        GalleryFailure.providerTimeout => ShareImportFailure.providerTimeout,
        GalleryFailure.decodeFailed => ShareImportFailure.decodeFailed,
      });
    }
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
  }) : _recordReceipt = recordReceipt,
       _onFailure = onFailure,
       _channel = channel;

  final Future<void> Function(IosSharedResult) _recordReceipt;
  final void Function() _onFailure;
  final MethodChannel _channel;
  Future<void> _pending = Future<void>.value();

  Future<void> drain() {
    final run = _pending.then((_) => _drainOnce());
    _pending = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _drainOnce() async {
    final results = await readPending(channel: _channel, onInvalid: _onFailure);
    final acknowledged = <String>{};
    for (final result in results) {
      if (acknowledged.contains(result.eventKey)) continue;
      try {
        await _recordReceipt(result);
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
            !raw.trimLeft().toUpperCase().startsWith('WIFI:') &&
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
