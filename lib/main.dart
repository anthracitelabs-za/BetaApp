import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';

void main() {
  const fixtureMode = kDebugMode && bool.fromEnvironment('QRSCANNER_TEST_MODE');
  runApp(const ScannerApp(fixtureMode: fixtureMode));
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key, this.fixtureMode = false});

  final bool fixtureMode;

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
              TargetPlatform.android => const _AndroidScannerHome(),
              _ => const CameraPage(),
            },
    );
  }
}

class _AndroidScannerHome extends StatefulWidget {
  const _AndroidScannerHome();

  @override
  State<_AndroidScannerHome> createState() => _AndroidScannerHomeState();
}

class _AndroidScannerHomeState extends State<_AndroidScannerHome>
    with WidgetsBindingObserver {
  final _gallery = GalleryDecoder();
  late final _inbox = ShareInbox(
    decodeImage: _gallery.decode,
    onCaptures: _showCaptures,
    onFailure: _showImportFailure,
  );
  List<Capture>? _captures;
  Capture? _selected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    androidShareChannel.setMethodCallHandler((call) async {
      if (call.method == 'sharedImagesAvailable') await _drainInbox();
    });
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
      await _inbox.drain();
    } on PlatformException {
      _showImportFailure(ShareImportFailure.decodeFailed);
    } on MissingPluginException {
      _showImportFailure(ShareImportFailure.decodeFailed);
    }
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
    androidShareChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final captures = _captures;
    if (captures == null) return CameraPage(decodeImage: _gallery.decode);

    final selected = _selected;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToScanner();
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
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (selected != null) ...[
                    SelectableText(selected.raw),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() => _selected = null),
                      child: const Text('Back to codes'),
                    ),
                  ] else if (captures.isEmpty)
                    const Text('No codes found')
                  else
                    for (final capture in captures)
                      ListTile(
                        title: Text(
                          capture.raw,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(capture.format),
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
