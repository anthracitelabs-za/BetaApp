import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({
    super.key,
    this.capturePort,
    this.pickImage,
    this.decodeImage,
  });

  final CapturePort? capturePort;
  final GalleryPick? pickImage;
  final GalleryDecode? decodeImage;

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  late final CapturePort _port;
  late final Widget _preview;
  late final StreamSubscription<List<Capture>> _subscription;
  late final GalleryDecode _decodeImage =
      widget.decodeImage ?? GalleryDecoder().decode;
  Future<void> _cameraWork = Future<void>.value();
  Capture? _result;
  List<Capture>? _galleryResults;
  CaptureFailure? _failure;
  late bool _isForeground;
  bool _running = false;
  bool _closing = false;
  bool _importingImage = false;
  bool _torchEnabled = false;
  double _zoom = 0;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _isForeground = switch (binding.lifecycleState) {
      null || AppLifecycleState.resumed => true,
      _ => false,
    };
    final port = widget.capturePort ?? MobileCapturePort();
    _port = port;
    _preview = port is MobileCapturePort
        ? port.buildPreview()
        : const SizedBox.expand();
    _subscription = _port.captures.listen(
      _onCaptures,
      onError: (Object _) {
        if (_running && !_closing) _showFailure(CaptureFailure.unavailable);
      },
    );
    binding.addObserver(this);
    // The camera widget must attach to the controller before start.
    binding.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Platform.isAndroid && widget.pickImage == null) {
        unawaited(_openGallery(recoverGalleryImage));
      } else {
        _enqueue(_start);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _isForeground) return;
    _isForeground = foreground;
    _enqueue(foreground ? _start : _stop);
  }

  bool get _canCapture =>
      _isForeground &&
      !_importingImage &&
      _result == null &&
      _galleryResults == null &&
      _failure == null;

  void _enqueue(Future<void> Function() action) {
    // A permission prompt or a pending start can overlap a lifecycle change.
    _cameraWork = _cameraWork.then((_) async {
      if (_closing) return;
      try {
        await action();
      } on CaptureFailure catch (failure) {
        if (!_closing) _showFailure(failure);
      }
      if (mounted && !_closing) setState(() {});
    });
  }

  Future<void> _start() async {
    if (_canCapture && !_running) {
      await _port.start();
      _running = true;
    }
  }

  Future<void> _stop() async {
    if (!_running) return;
    _running = false;
    _torchEnabled = false;
    _zoom = 0;
    await _port.stop();
  }

  void _onCaptures(List<Capture> captures) {
    if (_closing || !_running || !_canCapture || captures.isEmpty) return;
    // Accept one code per scan. The gate closes before any subsequent frame
    // can be delivered, and Scan again opens it without retaining old payloads.
    setState(() => _result = captures.first);
    _enqueue(_stop);
  }

  void _showFailure(CaptureFailure failure) {
    setState(() => _failure = failure);
    if (_running) _enqueue(_stop);
  }

  void _retry() {
    setState(() => _failure = null);
    _enqueue(_start);
  }

  void _scanAgain() {
    setState(() {
      _result = null;
      _galleryResults = null;
    });
    _enqueue(_start);
  }

  Future<void> _openGallery(GalleryPick chooseImage) async {
    if (_importingImage) return;
    setState(() => _importingImage = true);
    _enqueue(_stop);
    GallerySelection? selected;
    try {
      await _cameraWork;
      if (!mounted) return;
      selected = await chooseImage();
      if (selected == null || !mounted) return;
      final captures = await _decodeImage(selected.file);
      if (!mounted) return;
      setState(() {
        _galleryResults = captures;
        _result = null;
      });
    } on GalleryFailure catch (failure) {
      _showGalleryFailure(failure);
    } finally {
      try {
        await selected?.release();
      } on FileSystemException {
        _showGalleryFailure(GalleryFailure.decodeFailed);
      }
      if (mounted) {
        setState(() => _importingImage = false);
        _enqueue(_start);
      }
    }
  }

  void _showGalleryFailure(GalleryFailure failure) {
    if (!mounted) return;
    final message = switch (failure) {
      GalleryFailure.unsupportedImage =>
        'Choose a PNG, JPEG, or supported HEIC image.',
      GalleryFailure.imageTooLarge => 'Choose an image no larger than 10 MiB.',
      GalleryFailure.imageTooManyPixels =>
        'Choose an image no larger than 25 megapixels.',
      GalleryFailure.providerTimeout =>
        'The image provider did not respond. Choose the image again.',
      GalleryFailure.decodeFailed => 'Could not read this image.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggleTorch() {
    _enqueue(() async {
      if (!_running || !_canCapture) return;
      final enabled = !_torchEnabled;
      await _port.setTorch(enabled);
      _torchEnabled = enabled;
    });
  }

  void _setZoom(double zoom) {
    _enqueue(() async {
      if (_running && _canCapture) await _port.setZoom(zoom);
    });
  }

  @override
  void dispose() {
    _closing = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription.cancel());
    unawaited(_releaseCamera());
    super.dispose();
  }

  Future<void> _releaseCamera() async {
    await _cameraWork;
    try {
      await _port.dispose();
    } on CaptureFailure {
      // A detached platform may no longer accept controller commands.
    }
  }

  @override
  Widget build(BuildContext context) {
    final showControls = _running && _canCapture;
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scanner'),
        actions: [
          IconButton(
            tooltip: 'Scan from image',
            icon: const Icon(Icons.photo_outlined),
            onPressed: _importingImage
                ? null
                : () => unawaited(
                    _openGallery(widget.pickImage ?? pickGalleryImage),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFF101622)),
                  _preview,
                  if (!showControls)
                    Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: result != null
                          ? ResultPreview(
                              capture: result,
                              footer: [
                                if (_galleryResults != null)
                                  FilledButton(
                                    onPressed: () =>
                                        setState(() => _result = null),
                                    child: const Text('Back to codes'),
                                  ),
                                FilledButton(
                                  onPressed: _importingImage
                                      ? null
                                      : _scanAgain,
                                  child: const Text('Scan again'),
                                ),
                              ],
                            )
                          : Center(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(24),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 640,
                                  ),
                                  child: _buildStatus(context),
                                ),
                              ),
                            ),
                    ),
                ],
              ),
            ),
            if (showControls)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: _torchEnabled
                          ? 'Turn torch off'
                          : 'Turn torch on',
                      isSelected: _torchEnabled,
                      onPressed: _port.hasTorch ? _toggleTorch : null,
                      icon: const Icon(Icons.flashlight_off_outlined),
                      selectedIcon: const Icon(Icons.flashlight_on),
                    ),
                    const SizedBox(width: 8),
                    const Text('Zoom'),
                    Expanded(
                      child: Semantics(
                        label: 'Camera zoom',
                        child: Slider(
                          value: _zoom,
                          onChanged: (value) => setState(() => _zoom = value),
                          onChangeEnd: _setZoom,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatus(BuildContext context) {
    if (_galleryResults case final captures?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            captures.isEmpty ? 'No codes found' : 'Codes in image',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          for (final capture in captures)
            ListTile(
              title: Text(
                capture.raw,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(normalizeBarcodeFormat(capture.format)),
              onTap: () => setState(() => _result = capture),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _importingImage ? null : _scanAgain,
            child: const Text('Scan again'),
          ),
        ],
      );
    }
    if (_importingImage) {
      return const Text('Importing image…', textAlign: TextAlign.center);
    }
    if (_failure case final failure?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(switch (failure) {
            CaptureFailure.permissionDenied => 'Camera access is required to scan. Allow access in your device settings.',
            CaptureFailure.unavailable => 'The camera is unavailable.',
          }, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: _retry, child: const Text('Retry camera')),
        ],
      );
    }
    return Text(
      _isForeground ? 'Starting camera…' : 'Camera paused',
      textAlign: TextAlign.center,
    );
  }
}
