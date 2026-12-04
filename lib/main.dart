import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/scanner/camera_page.dart';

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
          : const CameraPage(),
    );
  }
}
