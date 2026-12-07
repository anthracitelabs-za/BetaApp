import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/batch/batch_page.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/create/qr_page.dart';
import 'package:qrscanner/library/library_page.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';

class ScannerHome extends StatefulWidget {
  const ScannerHome({
    super.key,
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
  State<ScannerHome> createState() => _ScannerHomeState();
}

class _ScannerHomeState extends State<ScannerHome> {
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
