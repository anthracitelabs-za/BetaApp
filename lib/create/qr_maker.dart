import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:barcode/barcode.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/payload.dart';

class QrFormData {
  const QrFormData(
    this.kind,
    this.values, {
    this.foreground = const Color(0xff000000),
    this.background = const Color(0xffffffff),
  });

  final PayloadKind kind;
  final Map<String, String> values;
  final Color foreground;
  final Color background;
}

class QrValidationError implements Exception {
  const QrValidationError(this.field, this.message);

  final String field;
  final String message;
}

class QrArtifact {
  const QrArtifact._(
    this.kind,
    this.raw,
    this.foreground,
    this.background,
    this.modules,
    this.canSave,
  );

  static const quietZone = 4;
  static const pngSize = 1024;

  final PayloadKind kind;
  final String raw;
  final Color foreground;
  final Color background;
  final List<List<bool>> modules;
  final bool canSave;

  void paint(Canvas canvas, int size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Paint()..color = background,
    );
    final scale = size ~/ (modules.length + quietZone * 2);
    if (scale == 0) return;
    final offset = (size - modules.length * scale) ~/ 2;
    final ink = Paint()
      ..color = foreground
      ..isAntiAlias = false;
    for (var row = 0; row < modules.length; row++) {
      for (var column = 0; column < modules.length; column++) {
        if (!modules[row][column]) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (offset + column * scale).toDouble(),
            (offset + row * scale).toDouble(),
            scale.toDouble(),
            scale.toDouble(),
          ),
          ink,
        );
      }
    }
  }

  Future<Uint8List> toPng() async {
    final recorder = PictureRecorder();
    paint(Canvas(recorder), pngSize);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(pngSize, pngSize);
      try {
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        if (bytes == null) throw StateError('Could not encode the QR image.');
        return bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}

class QrMaker {
  const QrMaker();

  static final _barcode = Barcode.qrCode(
    errorCorrectLevel: BarcodeQRCorrectionLevel.medium,
  );
  static final _control = RegExp(r'[\x00-\x1f\x7f-\x9f]');
  static final _wifiEscapes = RegExp(r'[\\;,":]');
  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$');
  static final _decimal = RegExp(r'^-?\d+(?:\.\d+)?$');

  QrArtifact build(QrFormData form) {
    final raw = _encode(form);
    final parsed = _parse(raw);
    if (form.foreground.a != 1 ||
        form.background.a != 1 ||
        (form.background.computeLuminance() + 0.05) /
                (form.foreground.computeLuminance() + 0.05) <
            7) {
      throw const QrValidationError(
        'colors',
        'Use a dark foreground and light background with at least 7:1 contrast.',
      );
    }

    final data = utf8.encode(raw);
    // Version 40 with ECC M holds 2,331 bytes in byte mode.
    if (data.length > 2331) {
      throw const QrValidationError('content', 'Shorten the QR content.');
    }
    final bars = _barcode
        .makeBytes(data, width: 1, height: 1)
        .whereType<BarcodeBar>()
        .toList();
    // Every run in the encoder's unit square is exactly one module high.
    final width = (1 / bars.first.height).round();
    final modules = List.generate(width, (_) => List.filled(width, false));
    for (final bar in bars.where((bar) => bar.black)) {
      final row = (bar.top * width).round();
      final start = (bar.left * width).round();
      modules[row].fillRange(start, start + (bar.width * width).round(), true);
    }
    return QrArtifact._(
      form.kind,
      raw,
      form.foreground,
      form.background,
      List.unmodifiable(modules.map(List<bool>.unmodifiable)),
      !parsed.isSensitive,
    );
  }

  String _encode(QrFormData form) {
    String value(String key) => form.values[key] ?? '';
    String required(String key, String message) {
      final input = value(key);
      if (input.trim().isEmpty) throw QrValidationError(key, message);
      return input;
    }

    switch (form.kind) {
      case PayloadKind.text:
        return required('text', 'Enter text.');
      case PayloadKind.web:
        final url = value('url').trim();
        _validate(url, PayloadKind.web, 'url', 'Enter an HTTP or HTTPS URL.');
        return url;
      case PayloadKind.phone:
      case PayloadKind.sms:
        final phone = value('phone').trim();
        _validate(
          _uri('tel', phone),
          PayloadKind.phone,
          'phone',
          'Enter a valid phone number.',
        );
        if (form.kind == PayloadKind.phone) return _uri('tel', phone);
        final payload = _uri('sms', phone, {'body': value('body')});
        _validate(payload, PayloadKind.sms, 'body', 'Enter a valid message.');
        return payload;
      case PayloadKind.email:
        final email = value('email').trim();
        _validate(
          _uri('mailto', email),
          PayloadKind.email,
          'email',
          'Enter a valid email address.',
        );
        final subject = value('subject');
        if (_control.hasMatch(subject)) {
          throw const QrValidationError(
            'subject',
            'Enter a single-line subject.',
          );
        }
        final payload = _uri('mailto', email, {
          'subject': subject,
          'body': value('body'),
        });
        _validate(payload, PayloadKind.email, 'body', 'Enter a valid message.');
        return payload;
      case PayloadKind.location:
        final latitude = _coordinate(value('latitude'), 'latitude', 90);
        final longitude = _coordinate(value('longitude'), 'longitude', 180);
        return 'geo:$latitude,$longitude';
      case PayloadKind.wifi:
        final ssid = required('ssid', 'Enter the network name.');
        if (_control.hasMatch(ssid)) {
          throw const QrValidationError(
            'ssid',
            'Enter a single-line network name.',
          );
        }
        final security = value('security').isEmpty ? 'WPA' : value('security');
        if (!const {'WPA', 'WEP', 'nopass'}.contains(security)) {
          throw const QrValidationError(
            'security',
            'Select a network security type.',
          );
        }
        final password = security == 'nopass' ? '' : value('password');
        if (security != 'nopass' &&
            (password.isEmpty || _control.hasMatch(password))) {
          throw const QrValidationError(
            'password',
            'Enter the network password.',
          );
        }
        final hidden = value('hidden') == 'true';
        return 'WIFI:T:$security;S:${_wifiField(ssid)};'
            '${password.isEmpty ? '' : 'P:${_wifiField(password)};'}'
            '${hidden ? 'H:true;' : ''};';
      case PayloadKind.contact:
        final name = _singleLine(required('name', 'Enter the contact name.'));
        final phone = value('phone').trim();
        final email = value('email').trim();
        if (phone.isNotEmpty) {
          _validate(
            _uri('tel', phone),
            PayloadKind.phone,
            'phone',
            'Enter a valid phone number.',
          );
        }
        if (email.isNotEmpty) {
          _validate(
            _uri('mailto', email),
            PayloadKind.email,
            'email',
            'Enter a valid email address.',
          );
        }
        return _contentLines([
          'BEGIN:VCARD',
          'VERSION:3.0',
          'FN:$name',
          'N:;$name;;;',
          if (phone.isNotEmpty) 'TEL:$phone',
          if (email.isNotEmpty) 'EMAIL:$email',
          'END:VCARD',
        ]);
      case PayloadKind.calendar:
        final name = _singleLine(required('name', 'Enter the event title.'));
        final start = _time(value('start'), 'start');
        final end = _time(value('end'), 'end');
        if (!end.isAfter(start)) {
          throw const QrValidationError('end', 'End must be after start.');
        }
        final now = DateTime.now().toUtc();
        final uid =
            '${now.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
        return _contentLines([
          'BEGIN:VCALENDAR',
          'VERSION:2.0',
          'PRODID:-//Flutter QR Scanner//QR Calendar//EN',
          'BEGIN:VEVENT',
          'UID:$uid@qrscanner.invalid',
          'DTSTAMP:${_ical(now)}',
          'DTSTART:${_ical(start)}',
          'DTEND:${_ical(end)}',
          'SUMMARY:$name',
          'END:VEVENT',
          'END:VCALENDAR',
        ]);
      case PayloadKind.product:
      case PayloadKind.isbn:
        throw const QrValidationError('content', 'Select a supported QR type.');
    }
  }

  static ParsedPayload _parse(String raw) =>
      parseCapture(Capture(raw: raw, format: 'qrCode'));

  static void _validate(
    String raw,
    PayloadKind kind,
    String field,
    String message,
  ) {
    if (_parse(raw).kind != kind) throw QrValidationError(field, message);
  }

  static String _uri(
    String scheme,
    String target, [
    Map<String, String> parameters = const {},
  ]) {
    final query = [
      for (final entry in parameters.entries)
        if (entry.value.isNotEmpty)
          '${entry.key}=${Uri.encodeComponent(entry.value)}',
    ].join('&');
    final path = Uri.encodeComponent(target)
        .replaceAll('%2B', '+')
        .replaceAll('%40', '@');
    return '$scheme:$path${query.isEmpty ? '' : '?$query'}';
  }

  static String _coordinate(String input, String field, int limit) {
    final value = input.trim();
    final number = double.tryParse(value);
    if (!_decimal.hasMatch(value) || number == null || number.abs() > limit) {
      throw QrValidationError(field, 'Enter a value from -$limit to $limit.');
    }
    return value;
  }

  static String _wifiField(String text) =>
      text.replaceAllMapped(_wifiEscapes, (match) => '\\${match[0]}');

  static String _singleLine(String text) {
    if (_control.hasMatch(text)) {
      throw const QrValidationError('name', 'Enter a single-line name.');
    }
    return text
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
  }

  static DateTime _time(String input, String field) {
    final value = input.trim();
    final time = DateTime.tryParse('${value.replaceFirst(' ', 'T')}:00Z');
    if (!_date.hasMatch(value) ||
        time == null ||
        time.toIso8601String().substring(0, 16).replaceFirst('T', ' ') !=
            value) {
      throw QrValidationError(
        field,
        'Enter a UTC date and time as YYYY-MM-DD HH:MM.',
      );
    }
    return time;
  }

  static String _ical(DateTime time) =>
      '${time.toIso8601String().split('.').first.replaceAll(RegExp('[:-]'), '')}Z';

  static String _contentLines(List<String> lines) {
    final output = StringBuffer();
    for (final line in lines) {
      var length = 0;
      for (final rune in line.runes) {
        final character = String.fromCharCode(rune);
        final bytes = utf8.encode(character).length;
        if (length + bytes > 75) {
          output.write('\r\n ');
          length = 1;
        }
        output.write(character);
        length += bytes;
      }
      output.write('\r\n');
    }
    return output.toString();
  }
}

typedef SaveCreatedCode = Future<void> Function(QrArtifact artifact);

Future<void> saveCreatedCode(QrArtifact artifact) async {
  if (!artifact.canSave) throw StateError('This QR code cannot be saved.');
  final database = await openProductionScannerDatabase();
  await database.insert('created_codes', {
    'kind': artifact.kind.name,
    'raw': artifact.raw,
    'foreground_argb': artifact.foreground.toARGB32(),
    'background_argb': artifact.background.toARGB32(),
    'created_at_ms': DateTime.now().millisecondsSinceEpoch,
  });
}
