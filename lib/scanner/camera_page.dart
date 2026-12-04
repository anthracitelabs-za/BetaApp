import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/scanner/capture_port.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({super.key, this.capturePort});

  final CapturePort? capturePort;

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with WidgetsBindingObserver {
  late final CapturePort _port;
  late final Widget _preview;
  late final StreamSubscription<List<Capture>> _subscription;
  Future<void> _cameraWork = Future<void>.value();
  Capture? _result;
  CaptureFailure? _failure;
  late bool _isForeground;
  bool _running = false;
  bool _closing = false;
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
      if (mounted) _enqueue(_start);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _isForeground) return;
    _isForeground = foreground;
    _enqueue(foreground ? _start : _stop);
  }

  bool get _canCapture => _isForeground && _result == null && _failure == null;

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
    setState(() => _result = null);
    _enqueue(_start);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Scanner')),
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
                    ColoredBox(
                      color: Theme.of(context).colorScheme.surface,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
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
    if (_result case final result?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Scan result', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SelectableText(result.raw, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: _scanAgain, child: const Text('Scan again')),
        ],
      );
    }
    return Text(
      _isForeground ? 'Starting camera…' : 'Camera paused',
      textAlign: TextAlign.center,
    );
  }
}
