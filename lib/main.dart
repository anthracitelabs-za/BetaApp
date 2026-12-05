import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';

void main() {
  const fixtureMode = kDebugMode && bool.fromEnvironment('QRSCANNER_TEST_MODE');
  runApp(const ScannerApp(fixtureMode: fixtureMode));
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key, this.fixtureMode = false, this.cameraBuilder});

  final bool fixtureMode;
  final WidgetBuilder? cameraBuilder;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter QR Scanner',
      home: fixtureMode
          ? Scaffold(
              appBar: AppBar(title: const Text('Scanner')),
              body: const SafeArea(
                child: Center(child: Text('Camera preview')),
              ),
            )
          : switch (defaultTargetPlatform) {
              TargetPlatform.android ||
              TargetPlatform.iOS => _SharedScannerHome(
                platform: defaultTargetPlatform,
                cameraBuilder: cameraBuilder,
              ),
              _ => cameraBuilder?.call(context) ?? const CameraPage(),
            },
    );
  }
}

class _SharedScannerHome extends StatefulWidget {
  const _SharedScannerHome({required this.platform, this.cameraBuilder});

  final TargetPlatform platform;
  final WidgetBuilder? cameraBuilder;

  @override
  State<_SharedScannerHome> createState() => _SharedScannerHomeState();
}

class _SharedScannerHomeState extends State<_SharedScannerHome>
    with WidgetsBindingObserver {
  final _gallery = GalleryDecoder();
  late final _inbox = ShareInbox(
    decodeImage: _gallery.decode,
    onCaptures: _showCaptures,
    onFailure: _showImportFailure,
  );
  final _previewedIosResults = <String>{};
  List<Capture>? _captures;
  Capture? _selected;

  bool get _isAndroid => widget.platform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_isAndroid) {
      androidShareChannel.setMethodCallHandler((call) async {
        if (call.method == 'sharedImagesAvailable') await _drainInbox();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_drainInbox());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_drainInbox());
  }

  Future<void> _drainInbox() async {
    try {
      if (_isAndroid) {
        await _inbox.drain();
      } else {
        await _previewIosResults();
      }
    } on PlatformException {
      _showImportFailure(ShareImportFailure.decodeFailed);
    } on MissingPluginException {
      _showImportFailure(ShareImportFailure.decodeFailed);
    }
  }

  Future<void> _previewIosResults() async {
    const channel = MethodChannel('dev.scanner.qrscanner/share');
    final tickets = await channel.invokeListMethod<Object?>(
      'takeSharedResults',
    );
    if (!mounted || tickets == null) return;
    // Preview is read-only. The library will record durable receipts before
    // acknowledging native results.
    final captures = <Capture>[];
    for (final ticket in tickets) {
      if (ticket
          case {
            'eventKey': final String key,
            'captures': final List<Object?> codes,
          }
          when key.isNotEmpty && !_previewedIosResults.contains(key)) {
        final result = [
          for (final item in codes)
            if (item
                case {'raw': final String raw, 'format': final String format}
                when raw.isNotEmpty &&
                    format.isNotEmpty &&
                    !raw.trimLeft().toUpperCase().startsWith('WIFI:'))
              Capture(raw: raw, format: format),
        ];
        if (result.length != codes.length || result.isEmpty) {
          _showImportFailure(ShareImportFailure.decodeFailed);
          continue;
        }
        _previewedIosResults.add(key);
        captures.addAll(result);
      }
    }
    if (captures.isNotEmpty) _showCaptures(captures);
  }

  void _showCaptures(List<Capture> captures) {
    if (mounted) setState(() => _captures = [...?_captures, ...captures]);
  }

  void _showImportFailure(ShareImportFailure failure) {
    if (!mounted) return;
    final message = switch (failure) {
      ShareImportFailure.unsupportedScheme =>
        'Share an image from its photo or files app.',
      ShareImportFailure.expiredAccess =>
        'Image access expired. Share it again.',
      ShareImportFailure.imageTooLarge => 'Share images no larger than 10 MiB.',
      ShareImportFailure.imageTooManyPixels =>
        'Share images no larger than 25 megapixels.',
      ShareImportFailure.unsupportedImage =>
        'Share a PNG, JPEG, or supported HEIC image.',
      ShareImportFailure.tooManyImages => 'Share up to 10 images at a time.',
      ShareImportFailure.inboxFull =>
        'The scanner is busy importing images. Try again shortly.',
      ShareImportFailure.decodeFailed => 'Could not import the shared image.',
    };
    // A cold-start intent can finish before the home scaffold has registered.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _backToScanner() {
    setState(() {
      _captures = null;
      _selected = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_isAndroid) androidShareChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final captures = _captures;
    if (captures == null) {
      return widget.cameraBuilder?.call(context) ??
          CameraPage(decodeImage: _gallery.decode);
    }

    final selected = _selected;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selected == null) {
          _backToScanner();
        } else {
          setState(() => _selected = null);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back to scanner',
            icon: const Icon(Icons.arrow_back),
            onPressed: _backToScanner,
          ),
          title: const Text('Shared images'),
        ),
        body: SafeArea(
          child: selected != null
              ? ResultPreview(
                  capture: selected,
                  footer: [
                    FilledButton(
                      onPressed: () => setState(() => _selected = null),
                      child: const Text('Back to codes'),
                    ),
                  ],
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        if (captures.isEmpty)
                          const Text('No codes found')
                        else
                          for (final capture in captures)
                            ListTile(
                              title: Text(
                                capture.raw,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                normalizeBarcodeFormat(capture.format),
                              ),
                              onTap: () => setState(() => _selected = capture),
                            ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
