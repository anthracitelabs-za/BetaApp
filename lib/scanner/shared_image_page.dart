import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:qrscanner/scanner/result_page.dart';
import 'package:qrscanner/scanner/shared_image_flow_view_model.dart';

class SharedImagePage extends StatefulWidget {
  const SharedImagePage({
    super.key,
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
  State<SharedImagePage> createState() => _SharedImagePageState();
}

class _SharedImagePageState extends State<SharedImagePage>
    with WidgetsBindingObserver {
  final _gallery = GalleryDecoder();
  late final _decodeImage = widget.decodeImage ?? _gallery.decode;
  late final SharedImageFlowViewModel _flow;

  bool get _isAndroid => widget.platform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    final access = widget.access;
    _flow = SharedImageFlowViewModel(
      platform: widget.platform,
      decodeImage: _decodeImage,
      library: widget.library,
      hasAccess: () => access?.value ?? true,
      onImportFailure: _showImportFailure,
      onSaveFailure: _showSaveFailure,
    );
    widget.access?.addListener(_flow.accessChanged);
    WidgetsBinding.instance.addObserver(this);
    if (_isAndroid) {
      androidShareChannel.setMethodCallHandler((call) async {
        if (call.method == 'sharedImagesAvailable') await _flow.drain();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_flow.drain());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_flow.drain());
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
      ShareImportFailure.analysisUnavailable =>
        'Image analysis is busy or did not respond. Reopen the app to retry.',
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

  void _showSaveFailure() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the shared scan.')),
      );
    }
  }

  @override
  void dispose() {
    widget.access?.removeListener(_flow.accessChanged);
    WidgetsBinding.instance.removeObserver(this);
    if (_isAndroid) androidShareChannel.setMethodCallHandler(null);
    _flow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _flow,
    builder: (context, child) => _buildContent(_flow.snapshot),
  );

  Widget _buildContent(SharedImageFlowSnapshot snapshot) {
    final captures = snapshot.captures;
    if (captures == null || !snapshot.allowed) {
      return widget.scannerHome(_decodeImage);
    }

    final selected = snapshot.selected;
    final notices = [
      if (snapshot.previewFull)
        'Return to the scanner to review more shared images.',
      if (snapshot.olderResultsInLibrary)
        'Older shared results are in the Library.',
      if (captures.isEmpty) 'No codes found',
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selected == null) {
          _flow.clearResults();
        } else {
          _flow.clearSelection();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back to scanner',
            icon: const Icon(Icons.arrow_back),
            onPressed: _flow.clearResults,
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
                            snapshot.saved.contains(selected) ||
                                snapshot.saving.contains(selected)
                            ? null
                            : () => _flow.save(selected),
                        child: Text(
                          snapshot.saved.contains(selected)
                              ? 'Saved'
                              : 'Save to history',
                        ),
                      ),
                    FilledButton(
                      onPressed: _flow.clearSelection,
                      child: const Text('Back to codes'),
                    ),
                  ],
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: ListView.builder(
                      padding: const EdgeInsets.all(24),
                      itemCount: notices.length + captures.length,
                      itemBuilder: (context, index) {
                        if (index < notices.length) return Text(notices[index]);
                        final capture = captures[index - notices.length];
                        return ListTile(
                          title: Text(
                            capture.raw,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            normalizeBarcodeFormat(capture.format),
                          ),
                          onTap: () => _flow.select(capture),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
