import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final subscription = {
    'the weekly USD baseline': r'\$1\.99 weekly|weekly \| \$1\.99 \|',
    'the monthly USD baseline': r'\$4\.99 monthly|monthly \| \$4\.99 \|',
    'the annual USD baseline': r'\$29\.99 annually|annual \| \$29\.99 \|',
    'store-confirmed trial eligibility and duration':
        r'eligible seven-day free trial.{0,130}\bstore\b',
    'localized price': r'localized price',
    'automatic renewal': r'automatically renews?',
    'cancellation before renewal': r'cancel before renewal',
    'cancellation in the original store':
        r'\*\*Manage subscription\*\* to cancel in the original store',
    'restoration using the original store account':
        r'\*\*Restore purchases\*\* with the original store account',
    'read, export and delete access after expiry':
        r'expir(?:y|e)[^.!?]+(?:view, export and delete) existing records',
  };
  final dataPractices = {
    'account-free use': r'no app account is required',
    'on-device decoding': r'decod(?:es|ing)[^.]+on your device',
    'purchase metadata processing by RevenueCat':
        r'RevenueCat[^.]+purchase metadata',
    'user-initiated browser lookups':
        r'browser lookup[^.]+\bconfirm\b|\bconfirm\b[^.]+browser lookup',
    'camera permission purpose': r'camera access[^.]+scan',
    'photo permission purpose': r'photo access[^.]+scan',
    'opt-in history capture':
        r'history capture is opt-in|enable History capture',
    'clear history': r'clear (?:your )?history',
  };

  final disclosures = {
    ...subscription,
    ...dataPractices,
    'Apple App Privacy declaration': r'Apple App Privacy',
    'Google Play Data safety declaration': r'Google Play Data safety',
  };

  const path = 'README.md';
  group('Store disclosure checklist', () {
    late String content;
    setUpAll(() {
      final file = File(path);
      expect(file.existsSync(), isTrue);
      final readme = file.readAsStringSync();
      const heading = '## Store disclosure checklist';
      expect(readme.contains(heading), isTrue);
      content = readme.split(heading).last.replaceAll(RegExp(r'\s+'), ' ');
    });

    for (final MapEntry(key: disclosure, value: pattern)
        in disclosures.entries) {
      test('discloses $disclosure', () {
        expect(
          RegExp(pattern, caseSensitive: false).hasMatch(content),
          isTrue,
          reason: '$path is missing $disclosure.',
        );
      });
    }
  });
}
