import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/platform/code_actions.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';

class ResultPreview extends StatefulWidget {
  ResultPreview({
    super.key,
    required Capture capture,
    Future<bool> Function(Uri)? openLink,
    CodeActions? codeActions,
    this.footer = const [],
  }) : payload = parseCapture(capture),
       actions = codeActions ?? CodeActions(openLink: openLink);

  final ParsedPayload payload;
  final CodeActions actions;
  final List<Widget> footer;

  @override
  State<ResultPreview> createState() => _ResultPreviewState();
}

class _ResultPreviewState extends State<ResultPreview> {
  ActionStatus? _status;
  ActionChoice? _busy;
  int _request = 0;

  @override
  void didUpdateWidget(ResultPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.payload.raw != widget.payload.raw ||
        oldWidget.payload.format != widget.payload.format) {
      _request++;
      _status = null;
      _busy = null;
    }
  }

  Future<void> _perform(ActionChoice choice) async {
    if (_busy != null) return;
    final request = ++_request;
    setState(() {
      _busy = choice;
      if (choice != ActionChoice.wifiSettings) _status = null;
    });
    final status = await widget.actions.perform(widget.payload, choice);
    if (!mounted || request != _request) return;
    setState(() {
      _busy = null;
      if (choice != ActionChoice.wifiSettings ||
          status != ActionStatus.completed) {
        _status = status;
      }
    });
  }

  Future<void> _copy(String text) async {
    var copied = false;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      copied = true;
    } on PlatformException {
      // Keep the result available when the OS denies clipboard access.
    } on MissingPluginException {
      // The platform may provide no clipboard.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(copied ? 'Copied' : 'Could not copy the result.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final payload = widget.payload;
    final choice = widget.actions.choiceFor(payload);
    final status = _status;
    final showFallback = status != null && status != ActionStatus.completed;
    final wifi = choice == ActionChoice.wifi;
    final copyText = !payload.isSensitive
        ? payload.raw
        : wifi
        ? payload.display
        : null;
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
            if (payload.isSensitive)
              Text(payload.raw, style: theme.textTheme.bodyLarge)
            else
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
            if (showFallback) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(_fallback(status, wifi: wifi), style: helperStyle),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (choice != null)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: _busy == null
                        ? () => unawaited(_perform(choice))
                        : null,
                    child: Text(_label(choice, payload.kind)),
                  ),
                if (showFallback && wifi && widget.actions.canOpenWifiSettings)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: _busy == null
                        ? () => unawaited(_perform(ActionChoice.wifiSettings))
                        : null,
                    child: const Text('Open Wi-Fi settings'),
                  ),
                if (copyText != null)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => unawaited(_copy(copyText)),
                    child: Text(wifi ? 'Copy network name' : 'Copy'),
                  ),
                ...widget.footer,
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _label(ActionChoice choice, PayloadKind kind) => switch (choice) {
    ActionChoice.open => 'Open',
    ActionChoice.search => switch (kind) {
      PayloadKind.isbn => 'Search ISBN',
      PayloadKind.product => 'Compare prices',
      _ => 'Search coupon',
    },
    ActionChoice.maps => 'Open in maps',
    ActionChoice.dial => 'Open dialer',
    ActionChoice.sms => 'Compose message',
    ActionChoice.email => 'Compose email',
    ActionChoice.contact => 'Add contact',
    ActionChoice.calendar => 'Add event',
    ActionChoice.wifi => 'Join Wi-Fi',
    ActionChoice.wifiSettings => 'Open Wi-Fi settings',
  };

  String _fallback(ActionStatus status, {required bool wifi}) {
    if (wifi)
      return 'Wi-Fi setup did not complete. You can select this network in device settings.';
    final message = switch (status) {
      ActionStatus.denied => 'The action was canceled or denied.',
      ActionStatus.unsupported => 'This action is unavailable on this device.',
      ActionStatus.failed => 'Could not complete the action.',
      ActionStatus.completed => '',
    };
    return '$message You can copy the result.';
  }
}
