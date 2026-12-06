import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/store_adapter.dart';
import 'package:url_launcher/url_launcher.dart';

class PaywallPage extends StatefulWidget {
  const PaywallPage({super.key, required this.entitlement});

  final EntitlementController entitlement;

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage> {
  static const _privacy = String.fromEnvironment('QRSCANNER_PRIVACY_URL');
  static const _terms = String.fromEnvironment('QRSCANNER_TERMS_URL');

  List<BillingPlan> _plans = [];
  BillingPlan? _selected;
  String? _message;
  bool _loading = true;
  bool _busy = false;

  StoreAdapter get _store => widget.entitlement.store;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({String? notice}) async {
    setState(() {
      _loading = true;
      _selected = null;
      _plans = [];
      _message = notice;
    });
    try {
      final plans = await _store.fetchOfferings();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        if (plans.isEmpty && notice == null) {
          _message = 'Plans are unavailable. Check your connection and retry.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Plans are unavailable. Check your connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _checkout() async {
    final selected = _selected;
    if (_busy || _loading || selected == null) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Confirm ${_name(selected.period).toLowerCase()} plan'),
          content: SingleChildScrollView(child: Text(_termsFor(selected))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue to store'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      final result = await _store.purchase(selected);
      if (!mounted) return;
      switch (result.status) {
        case PurchaseStatus.completed:
          await widget.entitlement.apply(result.proof);
          if (!mounted) return;
          setState(
            () => _message = widget.entitlement.value
                ? 'Full access is active.'
                : 'Purchase received. Waiting for verified access.',
          );
        case PurchaseStatus.canceled:
          setState(() => _message = 'Checkout canceled. You can try again.');
        case PurchaseStatus.pending:
          setState(
            () => _message = 'The store is still processing this purchase.',
          );
        case PurchaseStatus.changed:
          await _load(
            notice: 'The store offer changed. Review the current terms.',
          );
        case PurchaseStatus.unavailable:
          setState(
            () => _message = 'The store is unavailable. You can try again.',
          );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'The store is unavailable. You can try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final proof = await _store.restore();
      await widget.entitlement.apply(proof);
      if (!mounted) return;
      setState(
        () => _message = switch (proof) {
          UnavailableProof() =>
            'Could not verify purchases. Check your connection and retry.',
          _ when widget.entitlement.value => 'Full access restored.',
          _ => 'The store has no active subscription for this account.',
        },
      );
    } catch (_) {
      if (mounted)
        setState(
          () => _message = 'Could not restore purchases. You can retry.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manage() async {
    try {
      if (await _store.manage()) return;
    } catch (_) {
      // The store may be unavailable on this device.
    }
    if (mounted)
      setState(() => _message = 'Could not open subscription management.');
  }

  static String _name(BillingPeriod period) => switch (period) {
    BillingPeriod.weekly => 'Weekly',
    BillingPeriod.monthly => 'Monthly',
    BillingPeriod.yearly => 'Yearly',
  };

  static String _interval(BillingPeriod period) => switch (period) {
    BillingPeriod.weekly => 'week',
    BillingPeriod.monthly => 'month',
    BillingPeriod.yearly => 'year',
  };

  static String _termsFor(BillingPlan plan) {
    final renewal = '${plan.price} per ${_interval(plan.period)}';
    final billing = plan.hasTrial
        ? '7-day free trial with full access, then $renewal.'
        : 'Full access for $renewal, charged when you subscribe.';
    return '$billing The subscription renews automatically. Cancel in your '
        'original store account before renewal to avoid the next charge.';
  }

  static Uri? _policy(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }

  Future<void> _openPolicy(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The browser can be unavailable on a managed device.
    }
    if (mounted) setState(() => _message = 'Could not open this link.');
  }

  @override
  Widget build(BuildContext context) {
    final privacy = _policy(_privacy);
    final terms = _policy(_terms);
    return Scaffold(
      appBar: AppBar(title: const Text('Subscription')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Full access',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const Text('Scan codes, create QR codes, and collect batches.'),
                if (_loading) const LinearProgressIndicator(),
                for (final plan in _plans)
                  ListTile(
                    selected: _selected == plan,
                    leading: Icon(
                      _selected == plan
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(_name(plan.period)),
                    subtitle: Text(
                      '${plan.price} per ${_interval(plan.period)}'
                      '${plan.hasTrial ? '\n7-day free trial' : ''}',
                    ),
                    onTap: _busy
                        ? null
                        : () => setState(() {
                            _selected = plan;
                            _message = null;
                          }),
                  ),
                if (_selected case final selected?) ...[
                  const SizedBox(height: 8),
                  Text(_termsFor(selected)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy ? null : _checkout,
                    child: const Text('Review purchase'),
                  ),
                ],
                if (!_loading && _plans.isEmpty)
                  OutlinedButton(
                    onPressed: _busy ? null : _load,
                    child: const Text('Retry plans'),
                  ),
                if (_message case final message?)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(message)),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : _restore,
                      child: const Text('Restore purchases'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _manage,
                      child: const Text('Manage subscription'),
                    ),
                    if (privacy != null)
                      TextButton(
                        onPressed: () => _openPolicy(privacy),
                        child: const Text('Privacy policy'),
                      ),
                    if (terms != null)
                      TextButton(
                        onPressed: () => _openPolicy(terms),
                        child: const Text('Terms of use'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
