import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:url_launcher/url_launcher.dart';

class ResultPreview extends StatelessWidget {
  ResultPreview({
    super.key,
    required Capture capture,
    this.openLink = _openInBrowser,
    this.footer = const [],
  }) : payload = parseCapture(capture);

  final ParsedPayload payload;
  final Future<bool> Function(Uri) openLink;
  final List<Widget> footer;

  static Future<bool> _openInBrowser(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  Future<void> _open(BuildContext context, Uri uri) async {
    var opened = false;
    try {
      opened = await openLink(uri);
    } on PlatformException {
      // The OS can reject a launch even for a valid URL.
    } on MissingPluginException {
      // Keep the original link available for copying.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open the link. You can copy it.'),
        ),
      );
    }
  }

  Future<void> _copy(BuildContext context) async {
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: payload.raw));
      copied = true;
    } on PlatformException {
      // Keep the result available when the OS denies clipboard access.
    } on MissingPluginException {
      // The platform may provide no clipboard.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(copied ? 'Copied' : 'Could not copy the result.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final isWeb = payload.kind == PayloadKind.web;
    final resultType = switch (payload.kind) {
      PayloadKind.web => 'Encoded host',
      PayloadKind.product => 'Product barcode',
      PayloadKind.isbn => 'ISBN',
      PayloadKind.contact => 'Contact',
      PayloadKind.calendar => 'Calendar event',
      PayloadKind.email => 'Email',
      PayloadKind.sms => 'Text message',
      PayloadKind.phone => 'Phone number',
      PayloadKind.location => 'Location',
      PayloadKind.wifi => 'Wi-Fi network',
      PayloadKind.text => null,
    };
    final helperStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      height: 20 / 14,
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Scan result',
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 22,
                height: 28 / 22,
              ),
            ),
            if (resultType != null) ...[
              const SizedBox(height: 16),
              Text(resultType, style: helperStyle),
              if (payload.display != payload.raw)
                Text(
                  payload.display,
                  textDirection: isWeb ? TextDirection.ltr : null,
                ),
            ],
            const SizedBox(height: 16),
            SelectableText(
              payload.raw,
              textDirection: isWeb ? TextDirection.ltr : null,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 16,
                height: 24 / 16,
              ),
            ),
            for (final cue in payload.localCues) ...[
              const SizedBox(height: 8),
              Text(
                switch (cue) {
                  LinkCue.unencrypted => 'This link uses unencrypted HTTP.',
                  LinkCue.userInfo =>
                    'This link contains user information before the host.',
                  LinkCue.punycode => 'This host uses punycode.',
                  LinkCue.ipAddress => 'This host is an IP address.',
                  LinkCue.shortened => 'This host is a known URL shortener.',
                },
                style: helperStyle?.copyWith(
                  color: dark
                      ? const Color(0xFFFFD481)
                      : const Color(0xFF825100),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (payload.action case OpenLink(:final uri))
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => unawaited(_open(context, uri)),
                    child: const Text('Open'),
                  ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => unawaited(_copy(context)),
                  child: const Text('Copy'),
                ),
                ...footer,
              ],
            ),
          ],
        ),
      ),
    );
  }
}
