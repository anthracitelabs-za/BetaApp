import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/app/scanner_home.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/paywall_page.dart';
import 'package:qrscanner/billing/store_adapter.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/shared_image_page.dart';
import 'package:qrscanner/theme/scanner_theme.dart';

class ScannerApp extends StatefulWidget {
  const ScannerApp({
    super.key,
    this.fixtureMode = false,
    this.deviceTestMode = false,
    this.cameraBuilder,
    this.library,
    this.batches,
    this.entitlement,
    this.capturePort,
    this.pickImage,
    this.decodeImage,
  });

  final bool fixtureMode;
  final bool deviceTestMode;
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
      !(kDebugMode &&
          (widget.fixtureMode ||
              widget.deviceTestMode ||
              widget.cameraBuilder != null));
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
      unawaited(_pruneGalleryStaging());
    }
  }

  Future<void> _pruneGalleryStaging() async {
    try {
      await GalleryDecoder().pruneStaging();
    } catch (_) {
      // Cache cleanup must not prevent the scanner from opening.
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
    Widget scannerHome(GalleryDecode? decodeImage) => ScannerHome(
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
              TargetPlatform.android || TargetPlatform.iOS => SharedImagePage(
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
