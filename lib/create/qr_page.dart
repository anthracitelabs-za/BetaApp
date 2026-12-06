import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/create/qr_maker.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:share_plus/share_plus.dart';

typedef ShareQr = Future<void> Function(QrArtifact artifact, Rect? origin);

class QrPage extends StatefulWidget {
  const QrPage({
    super.key,
    this.readClipboard = _readClipboard,
    this.save = saveCreatedCode,
    this.share = _share,
  });

  final Future<String?> Function() readClipboard;
  final SaveCreatedCode save;
  final ShareQr share;

  static Future<String?> _readClipboard() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;

  static Future<void> _share(QrArtifact artifact, Rect? origin) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(await artifact.toPng(), mimeType: 'image/png')],
        fileNameOverrides: const ['qr-code.png'],
        sharePositionOrigin: origin,
      ),
    );
  }

  @override
  State<QrPage> createState() => _QrPageState();
}

const _kindLabels = {
  PayloadKind.text: 'Text',
  PayloadKind.web: 'Website',
  PayloadKind.phone: 'Phone',
  PayloadKind.sms: 'SMS',
  PayloadKind.email: 'Email',
  PayloadKind.location: 'Location',
  PayloadKind.wifi: 'Wi-Fi',
  PayloadKind.contact: 'Contact',
  PayloadKind.calendar: 'Calendar event',
};

const _fields = {
  PayloadKind.text: {'text': 'Text to encode'},
  PayloadKind.web: {'url': 'Website URL'},
  PayloadKind.phone: {'phone': 'Phone number'},
  PayloadKind.sms: {'phone': 'Phone number', 'body': 'Message (optional)'},
  PayloadKind.email: {
    'email': 'Email address',
    'subject': 'Subject (optional)',
    'body': 'Message (optional)',
  },
  PayloadKind.location: {'latitude': 'Latitude', 'longitude': 'Longitude'},
  PayloadKind.wifi: {'ssid': 'Network name', 'password': 'Password'},
  PayloadKind.contact: {
    'name': 'Name',
    'phone': 'Phone number (optional)',
    'email': 'Email address (optional)',
  },
  PayloadKind.calendar: {
    'name': 'Event title',
    'start': 'Start (UTC)',
    'end': 'End (UTC)',
  },
};

class _QrPageState extends State<QrPage> {
  final _controllers = <String, TextEditingController>{};
  final _foreground = TextEditingController(text: '#000000');
  final _background = TextEditingController(text: '#FFFFFF');
  PayloadKind _kind = PayloadKind.text;
  String? _pasteField;
  String _security = 'WPA';
  bool _hidden = false;
  bool _busy = false;
  bool _saved = false;
  QrArtifact? _artifact;
  QrValidationError? _error;

  Map<String, String> get _visibleFields => {
    for (final entry in _fields[_kind]!.entries)
      if (entry.key != 'password' || _security != 'nopass')
        entry.key: entry.value,
  };

  TextEditingController _controller(String name) =>
      _controllers.putIfAbsent(name, TextEditingController.new);

  void _clearPreview() {
    _artifact = null;
    _error = null;
    _saved = false;
  }

  void _changeKind(PayloadKind? kind) {
    if (kind == null || kind == _kind) return;
    setState(() {
      for (final controller in _controllers.values) {
        controller.clear();
      }
      _kind = kind;
      _pasteField = null;
      _security = 'WPA';
      _hidden = false;
      _clearPreview();
    });
  }

  Future<void> _paste() async {
    setState(() => _busy = true);
    final field = _pasteField ?? _visibleFields.keys.first;
    try {
      final text = await widget.readClipboard();
      if (!mounted) return;
      if (text == null || text.isEmpty) {
        _message('The clipboard has no text.');
        return;
      }
      final controller = _controller(field);
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      setState(_clearPreview);
    } catch (_) {
      if (mounted) _message('Could not read the clipboard.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static Color _color(String text, String field) {
    final value = text.trim();
    if (!RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(value)) {
      throw QrValidationError(field, 'Enter a hex color such as #112233.');
    }
    return Color(
      0xff000000 | int.parse(value.replaceFirst('#', ''), radix: 16),
    );
  }

  void _generate() {
    FocusScope.of(context).unfocus();
    setState(() {
      _clearPreview();
      try {
        _artifact = const QrMaker().build(
          QrFormData(
            _kind,
            {
              for (final name in _visibleFields.keys)
                name: _controller(name).text,
              if (_kind == PayloadKind.wifi) 'security': _security,
              if (_kind == PayloadKind.wifi) 'hidden': _hidden.toString(),
            },
            foreground: _color(_foreground.text, 'foreground'),
            background: _color(_background.text, 'background'),
          ),
        );
      } on QrValidationError catch (error) {
        _error = error;
      }
    });
  }

  Future<void> _save() async {
    final artifact = _artifact;
    if (artifact == null || !artifact.canSave || _busy || _saved) return;
    setState(() => _busy = true);
    try {
      await widget.save(artifact);
      if (!mounted) return;
      setState(() => _saved = true);
      _message('Code saved on this device.');
    } catch (_) {
      if (mounted) _message('Could not save the code.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(BuildContext buttonContext) async {
    final artifact = _artifact;
    if (artifact == null || _busy) return;
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _busy = true);
    try {
      await widget.share(artifact, origin);
    } catch (_) {
      if (mounted) _message('Could not share the QR image.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  String? _errorFor(String field) =>
      _error?.field == field ? _error?.message : null;

  Widget _field(String name, String label) {
    final multiline = name == 'text' || name == 'body';
    return TextFormField(
      controller: _controller(name),
      enabled: !_busy,
      obscureText: name == 'password',
      autocorrect: multiline || name == 'name',
      enableSuggestions: name != 'password',
      maxLines: multiline ? 3 : 1,
      keyboardType: switch (name) {
        'email' => TextInputType.emailAddress,
        'url' => TextInputType.url,
        'phone' => TextInputType.phone,
        'latitude' || 'longitude' => const TextInputType.numberWithOptions(
          signed: true,
          decimal: true,
        ),
        'text' || 'body' => TextInputType.multiline,
        _ => TextInputType.text,
      },
      onTap: () => _pasteField = name,
      onChanged: (_) => setState(_clearPreview),
      decoration: InputDecoration(
        labelText: label,
        helperText: name == 'start' || name == 'end'
            ? 'YYYY-MM-DD HH:MM'
            : null,
        errorText: _errorFor(name),
      ),
    );
  }

  Widget _colorField(
    String key,
    String label,
    TextEditingController controller,
  ) => TextFormField(
    controller: controller,
    enabled: !_busy,
    onChanged: (_) => setState(_clearPreview),
    decoration: InputDecoration(
      labelText: label,
      errorText:
          _errorFor(key) ?? (key == 'foreground' ? _errorFor('colors') : null),
    ),
  );

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _foreground.dispose();
    _background.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artifact = _artifact;
    return Scaffold(
      appBar: AppBar(title: const Text('Create QR code')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                DropdownButtonFormField<PayloadKind>(
                  initialValue: _kind,
                  decoration: const InputDecoration(labelText: 'QR type'),
                  isExpanded: true,
                  items: [
                    for (final entry in _kindLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: _busy ? null : _changeKind,
                ),
                if (_kind == PayloadKind.wifi) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _security,
                    decoration: const InputDecoration(labelText: 'Security'),
                    items: const [
                      DropdownMenuItem(value: 'WPA', child: Text('WPA / WPA2')),
                      DropdownMenuItem(value: 'WEP', child: Text('WEP')),
                      DropdownMenuItem(
                        value: 'nopass',
                        child: Text('Open network'),
                      ),
                    ],
                    onChanged: _busy
                        ? null
                        : (security) => setState(() {
                            _security = security!;
                            if (_security == 'nopass') {
                              _controller('password').clear();
                              if (_pasteField == 'password') _pasteField = null;
                            }
                            _clearPreview();
                          }),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hidden network'),
                    value: _hidden,
                    onChanged: _busy
                        ? null
                        : (hidden) => setState(() {
                            _hidden = hidden!;
                            _clearPreview();
                          }),
                  ),
                ],
                for (final field in _visibleFields.entries) ...[
                  const SizedBox(height: 12),
                  _field(field.key, field.value),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _busy ? null : _paste,
                    icon: const Icon(Icons.content_paste),
                    label: const Text('Paste'),
                  ),
                ),
                _colorField(
                  'foreground',
                  'Foreground color (hex)',
                  _foreground,
                ),
                const SizedBox(height: 12),
                _colorField(
                  'background',
                  'Background color (hex)',
                  _background,
                ),
                if (_errorFor('content') case final message?)
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _generate,
                  child: const Text('Generate QR code'),
                ),
                if (artifact != null) ...[
                  const SizedBox(height: 24),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Semantics(
                          label: 'Generated QR code',
                          image: true,
                          child: CustomPaint(painter: _QrPreview(artifact)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Builder(
                        builder: (buttonContext) => OutlinedButton.icon(
                          onPressed: _busy ? null : () => _share(buttonContext),
                          icon: const Icon(Icons.share_outlined),
                          label: const Text('Share PNG'),
                        ),
                      ),
                      if (artifact.canSave)
                        OutlinedButton(
                          onPressed: _busy || _saved ? null : _save,
                          child: Text(_saved ? 'Saved' : 'Save code'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QrPreview extends CustomPainter {
  const _QrPreview(this.artifact);

  final QrArtifact artifact;

  @override
  void paint(Canvas canvas, Size size) =>
      artifact.paint(canvas, size.shortestSide.floor());

  @override
  bool shouldRepaint(_QrPreview oldDelegate) =>
      artifact != oldDelegate.artifact;
}
