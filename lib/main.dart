import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/create/qr_page.dart';
import 'package:qrscanner/library/library_page.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';
import 'package:qrscanner/theme/scanner_theme.dart';

void main() {
  const fixtureMode = kDebugMode && bool.fromEnvironment('QRSCANNER_TEST_MODE');
  runApp(const ScannerApp(fixtureMode: fixtureMode));
}

class ScannerApp extends StatefulWidget {
  const ScannerApp({
    super.key,
    this.fixtureMode = false,
    this.cameraBuilder,
    this.library,
  });

  final bool fixtureMode;
  final WidgetBuilder? cameraBuilder;
  final LibraryRepository? library;

  @override
  State<ScannerApp> createState() => _ScannerAppState();
}

class _ScannerAppState extends State<ScannerApp> {
  late final _library = widget.library ?? LibraryRepository();
  LibraryPreferences _preferences = const LibraryPreferences();

  @override
  void initState() {
    super.initState();
    if (widget.library != null ||
        (!widget.fixtureMode && widget.cameraBuilder == null)) {
      unawaited(_restorePreferences());
    }
  }

  Future<void> _restorePreferences() async {
    try {
      _applyPreferences(await _library.readPreferences());
    } catch (_) {
      // Defaults keep the scanner usable and history off without storage.
    }
  }

  void _applyPreferences(LibraryPreferences preferences) {
    if (mounted) setState(() => _preferences = preferences);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter QR Scanner',
      theme: scannerTheme(Brightness.light, _preferences.accent),
      darkTheme: scannerTheme(Brightness.dark, _preferences.accent),
      themeMode: scannerThemeMode(_preferences.appearance),
      home: widget.fixtureMode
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
                cameraBuilder: widget.cameraBuilder,
                library: _library,
                preferences: _preferences,
                onPreferences: _applyPreferences,
              ),
              _ => _ScannerHome(
                cameraBuilder: widget.cameraBuilder,
                library: _library,
                preferences: _preferences,
                onPreferences: _applyPreferences,
              ),
            },
    );
  }
}

class _ScannerHome extends StatefulWidget {
  const _ScannerHome({
    this.cameraBuilder,
    this.decodeImage,
    required this.library,
    required this.preferences,
    required this.onPreferences,
  });

  final WidgetBuilder? cameraBuilder;
  final GalleryDecode? decodeImage;
  final LibraryRepository library;
  final LibraryPreferences preferences;
  final ValueChanged<LibraryPreferences> onPreferences;

  @override
  State<_ScannerHome> createState() => _ScannerHomeState();
}

class _ScannerHomeState extends State<_ScannerHome> {
  bool _openingPage = false;

  Future<void> _open(Widget page) async {
    if (_openingPage) return;
    setState(() => _openingPage = true);
    try {
      await Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => page));
    } finally {
      if (mounted) setState(() => _openingPage = false);
    }
  }

  Future<void> _recordScan(Capture capture) async {
    try {
      await widget.library.recordCamera(capture);
    } catch (_) {
      if (mounted && !_openingPage && widget.preferences.historyEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the scan to history.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Unmount the capture view while another route is open.
      body: _openingPage
          ? const SizedBox.shrink()
          : widget.cameraBuilder?.call(context) ??
                CameraPage(
                  capturePort: _LibraryCapturePort(_recordScan),
                  decodeImage: widget.decodeImage,
                ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Create QR code',
                icon: const Icon(Icons.qr_code),
                onPressed: _openingPage ? null : () => _open(const QrPage()),
              ),
              IconButton(
                tooltip: 'Library',
                icon: const Icon(Icons.history),
                onPressed: _openingPage
                    ? null
                    : () => _open(LibraryPage(repository: widget.library)),
              ),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _openingPage
                    ? null
                    : () => _open(
                        LibrarySettingsPage(
                          repository: widget.library,
                          preferences: widget.preferences,
                          onPreferences: widget.onPreferences,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryCapturePort extends MobileCapturePort {
  _LibraryCapturePort(this._record);

  final Future<void> Function(Capture) _record;
  bool _armed = false;

  @override
  Future<void> start() async {
    await super.start();
    _armed = true;
  }

  @override
  Future<void> stop() {
    _armed = false;
    return super.stop();
  }

  @override
  Stream<List<Capture>> get captures => super.captures.map((frame) {
    if (_armed && frame.isNotEmpty) {
      // CameraPage accepts the first code and stops the port for each scan.
      _armed = false;
      unawaited(_record(frame.first));
    }
    return frame;
  });
}

class _SharedScannerHome extends StatefulWidget {
  const _SharedScannerHome({
    required this.platform,
    this.cameraBuilder,
    required this.library,
    required this.preferences,
    required this.onPreferences,
  });

  final TargetPlatform platform;
  final WidgetBuilder? cameraBuilder;
  final LibraryRepository library;
  final LibraryPreferences preferences;
  final ValueChanged<LibraryPreferences> onPreferences;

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
  final _originKeys = <Capture, String>{};
  final _saved = <Capture>{};
  final _saving = <Capture>{};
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
    final results = await IosShareInbox.readPending(
      onInvalid: () => _showImportFailure(ShareImportFailure.decodeFailed),
    );
    if (!mounted) return;
    final captures = <Capture>[];
    for (final result in results) {
      if (!_previewedIosResults.add(result.eventKey)) continue;
      for (final (index, capture) in result.captures.indexed) {
        _originKeys[capture] = 'ios-share:${result.eventKey}:$index';
        captures.add(capture);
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
      ShareImportFailure.providerTimeout =>
        'The image provider did not respond. Share the image again.',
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
      _originKeys.clear();
      _saved.clear();
    });
  }

  Future<void> _saveShared(Capture capture) async {
    if (!_saving.add(capture)) return;
    setState(() {});
    try {
      final saved = await widget.library.saveExplicit(
        capture,
        source: HistorySource.share,
        originKey: _originKeys[capture],
      );
      if (mounted && saved != null && (_captures?.contains(capture) ?? false)) {
        setState(() => _saved.add(capture));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the shared scan.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving.remove(capture));
    }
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
      return _ScannerHome(
        cameraBuilder: widget.cameraBuilder,
        decodeImage: _gallery.decode,
        library: widget.library,
        preferences: widget.preferences,
        onPreferences: widget.onPreferences,
      );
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
                    if (!parseCapture(selected).isSensitive)
                      OutlinedButton(
                        onPressed:
                            _saved.contains(selected) ||
                                _saving.contains(selected)
                            ? null
                            : () => _saveShared(selected),
                        child: Text(
                          _saved.contains(selected)
                              ? 'Saved'
                              : 'Save to history',
                        ),
                      ),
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
