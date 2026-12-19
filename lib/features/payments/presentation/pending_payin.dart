import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/mobile_money_sandbox_funding.dart';

/// Route-scoped. A payment intent is not a transaction and has no receipt.
class PendingPayin extends ChangeNotifier {
  PendingPayin(this.api);
  final MobileMoneySandboxFunding api;
  MobileMoneyFundingProgress? payment;
  bool checking = false, failed = false, _closed = false;
  // Visibility no longer triggers automatic provider status requests.
  void setVisible(bool value) {}

  bool get visible => payment?.pending == true;

  Future<void> refresh(Future<void> Function() reload, {bool automatic = false}) async {
    if (_closed) return;
    if (checking) {
      if (!automatic) _again = reload;
      return;
    }
    checking = true;
    final previous = payment;
    try {
      final current = (await api.options()).activePayment;
      if (_closed) return;
      payment = current;
      failed = false;
      if (previous?.pending == true &&
          (current?.pending != true || current?.paymentIntentId != previous?.paymentIntentId)) {
        await reload();
      }
    } catch (_) {
      // Keep the last known intent on a transient error.
      failed = true;
    } finally {
      checking = false;
      if (!_closed) {
        notifyListeners();
        final next = _again;
        _again = null;
        if (next != null) {
          unawaited(refresh(next));
        }
      }
    }
  }

  Future<void> Function()? _again;

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

String payinMessage(AppLocalizations l, MobileMoneyFundingProgress p) {
  if (p.status == 'REFUND_PENDING') return l.payinRefundPending;
  if (p.terminal) return l.payinFailed;
  if (p.transferId != null || p.depositStatus == 'COMPLETED') return l.transferTrackingPending;
  return l.payinPending;
}

/// A pending intent is navigable, not an inline payment action in the history.
class PendingPayinCard extends StatelessWidget {
  const PendingPayinCard(this.tracker, this.reload, {super.key});
  final PendingPayin tracker;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = tracker.payment!;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.schedule_rounded)),
        title: const Text('Mobile Money'),
        subtitle: Text(p.maskedIban, textDirection: TextDirection.ltr),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(l.transferStatusPending),
          const Icon(Icons.chevron_right),
        ]),
        onTap: () async {
          final transferId = await Navigator.of(context).push<String>(
            MaterialPageRoute(builder: (_) => _PendingPayinDetail(api: tracker.api, payment: p)),
          );
          if (!context.mounted) return;
          if (transferId != null) {
            await context.push(AppRoutes.transactionDetailPath(transferId));
          }
          if (context.mounted) await tracker.refresh(reload);
        },
      ),
    );
  }
}

/// Accessing the detail only renders the stored snapshot. The user explicitly
/// initiates a GET; no POST or periodic status checks are issued here.
class _PendingPayinDetail extends StatefulWidget {
  const _PendingPayinDetail({required this.api, required this.payment});
  final MobileMoneySandboxFunding api;
  final MobileMoneyFundingProgress payment;

  @override
  State<_PendingPayinDetail> createState() => _PendingPayinDetailState();
}

class _PendingPayinDetailState extends State<_PendingPayinDetail> {
  late MobileMoneyFundingProgress _payment = widget.payment;
  bool _checking = false;
  bool _failed = false;

  Future<void> _check() async {
    if (_checking || !_payment.pending) return;
    setState(() { _checking = true; _failed = false; });
    try {
      final result = await widget.api.progress(_payment.paymentIntentId);
      if (!mounted) return;
      if (result.paymentIntentId != _payment.paymentIntentId) {
        throw StateError('Unexpected payment reference');
      }
      setState(() => _payment = result);
      if (result.transferId != null) Navigator.of(context).pop(result.transferId);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.transferDetailTitle)),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Mobile Money', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.bankIbanLabel),
            trailing: Text(_payment.maskedIban, textDirection: TextDirection.ltr),
          ),
          const Divider(),
          Text(payinMessage(l, _payment)),
          if (_failed) Text(l.homeUnexpectedError),
          const SizedBox(height: 24),
          if (_payment.pending)
            FilledButton(
              onPressed: _checking ? null : _check,
              child: _checking ? const SizedBox(height: 20, width: 20,
                child: CircularProgressIndicator(strokeWidth: 2)) : Text(l.payinCheckStatus),
            ),
        ],
      )),
    );
  }
}
