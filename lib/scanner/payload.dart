import 'dart:io';

import 'package:qrscanner/scanner/capture_port.dart';

enum PayloadKind {
  text,
  web,
  product,
  isbn,
  contact,
  calendar,
  email,
  sms,
  phone,
  location,
  wifi,
}

enum LinkCue { unencrypted, userInfo, punycode, ipAddress, shortened }

sealed class PayloadAction {
  const PayloadAction();
}

final class OpenLink extends PayloadAction {
  const OpenLink(this.uri);

  final Uri uri;
}

final class LookupCode extends PayloadAction {
  const LookupCode(this.value);

  final String value;
}

final class UseFields extends PayloadAction {
  UseFields._(Map<String, String> values) : values = Map.unmodifiable(values);

  final Map<String, String> values;
}

class ParsedPayload {
  const ParsedPayload._({
    required this.raw,
    required this.format,
    required this.kind,
    required this.display,
    this.action,
    this.localCues = const [],
    this.isSensitive = false,
  });

  final String raw;
  final String format;
  final PayloadKind kind;
  final String display;
  final PayloadAction? action;
  final List<LinkCue> localCues;
  final bool isSensitive;
}

ParsedPayload parseCapture(Capture capture) => _Parser(capture).parse();

// Match Wi-Fi credentials even when leading control or invisible formatting
// characters hide the prefix. Do not normalize the raw value or enable actions
// on malformed payloads. Keep this range in sync with SharedCode.canSave.
final _wifiPrefixPadding = RegExp(
  r'^[\x00-\x20\x7f-\x9f\u00a0\u1680\u180e\u2000-\u200f\u2028-\u202f\u205f-\u206f\u3000\ufeff]+',
);

bool isWifiCredential(String raw) =>
    raw.replaceFirst(_wifiPrefixPadding, '').toUpperCase().startsWith('WIFI:');

final _formatPunctuation = RegExp('[^a-z0-9]');

String normalizeBarcodeFormat(String format) {
  final key = format.toLowerCase().replaceAll(_formatPunctuation, '');
  return switch (key.replaceFirst('vnbarcodesymbology', '')) {
    'qr' || 'qrcode' => 'qrCode',
    'datamatrix' => 'dataMatrix',
    'pdf417' => 'pdf417',
    'aztec' => 'aztec',
    'ean8' => 'ean8',
    'ean13' => 'ean13',
    'upca' => 'upcA',
    'upce' => 'upcE',
    'code39' => 'code39',
    'code93' => 'code93',
    'code128' => 'code128',
    'itf' || 'i2of5' => 'itf',
    'itf14' => 'itf14',
    'codabar' => 'codabar',
    _ => format,
  };
}

final _scheme = RegExp(r'^([a-z][a-z0-9+.-]*):', caseSensitive: false);
final _authority = RegExp(r'^https?://([^/?#]+)', caseSensitive: false);
final _hostPort = RegExp(
  r'^(\[[^\]]+\]|[a-z0-9.-]+)(?::([0-9]+))?$',
  caseSensitive: false,
);
final _dnsLabel = RegExp(
  r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$',
  caseSensitive: false,
);
final _numericLabel = RegExp(r'^(?:[0-9]+|0x[0-9a-f]*)$', caseSensitive: false);
final _canonicalIpv4 = RegExp(
  r'^(?:0|[1-9][0-9]{0,2})(?:\.(?:0|[1-9][0-9]{0,2})){3}$',
);
final _uriUnsafe = RegExp(
  r'[\s\x00-\x1f\x7f-\x9f\\\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]',
);
final _badPercent = RegExp(r'%(?![0-9a-fA-F]{2})');
final _shorteners = {'bit.ly', 't.co', 'tinyurl.com'};
final _digits = RegExp(r'^[0-9]+$');
final _isbn10 = RegExp(r'^[0-9]{9}[0-9X]$');
final _isbnPrefix = RegExp(
  r'^ISBN(?:-(10|13))?(?:\s+|:\s*)',
  caseSensitive: false,
);
final _isbnSeparators = RegExp(r'[ -]');
final _telephone = RegExp(r'^\+?[0-9().-]+$');
final _mailbox = RegExp(r"^[A-Za-z0-9.!#$&'*+/_=?^|\x60{}~-]+@[A-Za-z0-9.-]+$");
final _coordinates = RegExp(
  r'^(-?[0-9]+(?:\.[0-9]+)?),(-?[0-9]+(?:\.[0-9]+)?)$',
);
final _control = RegExp(r'[\x00-\x1f\x7f-\x9f]');
final _bodyControl = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]');
final _calendarDate = RegExp(
  r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$',
);
final _fold = RegExp(r'\r?\n[ \t]');

class _Parser {
  _Parser(Capture capture)
    : raw = capture.raw,
      format = normalizeBarcodeFormat(capture.format),
      value = capture.raw.trim();

  final String raw;
  final String format;
  final String value;

  ParsedPayload parse() {
    final upper = value.toUpperCase();
    final sensitive = isWifiCredential(raw);
    final scheme = _scheme.firstMatch(value)?.group(1)?.toLowerCase();
    final result = switch (scheme) {
      'https' || 'http' => _web(),
      'tel' || 'mailto' || 'sms' || 'geo' => _structuredUri(scheme!),
      'wifi' => _wifi(),
      'mecard' => _meCard(),
      'begin' when upper.startsWith('BEGIN:VCARD') => _vCard(),
      'begin'
          when upper.startsWith('BEGIN:VEVENT') ||
              upper.startsWith('BEGIN:VCALENDAR') =>
        _calendar(),
      'isbn' || 'isbn-10' || 'isbn-13' || null => _number(),
      _ => null,
    };
    return result ??
        ParsedPayload._(
          raw: raw,
          format: format,
          kind: PayloadKind.text,
          display: raw,
          isSensitive: sensitive,
        );
  }

  ParsedPayload? _web() {
    if (_uriUnsafe.hasMatch(value) || _badPercent.hasMatch(value)) return null;
    final authority = _authority.firstMatch(value)?.group(1);
    if (authority == null) return null;
    final userInfoEnd = authority.lastIndexOf('@');
    if (userInfoEnd != authority.indexOf('@')) return null;
    final address = _hostPort.firstMatch(authority.substring(userInfoEnd + 1));
    if (address == null) return null;
    final host = address.group(1)!;
    final portText = address.group(2);
    final port = portText == null ? null : int.tryParse(portText) ?? 0;
    if (port != null && (port < 1 || port > 65535)) return null;
    final hostKey = host.toLowerCase();
    final dnsName = hostKey.endsWith('.')
        ? hostKey.substring(0, hostKey.length - 1)
        : hostKey;
    final labels = dnsName.split('.');
    final isV6 = host.startsWith('[');
    final isV4 =
        _canonicalIpv4.hasMatch(host) &&
        InternetAddress.tryParse(host)?.type == InternetAddressType.IPv4;
    if (isV6) {
      final ip = InternetAddress.tryParse(host.substring(1, host.length - 1));
      if (host.contains('%') || ip?.type != InternetAddressType.IPv6)
        return null;
    } else if (!isV4 &&
        (dnsName.length > 253 ||
            !labels.every(_dnsLabel.hasMatch) ||
            _numericLabel.hasMatch(labels.last))) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
    return ParsedPayload._(
      raw: raw,
      format: format,
      kind: PayloadKind.web,
      display: host,
      action: OpenLink(uri),
      localCues: List.unmodifiable([
        if (uri.scheme == 'http') LinkCue.unencrypted,
        if (userInfoEnd >= 0) LinkCue.userInfo,
        if (labels.any((label) => label.startsWith('xn--'))) LinkCue.punycode,
        if (isV4 || isV6) LinkCue.ipAddress,
        if (_shorteners.contains(dnsName)) LinkCue.shortened,
      ]),
    );
  }

  ParsedPayload? _number() {
    final isbnMarker = _isbnPrefix.firstMatch(value);
    final isbn = value
        .substring(isbnMarker?.end ?? 0)
        .replaceAll(_isbnSeparators, '')
        .toUpperCase();
    final declaredLength = isbnMarker?.group(1);
    if (declaredLength != null && isbn.length != int.parse(declaredLength)) {
      return null;
    }
    if (_validIsbn10(isbn) || (_isBookEan(isbn) && _validGtin(isbn))) {
      return _lookup(PayloadKind.isbn, isbn);
    }
    if (isbnMarker != null || _isBookEan(isbn) || !_digits.hasMatch(value)) {
      return null;
    }
    final gtin = switch (format) {
      'ean8' when value.length == 8 => value,
      'ean13' when value.length == 13 =>
        value.startsWith('0') ? value.substring(1) : value,
      'upcA' when value.length == 12 => value,
      'upcE' when value.length == 8 => _expandUpcE(value),
      'itf' || 'itf14' when value.length == 14 => value,
      _ => null,
    };
    return gtin != null && _validGtin(gtin)
        ? _lookup(PayloadKind.product, gtin)
        : null;
  }

  ParsedPayload _lookup(PayloadKind kind, String lookup) => ParsedPayload._(
    raw: raw,
    format: format,
    kind: kind,
    display: raw,
    action: LookupCode(lookup),
  );

  ParsedPayload? _structuredUri(String scheme) {
    if (_uriUnsafe.hasMatch(value) || _badPercent.hasMatch(value)) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.hasAuthority || uri.hasFragment) return null;
    try {
      final target = Uri.decodeComponent(uri.path);
      if (_control.hasMatch(target)) return null;
      final query = uri.queryParametersAll;
      if (query.values.any((items) => items.length != 1)) return null;
      final body = query['body']?.single;
      if (body != null && _bodyControl.hasMatch(body)) return null;
      switch (scheme) {
        case 'tel':
          return !uri.hasQuery && _validPhone(target)
              ? _fields(PayloadKind.phone, target, {'number': target})
              : null;
        case 'sms':
          if (!_validPhone(target) || query.keys.any((key) => key != 'body'))
            return null;
          return _fields(PayloadKind.sms, target, {
            'number': target,
            if (body != null) 'body': body,
          });
        case 'mailto':
          if (!_validMailbox(target) ||
              query.keys.any((key) => key != 'subject' && key != 'body'))
            return null;
          final subject = query['subject']?.single;
          if (subject != null && _control.hasMatch(subject)) return null;
          return _fields(PayloadKind.email, target, {
            'recipient': target,
            if (subject != null) 'subject': subject,
            if (body != null) 'body': body,
          });
        case 'geo':
          final coordinates = _coordinates.firstMatch(target);
          if (uri.hasQuery || coordinates == null) return null;
          final latitude = coordinates.group(1)!;
          final longitude = coordinates.group(2)!;
          if (double.parse(latitude).abs() > 90 ||
              double.parse(longitude).abs() > 180) {
            return null;
          }
          return _fields(PayloadKind.location, target, {
            'latitude': latitude,
            'longitude': longitude,
          });
        default:
          return null;
      }
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  ParsedPayload? _wifi() {
    final fields = _escapedFields(value.substring(5));
    if (fields == null ||
        fields.keys.any((key) => !{'S', 'T', 'P', 'H'}.contains(key))) {
      return null;
    }
    final ssid = fields['S'];
    final security = (fields['T'] ?? 'nopass').toUpperCase();
    final password = fields['P'];
    final hidden = (fields['H'] ?? 'false').toLowerCase();
    if (ssid == null ||
        ssid.isEmpty ||
        _control.hasMatch(ssid) ||
        !{'NOPASS', 'WEP', 'WPA', 'WPA2', 'WPA3', 'SAE'}.contains(security) ||
        (security == 'NOPASS'
            ? (password?.isNotEmpty ?? false)
            : password == null ||
                  password.isEmpty ||
                  _control.hasMatch(password)) ||
        (hidden != 'true' && hidden != 'false')) {
      return null;
    }
    return _fields(PayloadKind.wifi, ssid, {
      'ssid': ssid,
      'security': security,
      'hidden': hidden,
      if (password != null && password.isNotEmpty) 'password': password,
    });
  }

  ParsedPayload? _meCard() {
    final fields = _escapedFields(value.substring(7));
    return fields == null
        ? null
        : _contact(fields['N'], fields['TEL'], fields['EMAIL']);
  }

  ParsedPayload? _vCard() {
    final fields = _lineFields(value, 'VCARD', {
      'FN',
      'N',
      'TEL',
      'EMAIL',
      'VERSION',
    });
    if (fields == null || !{'2.1', '3.0', '4.0'}.contains(fields['VERSION']))
      return null;
    final name = fields['FN'] ?? fields['N']?.replaceAll(';', ' ').trim();
    return _contact(name, fields['TEL'], fields['EMAIL']);
  }

  ParsedPayload? _contact(String? name, String? phone, String? email) {
    if (phone != null && phone.toLowerCase().startsWith('tel:')) {
      phone = phone.substring(4);
    }
    if (name == null ||
        name.trim().isEmpty ||
        _control.hasMatch(name) ||
        (phone != null && !_validPhone(phone)) ||
        (email != null && !_validMailbox(email)))
      return null;
    return _fields(PayloadKind.contact, name, {
      'name': name,
      if (phone != null) 'number': phone,
      if (email != null) 'email': email,
    });
  }

  ParsedPayload? _calendar() {
    var event = value.replaceAll(_fold, '').replaceAll('\r\n', '\n');
    if (event.toUpperCase().startsWith('BEGIN:VCALENDAR\n')) {
      final lines = event.split('\n');
      final names = lines.map((line) => line.toUpperCase()).toList();
      final start = names.indexOf('BEGIN:VEVENT');
      final end = names.indexOf('END:VEVENT');
      if (names.last != 'END:VCALENDAR' ||
          start < 1 ||
          end != lines.length - 2 ||
          names.lastIndexOf('BEGIN:VEVENT') != start ||
          !lines
              .sublist(1, start)
              .every(
                (line) =>
                    line.contains(':') &&
                    !line.toUpperCase().startsWith('BEGIN:'),
              ))
        return null;
      event = lines.sublist(start, end + 1).join('\n');
    }
    final fields = _lineFields(event, 'VEVENT', {
      'SUMMARY',
      'DTSTART',
      'DTEND',
      'DURATION',
      'LOCATION',
      'DESCRIPTION',
      'RRULE',
      'RDATE',
      'EXDATE',
      'EXRULE',
      'RECURRENCE-ID',
    });
    if (fields == null || fields['DTSTART'] == null) return null;
    if (fields.keys.any(
      const {'RRULE', 'RDATE', 'EXDATE', 'EXRULE', 'RECURRENCE-ID'}.contains,
    )) {
      return null;
    }
    final start = fields['DTSTART']!;
    final startTime = _icalTime(start);
    if (startTime == null) return null;
    var end = fields['DTEND'];
    final duration = fields['DURATION'];
    if (duration != null) {
      if (end != null) return null;
      end = _durationEnd(start, startTime, duration);
      if (end == null) return null;
    }
    // Timed events without an explicit end or duration have zero duration.
    // Native editors require a strictly later end.
    if (end == null && start.length != 8) return null;
    final endTime = end == null ? null : _icalTime(end);
    if (end != null &&
        (endTime == null ||
            start.length != end.length ||
            !endTime.isAfter(startTime))) {
      return null;
    }
    final title = fields['SUMMARY'];
    return _fields(PayloadKind.calendar, title ?? start, {
      'start': start,
      if (end != null) 'end': end,
      if (title != null) 'title': title,
      if (fields['LOCATION'] case final location?) 'location': location,
      if (fields['DESCRIPTION'] case final description?)
        'description': description,
    });
  }

  ParsedPayload _fields(
    PayloadKind kind,
    String display,
    Map<String, String> fields,
  ) => ParsedPayload._(
    raw: raw,
    format: format,
    kind: kind,
    display: display,
    action: UseFields._(fields),
    isSensitive: kind == PayloadKind.wifi,
  );
}

bool _isBookEan(String value) =>
    value.length == 13 &&
    (value.startsWith('978') ||
        (value.startsWith('979') && !value.startsWith('9790')));

bool _validIsbn10(String value) {
  if (!_isbn10.hasMatch(value)) return false;
  var sum = 0;
  for (var index = 0; index < value.length; index++) {
    final digit = value[index] == 'X' ? 10 : int.parse(value[index]);
    sum += digit * (10 - index);
  }
  return sum % 11 == 0;
}

bool _validGtin(String value) {
  if (!_digits.hasMatch(value)) return false;
  var sum = 0;
  for (var offset = 0; offset < value.length; offset++) {
    final digit = value.codeUnitAt(value.length - 1 - offset) - 48;
    sum += digit * (offset.isEven ? 1 : 3);
  }
  return sum % 10 == 0;
}

String? _expandUpcE(String code) {
  if (code[0] != '0' && code[0] != '1') return null;
  final prefix = code.substring(0, 3);
  final last = code[6];
  final check = code[7];
  return switch (last) {
    '0' || '1' || '2' => '$prefix${last}0000${code.substring(3, 6)}$check',
    '3' when code[3] != '0' && code[3] != '1' && code[3] != '2' =>
      '${code.substring(0, 4)}00000${code.substring(4, 6)}$check',
    '4' when code[4] != '0' => '${code.substring(0, 5)}00000${code[5]}$check',
    '5' ||
    '6' ||
    '7' ||
    '8' ||
    '9' when code[5] != '0' => '${code.substring(0, 6)}0000$last$check',
    _ => null,
  };
}

bool _validPhone(String value) {
  final digitCount = value.codeUnits
      .where((unit) => unit >= 48 && unit <= 57)
      .length;
  return _telephone.hasMatch(value) && digitCount >= 3 && digitCount <= 15;
}

bool _validMailbox(String value) =>
    _mailbox.hasMatch(value) &&
    !value.startsWith('.') &&
    !value.contains('.@') &&
    !value.contains('..') &&
    value.split('@').last.split('.').every(_dnsLabel.hasMatch);

Map<String, String>? _escapedFields(String value) {
  if (!value.endsWith(';;')) return null;
  final fields = <String, String>{};
  final field = StringBuffer();
  var escaped = false;
  for (var index = 0; index < value.length - 1; index++) {
    final character = value[index];
    if (escaped) {
      if (!r'\;,":'.contains(character)) return null;
      field.write(character);
      escaped = false;
    } else if (character == r'\') {
      escaped = true;
    } else if (character == ';') {
      final entry = field.toString();
      final split = entry.indexOf(':');
      if (split < 1) return null;
      final key = entry.substring(0, split).toUpperCase();
      if (fields.containsKey(key)) return null;
      fields[key] = entry.substring(split + 1);
      field.clear();
    } else {
      field.write(character);
    }
  }
  return !escaped && field.isEmpty && fields.isNotEmpty ? fields : null;
}

Map<String, String>? _lineFields(
  String value,
  String block,
  Set<String> selected,
) {
  final lines = value.replaceAll(_fold, '').split(RegExp(r'\r?\n'));
  if (lines.length < 3 ||
      lines.first.toUpperCase() != 'BEGIN:$block' ||
      lines.last.toUpperCase() != 'END:$block') {
    return null;
  }
  final fields = <String, String>{};
  final preferences = <String, int>{};
  for (final line in lines.skip(1).take(lines.length - 2)) {
    final colon = line.indexOf(':');
    if (colon < 1 || _control.hasMatch(line)) return null;
    final property = line.substring(0, colon).toUpperCase();
    final name = property.split(';').first;
    if (name == 'BEGIN' || name == 'END') return null;
    if (!selected.contains(name)) continue;
    final field = line.substring(colon + 1);
    final repeatable = block == 'VCARD' && (name == 'TEL' || name == 'EMAIL');
    if (repeatable) {
      final preference = _vCardPreference(property);
      if (!fields.containsKey(name) || preference < preferences[name]!) {
        fields[name] = field;
        preferences[name] = preference;
      }
      continue;
    }
    if (fields.containsKey(name)) return null;
    if ((name == 'DTSTART' || name == 'DTEND') &&
        property != name &&
        property != '$name;VALUE=DATE') {
      return null;
    }
    if (name == 'DURATION' && property != name) return null;
    if (property.endsWith(';VALUE=DATE') && field.length != 8) return null;
    fields[name] = field;
  }
  return fields;
}

int _vCardPreference(String property) {
  var preference = 101;
  for (final parameter in property.split(';').skip(1)) {
    if (parameter.startsWith('PREF=')) {
      final number = int.tryParse(parameter.substring(5));
      if (number != null && number >= 1 && number <= 100) {
        if (number < preference) preference = number;
      }
    } else if (parameter == 'PREF') {
      preference = 1;
    } else if (parameter.startsWith('TYPE=')) {
      final types = parameter.substring(5).replaceAll('"', '').split(',');
      if (types.contains('PREF')) preference = 1;
    }
  }
  return preference;
}

DateTime? _icalTime(String value) {
  final match = _calendarDate.firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final hour = int.tryParse(match[4] ?? '') ?? 0;
  final minute = int.tryParse(match[5] ?? '') ?? 0;
  final second = int.tryParse(match[6] ?? '') ?? 0;
  final time = DateTime.utc(year, month, day, hour, minute, second);
  return time.year == year &&
          time.month == month &&
          time.day == day &&
          time.hour == hour &&
          time.minute == minute &&
          time.second == second
      ? time
      : null;
}

String? _durationEnd(String start, DateTime startTime, String duration) {
  final allDay = start.length == 8;
  if (!allDay && !start.endsWith('Z')) return null;
  final week = RegExp(r'^\+?P([0-9]{1,6})W$').firstMatch(duration);
  final parts = RegExp(
    r'^\+?P(?:([0-9]{1,6})D)?'
    r'(?:T(?:([0-9]{1,6})H)?'
    r'(?:([0-9]{1,6})M)?'
    r'(?:([0-9]{1,6})S)?)?$',
  ).firstMatch(duration);
  if (week == null && parts == null) return null;
  int number(String? value) => int.tryParse(value ?? '') ?? 0;
  final days = week != null ? number(week[1]) * 7 : number(parts?[1]);
  final hours = number(parts?[2]);
  final minutes = number(parts?[3]);
  final seconds = number(parts?[4]);
  if (duration.contains('T') &&
      parts?[2] == null &&
      parts?[3] == null &&
      parts?[4] == null) {
    return null;
  }
  if (allDay && duration.contains('T')) return null;
  final offset = Duration(
    days: days,
    hours: hours,
    minutes: minutes,
    seconds: seconds,
  );
  if (offset <= Duration.zero) return null;
  final end = startTime.add(offset);
  if (end.year < 1 || end.year > 9999) return null;
  String two(int value) => value.toString().padLeft(2, '0');
  final date =
      '${end.year.toString().padLeft(4, '0')}'
      '${two(end.month)}${two(end.day)}';
  if (allDay) return date;
  return '${date}T${two(end.hour)}${two(end.minute)}${two(end.second)}Z';
}
