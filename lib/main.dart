import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/batch/batch_page.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/paywall_page.dart';
import 'package:qrscanner/billing/store_adapter.dart';
import 'package:qrscanner/create/qr_page.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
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
    this.batches,
    this.entitlement,
    this.capturePort,
    this.pickImage,
    this.decodeImage,
  });

  final bool fixtureMode;
  final WidgetBuilder? cameraBuilder;
  final LibraryRepository? library;
  final BatchRepository? batches;
  final EntitlementController? entitlement;
  final CapturePort Function()? capturePort;
  final GalleryPick? pickImage;
  final GalleryDecode? decodeImage;

  @override
  State<ScannerApp> createState() => _ScannerAppState();
}

class _ScannerAppState extends State<ScannerApp> {
  late final _library = widget.library ?? LibraryRepository();
  late final _batches = widget.batches ?? BatchRepository();
  late final _entitlement =
      widget.entitlement ?? EntitlementController(store: RevenueCatStore());
  LibraryPreferences _preferences = const LibraryPreferences();

  bool get _fixtureShell =>
      kDebugMode &&
      widget.fixtureMode &&
      widget.cameraBuilder == null &&
      widget.capturePort == null &&
      widget.entitlement == null;
  bool get _gated =>
      widget.entitlement != null ||
      !(kDebugMode && (widget.fixtureMode || widget.cameraBuilder != null));
  ValueListenable<bool>? get _access => _gated ? _entitlement : null;

  @override
  void initState() {
    super.initState();
    if (widget.library != null ||
        (!widget.fixtureMode && widget.cameraBuilder == null)) {
      unawaited(_restorePreferences());
    }
    if (_gated) unawaited(_entitlement.start());
    if (widget.cameraBuilder == null && !widget.fixtureMode) {
      unawaited(_pruneExports());
    }
  }

  Future<void> _pruneExports() async {
    try {
      await ScanExchange().pruneExports();
    } catch (_) {
      // The next export also retries cleanup if storage is unavailable.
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
  void dispose() {
    if (_gated && widget.entitlement == null) {
      final store = _entitlement.store;
      _entitlement.dispose();
      if (store is RevenueCatStore) store.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget scannerHome(GalleryDecode? decodeImage) => _ScannerHome(
      cameraBuilder: widget.cameraBuilder,
      library: _library,
      batches: _batches,
      preferences: _preferences,
      onPreferences: _applyPreferences,
      access: _access,
      paywall: _gated ? () => PaywallPage(entitlement: _entitlement) : null,
      capturePort: widget.capturePort,
      pickImage: widget.pickImage,
      decodeImage: decodeImage,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter QR Scanner',
      theme: scannerTheme(Brightness.light, _preferences.accent),
      darkTheme: scannerTheme(Brightness.dark, _preferences.accent),
      themeMode: scannerThemeMode(_preferences.appearance),
      home: _fixtureShell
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
                scannerHome: scannerHome,
                library: _library,
                decodeImage: widget.decodeImage,
                access: _access,
              ),
              _ => scannerHome(widget.decodeImage),
            },
    );
  }
}

class _ScannerHome extends StatefulWidget {
  const _ScannerHome({
    this.cameraBuilder,
    this.capturePort,
    this.pickImage,
    this.decodeImage,
    required this.library,
    required this.batches,
    required this.preferences,
    required this.onPreferences,
    required this.access,
    required this.paywall,
  });

  final WidgetBuilder? cameraBuilder;
  final CapturePort Function()? capturePort;
  final GalleryPick? pickImage;
  final GalleryDecode? decodeImage;
  final LibraryRepository library;
  final BatchRepository batches;
  final LibraryPreferences preferences;
  final ValueChanged<LibraryPreferences> onPreferences;
  final ValueListenable<bool>? access;
  final Widget Function()? paywall;

  @override
  State<_ScannerHome> createState() => _ScannerHomeState();
}

class _ScannerHomeState extends State<_ScannerHome> {
  bool _openingPage = false;
  bool get _allowed => widget.access?.value ?? true;

  Future<void> _open(Widget page, {bool requiresAccess = false}) async {
    if (_openingPage || (requiresAccess && !_allowed)) return;
    setState(() => _openingPage = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) {
            final access = widget.access;
            if (requiresAccess && access != null) {
              return ValueListenableBuilder(
                valueListenable: access,
                builder: (_, allowed, child) => allowed
                    ? child!
                    : Scaffold(
                        appBar: AppBar(
                          title: const Text('Full access required'),
                        ),
                        body: const Center(
                          child: Text('Open Subscription to restore access.'),
                        ),
                      ),
                child: page,
              );
            }
            return page;
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _openingPage = false);
    }
  }

  Future<void> _recordScan(Capture capture) async {
    if (!_allowed) return;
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
    if (widget.access case final access?) {
      return ValueListenableBuilder(
        valueListenable: access,
        builder: (context, allowed, _) => _buildHome(context, allowed),
      );
    }
    return _buildHome(context, true);
  }

  Widget _buildHome(BuildContext context, bool allowed) {
    return Scaffold(
      // Unmount the capture view while another route is open.
      body: _openingPage
          ? const SizedBox.shrink()
          : allowed
          ? widget.cameraBuilder?.call(context) ??
                _ScannerCamera(
                  capturePort: widget.capturePort,
                  onCapture: (capture) => unawaited(_recordScan(capture)),
                  pickImage: widget.pickImage,
                  decodeImage: widget.decodeImage,
                )
          : _lockedScanner(),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            alignment: WrapAlignment.end,
            children: [
              IconButton(
                tooltip: 'Create QR code',
                icon: const Icon(Icons.qr_code),
                onPressed: _openingPage || !allowed
                    ? null
                    : () => _open(const QrPage(), requiresAccess: true),
              ),
              IconButton(
                tooltip: 'Library',
                icon: const Icon(Icons.history),
                onPressed: _openingPage
                    ? null
                    : () => _open(
                        LibraryPage(
                          repository: widget.library,
                          access: widget.access,
                        ),
                      ),
              ),
              IconButton(
                tooltip: 'Batches',
                icon: const Icon(Icons.inventory_2_outlined),
                onPressed: _openingPage
                    ? null
                    : () => _open(
                        BatchPage(
                          repository: widget.batches,
                          access: widget.access,
                          capturePort: widget.capturePort,
                        ),
                      ),
              ),
              if (widget.paywall case final paywall?)
                IconButton(
                  tooltip: 'Subscription',
                  icon: const Icon(Icons.workspace_premium_outlined),
                  onPressed: _openingPage ? null : () => _open(paywall()),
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

  Widget _lockedScanner() => Scaffold(
    appBar: AppBar(title: const Text('Scanner')),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Full access is required to scan and create codes.',
                textAlign: TextAlign.center,
              ),
              if (widget.paywall case final paywall?) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => _open(paywall()),
                  child: const Text('View plans'),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _ScannerCamera extends StatefulWidget {
  const _ScannerCamera({
    required this.capturePort,
    required this.onCapture,
    required this.pickImage,
    required this.decodeImage,
  });

  final CapturePort Function()? capturePort;
  final ValueChanged<Capture> onCapture;
  final GalleryPick? pickImage;
  final GalleryDecode? decodeImage;

  @override
  State<_ScannerCamera> createState() => _ScannerCameraState();
}

class _ScannerCameraState extends State<_ScannerCamera> {
  late final _port = widget.capturePort?.call();

  @override
  Widget build(BuildContext context) => CameraPage(
    capturePort: _port,
    onCapture: widget.onCapture,
    pickImage: widget.pickImage,
    decodeImage: widget.decodeImage,
  );
}

class _SharedScannerHome extends StatefulWidget {
  const _SharedScannerHome({
    required this.platform,
    required this.scannerHome,
    required this.library,
    required this.decodeImage,
    required this.access,
  });

  final TargetPlatform platform;
  final Widget Function(GalleryDecode?) scannerHome;
  final LibraryRepository library;
  final GalleryDecode? decodeImage;
  final ValueListenable<bool>? access;

  @override
  State<_SharedScannerHome> createState() => _SharedScannerHomeState();
}

class _SharedScannerHomeState extends State<_SharedScannerHome>
    with WidgetsBindingObserver {
  final _gallery = GalleryDecoder();
  late final _decodeImage = widget.decodeImage ?? _gallery.decode;
  late final _inbox = ShareInbox(
    decodeImage: _decodeImage,
    onCaptures: _showCaptures,
    onFailure: _showImportFailure,
    access: () => _allowed,
  );
  final _previewedIosResults = <String>{};
  final _originKeys = <Capture, String>{};
  final _saved = <Capture>{};
  final _saving = <Capture>{};
  List<Capture>? _captures;
  Capture? _selected;

  bool get _isAndroid => widget.platform == TargetPlatform.android;
  bool get _allowed => widget.access?.value ?? true;
  late bool _previousAccess;

  @override
  void initState() {
    super.initState();
    _previousAccess = _allowed;
    widget.access?.addListener(_accessChanged);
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

  void _accessChanged() {
    final allowed = _allowed;
    if (_previousAccess == allowed || !mounted) return;
    setState(() => _previousAccess = allowed);
    if (allowed) unawaited(_drainInbox());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_drainInbox());
  }

  Future<void> _drainInbox() async {
    if (!_allowed || !mounted) return;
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
    if (!mounted || !_allowed) return;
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
    if (!_allowed || !_saving.add(capture)) return;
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
    widget.access?.removeListener(_accessChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (_isAndroid) androidShareChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final captures = _captures;
    if (captures == null || !_allowed) {
      return widget.scannerHome(_decodeImage);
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
