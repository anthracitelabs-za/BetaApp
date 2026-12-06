import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:qrscanner/scanner/capture_port.dart';

enum GalleryFailure implements Exception {
  unsupportedImage,
  imageTooLarge,
  imageTooManyPixels,
  providerTimeout,
  analysisUnavailable,
  decodeFailed,
}

typedef GalleryPick = Future<GallerySelection?> Function();
typedef GalleryDecode = Future<List<Capture>> Function(File image);

class GallerySelection {
  const GallerySelection(this.file, {this.temporary = false});

  final File file;
  final bool temporary;

  Future<void> release() async {
    if (temporary && await file.exists()) await file.delete();
  }
}

Future<GallerySelection?> pickGalleryImage() => _readPicker(
  () => ImagePicker().pickImage(
    source: ImageSource.gallery,
    requestFullMetadata: false,
  ),
);

Future<GallerySelection?> recoverGalleryImage() => _readPicker(() async {
  final recovered = await ImagePicker().retrieveLostData();
  final exception = recovered.exception;
  if (exception != null) throw exception;
  return recovered.file;
});

Future<GallerySelection?> _readPicker(Future<XFile?> Function() read) async {
  try {
    final selected = await read();
    if (selected == null) return null;
    // The Android and iOS picker plugins return private copies.
    return GallerySelection(
      File(selected.path),
      temporary: Platform.isAndroid || Platform.isIOS,
    );
  } on PlatformException catch (error) {
    throw switch (error.code) {
      'image_too_large' => GalleryFailure.imageTooLarge,
      'image_provider_timeout' => GalleryFailure.providerTimeout,
      _ => GalleryFailure.decodeFailed,
    };
  } on MissingPluginException {
    throw GalleryFailure.decodeFailed;
  }
}

class GalleryDecoder {
  GalleryDecoder({
    Future<BarcodeCapture?> Function(String path)? analyzeImage,
    Future<Directory> Function()? temporaryDirectory,
    Duration analysisTimeout = const Duration(seconds: 30),
  }) : _analysisTimeout = analysisTimeout,
       _analyzeImage = analyzeImage ?? _analyzeNativeImage,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  static const _maxBytes = 10 * 1024 * 1024;
  static const _maxPixels = 25000000;
  static const _stagingPrefix = 'qrscanner-gallery-';
  static String get _processPrefix => '$_stagingPrefix$pid-';
  static const _heicBrands = {
    'heic',
    'heix',
    'hevc',
    'hevx',
    'heim',
    'heis',
    'hevm',
    'hevs',
  };
  final Future<BarcodeCapture?> Function(String path) _analyzeImage;
  final Future<Directory> Function() _temporaryDirectory;
  final Duration _analysisTimeout;
  Future<void> _pending = Future<void>.value();
  bool _analysisPending = false;
  static bool _nativeAnalysisPending = false;

  static Future<BarcodeCapture?> _analyzeNativeImage(String path) async {
    // The plugin has a shared Android result handler and no cancellation API.
    if (_nativeAnalysisPending) throw GalleryFailure.analysisUnavailable;
    _nativeAnalysisPending = true;
    try {
      return await MobileScannerPlatform.instance.analyzeImage(path);
    } finally {
      _nativeAnalysisPending = false;
    }
  }

  /// Removes abandoned private analyzer copies after their retention window.
  Future<void> pruneStaging({DateTime? now}) async {
    final root = await _temporaryDirectory();
    if (!await root.exists()) return;
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(hours: 24));
    await for (final entry in root.list(followLinks: false)) {
      final name = path.basename(entry.path);
      if (entry is! Directory ||
          !name.startsWith(_stagingPrefix) ||
          name.startsWith(_processPrefix)) {
        continue;
      }
      try {
        // Only remove known staging contents; do not follow links or recurse.
        final contents = await entry.list(followLinks: false).toList();
        if (contents.isEmpty) {
          if ((await entry.stat()).modified.isBefore(cutoff)) {
            await entry.delete();
          }
        } else if (contents.length == 1 && contents.single is File) {
          final file = contents.single as File;
          const knownNames = {'selected.png', 'selected.jpg', 'selected.heic'};
          if (knownNames.contains(path.basename(file.path)) &&
              (await file.lastModified()).isBefore(cutoff)) {
            await file.delete();
            await entry.delete();
          }
        }
      } on FileSystemException {
        // Cache cleanup is best effort; a later launch can retry.
      }
    }
  }

  /// Reads the supplied file without taking ownership of it.
  Future<List<Capture>> decode(File image) {
    // The native image analyzer processes one request at a time.
    final next = _pending.then((_) => _decode(image));
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<List<Capture>> _decode(File image) async {
    try {
      if (_analysisPending) throw GalleryFailure.analysisUnavailable;
      final bytes = await _readBounded(image);
      final extension = _imageExtension(bytes);
      final size = await _imageSize(bytes);
      _analysisPending = true;
      // Bound the caller's wait, not the lifetime of the native operation.
      // The operation owns its private copy until it actually settles.
      return await _analyzeStaged(bytes, extension, size).timeout(
        _analysisTimeout,
        onTimeout: () => throw GalleryFailure.analysisUnavailable,
      );
    } on FileSystemException {
      throw GalleryFailure.decodeFailed;
    } on MissingPlatformDirectoryException {
      throw GalleryFailure.decodeFailed;
    } on MobileScannerBarcodeException {
      throw GalleryFailure.decodeFailed;
    } on PlatformException {
      throw GalleryFailure.decodeFailed;
    } on MissingPluginException {
      throw GalleryFailure.decodeFailed;
    } on UnsupportedError {
      throw GalleryFailure.decodeFailed;
    }
  }

  Future<List<Capture>> _analyzeStaged(
    Uint8List bytes,
    String extension,
    ui.Size size,
  ) async {
    try {
      final directory = await (await _temporaryDirectory()).createTemp(
        _processPrefix,
      );
      final staged = File(path.join(directory.path, 'selected.$extension'));
      try {
        await staged.writeAsBytes(bytes, flush: true);
        final result = await _analyzeImage(staged.path);
        return _uniqueCaptures(result, size);
      } finally {
        try {
          if (await staged.exists()) await staged.delete();
        } finally {
          await directory.delete();
        }
      }
    } finally {
      _analysisPending = false;
    }
  }

  static Future<Uint8List> _readBounded(File image) async {
    final stat = await image.stat();
    if (stat.type != FileSystemEntityType.file)
      throw GalleryFailure.decodeFailed;
    if (stat.size > _maxBytes) throw GalleryFailure.imageTooLarge;
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in image.openRead(0, _maxBytes + 1)) {
      buffer.add(chunk);
      if (buffer.length > _maxBytes) throw GalleryFailure.imageTooLarge;
    }
    return buffer.takeBytes();
  }

  static String _imageExtension(Uint8List bytes) {
    final header = ByteData.sublistView(bytes);
    if (bytes.length >= 8 &&
        header.getUint32(0) == 0x89504e47 &&
        header.getUint32(4) == 0x0d0a1a0a) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'jpg';
    }
    if (bytes.length >= 16 && header.getUint32(4) == 0x66747970) {
      final boxLength = header.getUint32(0);
      if (boxLength >= 16 && boxLength <= bytes.length) {
        if (_heicBrands.contains(String.fromCharCodes(bytes, 8, 12)))
          return 'heic';
        for (var offset = 16; offset + 4 <= boxLength; offset += 4) {
          if (_heicBrands.contains(
            String.fromCharCodes(bytes, offset, offset + 4),
          )) {
            return 'heic';
          }
        }
      }
    }
    throw GalleryFailure.unsupportedImage;
  }

  static Future<ui.Size> _imageSize(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final ui.ImageDescriptor descriptor;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
      } on Exception {
        throw GalleryFailure.decodeFailed;
      }
      try {
        final width = descriptor.width;
        final height = descriptor.height;
        if (width <= 0 || height <= 0) throw GalleryFailure.decodeFailed;
        if (width > _maxPixels ~/ height)
          throw GalleryFailure.imageTooManyPixels;
        return ui.Size(width.toDouble(), height.toDouble());
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  static List<Capture> _uniqueCaptures(
    BarcodeCapture? frame,
    ui.Size imageSize,
  ) {
    if (frame == null) return const [];
    final size = frame.size.isEmpty ? imageSize : frame.size;
    final seen = <(String, String, ui.Rect)>{};
    final captures = <Capture>[];
    for (final barcode in frame.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final format = barcode.format.name;
      ui.Rect? bounds;
      for (final corner in barcode.corners.where((corner) => corner.isFinite)) {
        final x = (corner.dx / size.width).clamp(0.0, 1.0);
        final y = (corner.dy / size.height).clamp(0.0, 1.0);
        final point = ui.Rect.fromLTRB(x, y, x, y);
        bounds = bounds?.expandToInclude(point) ?? point;
      }
      final box = bounds ?? ui.Rect.zero;
      if (seen.add((format, raw, box))) {
        captures.add(
          Capture(
            raw: raw,
            format: format,
            left: box.left,
            top: box.top,
            right: box.right,
            bottom: box.bottom,
          ),
        );
      }
    }
    return captures..sort(Capture.compareReadingOrder);
  }
}
