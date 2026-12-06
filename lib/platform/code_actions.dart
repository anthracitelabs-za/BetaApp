import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qrscanner/scanner/payload.dart';

const codeActionsChannel = MethodChannel('dev.scanner.qrscanner/actions');

enum ActionChoice {
  open,
  search,
  maps,
  dial,
  sms,
  email,
  contact,
  calendar,
  wifi,
  wifiSettings,
}

enum ActionStatus { completed, denied, unsupported, failed }

final _coupon = RegExp(
  r'^COUPON:\s*([a-z0-9][a-z0-9 _-]{0,63})$',
  caseSensitive: false,
);
final _calendarDate = RegExp(
  r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$',
);

class CodeActions {
  const CodeActions({
    MethodChannel channel = codeActionsChannel,
    Future<bool> Function(Uri)? openLink,
  }) : _channel = channel,
       _openLink = openLink;

  final MethodChannel _channel;
  final Future<bool> Function(Uri)? _openLink;

  bool get canOpenWifiSettings =>
      defaultTargetPlatform == TargetPlatform.android;

  Future<ActionStatus> copy(ParsedPayload payload) async {
    String text = payload.raw;
    if (payload.isSensitive) {
      if (choiceFor(payload) != ActionChoice.wifi)
        return ActionStatus.unsupported;
      text = payload.display;
      if (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android) {
        return _invoke('copyWifiName', {'ssid': text});
      }
    }
    try {
      await Clipboard.setData(ClipboardData(text: text));
      return ActionStatus.completed;
    } on PlatformException {
      return ActionStatus.failed;
    } on MissingPluginException {
      return ActionStatus.unsupported;
    }
  }

  ActionChoice? choiceFor(ParsedPayload payload) =>
      switch ((payload.kind, payload.action)) {
        (PayloadKind.web, OpenLink()) => ActionChoice.open,
        (PayloadKind.isbn || PayloadKind.product, LookupCode()) =>
          ActionChoice.search,
        (PayloadKind.text, null)
            when !payload.isSensitive && _coupon.hasMatch(payload.raw.trim()) =>
          ActionChoice.search,
        (PayloadKind.location, UseFields()) => ActionChoice.maps,
        (PayloadKind.phone, UseFields()) => ActionChoice.dial,
        (PayloadKind.sms, UseFields()) => ActionChoice.sms,
        (PayloadKind.email, UseFields()) => ActionChoice.email,
        (PayloadKind.contact, UseFields()) => ActionChoice.contact,
        (PayloadKind.calendar, UseFields()) => ActionChoice.calendar,
        (PayloadKind.wifi, UseFields()) => ActionChoice.wifi,
        _ => null,
      };

  Future<ActionStatus> perform(
    ParsedPayload payload,
    ActionChoice choice,
  ) async {
    final primary = choiceFor(payload);
    if (choice != primary &&
        !(choice == ActionChoice.wifiSettings &&
            primary == ActionChoice.wifi &&
            canOpenWifiSettings)) {
      return ActionStatus.unsupported;
    }
    final action = payload.action;
    try {
      if (choice == ActionChoice.open && action is OpenLink) {
        return await _browser(action.uri);
      }
      if (choice == ActionChoice.search) {
        final query = switch (action) {
          LookupCode(:final value) when payload.kind == PayloadKind.isbn =>
            'ISBN $value',
          LookupCode(:final value) => '$value price comparison',
          _ => 'coupon ${_coupon.firstMatch(payload.raw.trim())![1]}',
        };
        return await _browser(
          Uri.https('www.google.com', '/search', {'q': query}),
        );
      }
      if (choice == ActionChoice.wifiSettings) {
        return await _invoke('wifiSettings', const {});
      }
      if (action is! UseFields) return ActionStatus.unsupported;
      final values = action.values;
      final args = switch (choice) {
        ActionChoice.maps => _select(values, ['latitude', 'longitude']),
        ActionChoice.dial => _select(values, ['number']),
        ActionChoice.sms => _select(values, ['number'], ['body']),
        ActionChoice.email => _select(
          values,
          ['recipient'],
          ['subject', 'body'],
        ),
        ActionChoice.contact => _select(values, ['name'], ['number', 'email']),
        ActionChoice.calendar => _calendar(values),
        ActionChoice.wifi => _wifi(values),
        _ => null,
      };
      return args == null
          ? ActionStatus.failed
          : await _invoke(choice.name, args);
    } on FormatException {
      return ActionStatus.failed;
    }
  }

  Future<ActionStatus> _browser(Uri uri) async {
    final openLink = _openLink;
    if (openLink == null) return _invoke('browser', {'url': uri.toString()});
    try {
      return await openLink(uri)
          ? ActionStatus.completed
          : ActionStatus.unsupported;
    } on PlatformException {
      return ActionStatus.failed;
    } on MissingPluginException {
      return ActionStatus.unsupported;
    }
  }

  Future<ActionStatus> _invoke(String kind, Map<String, Object> args) async {
    try {
      final reply = await _channel.invokeMethod<Object?>('performAction', {
        'kind': kind,
        'args': args,
      });
      return switch (reply) {
        {'status': final String status} =>
          ActionStatus.values.asNameMap()[status] ?? ActionStatus.failed,
        _ => ActionStatus.failed,
      };
    } on MissingPluginException {
      return ActionStatus.unsupported;
    } on PlatformException catch (error) {
      return switch (error.code) {
        'denied' => ActionStatus.denied,
        'unsupported' => ActionStatus.unsupported,
        _ => ActionStatus.failed,
      };
    }
  }
}

Map<String, Object>? _select(
  Map<String, String> values,
  List<String> required, [
  List<String> optional = const [],
]) {
  if (!required.every(values.containsKey)) return null;
  return {
    for (final key in [...required, ...optional])
      if (values[key] case final value?) key: value,
  };
}

Map<String, Object>? _wifi(Map<String, String> values) {
  final args = _select(values, ['ssid', 'security'], ['password']);
  final hidden = values['hidden'];
  if (args == null || (hidden != 'true' && hidden != 'false')) return null;
  return {...args, 'hidden': hidden == 'true'};
}

Map<String, Object>? _calendar(Map<String, String> values) {
  final start = values['start'];
  if (start == null) return null;
  final startTime = _calendarTime(start);
  if (startTime == null) return null;
  final end = values['end'];
  final allDay = start.length == 8;
  final endTime = end == null
      ? (allDay ? startTime.add(const Duration(days: 1)) : null)
      : _calendarTime(end);
  if (endTime == null || !endTime.isAfter(startTime)) return null;
  return {
    'startMillis': startTime.millisecondsSinceEpoch,
    'endMillis': endTime.millisecondsSinceEpoch,
    'allDay': allDay,
    ...?_select(values, [], ['title', 'location', 'description']),
  };
}

DateTime? _calendarTime(String value) {
  final match = _calendarDate.firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final hour = int.tryParse(match[4] ?? '') ?? 0;
  final minute = int.tryParse(match[5] ?? '') ?? 0;
  final second = int.tryParse(match[6] ?? '') ?? 0;
  if (value.length == 8 || match[7] == 'Z') {
    return DateTime.utc(year, month, day, hour, minute, second);
  }
  return DateTime(year, month, day, hour, minute, second);
}
