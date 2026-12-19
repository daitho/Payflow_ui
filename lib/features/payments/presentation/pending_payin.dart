import 'dart:async';
import '../domain/payin_poll.dart';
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
  final _poll = PayinPoll();
  void setVisible(bool value) => _poll.setVisible(value);

  bool get visible => payment?.pending == true;

  Future<void> refresh(Future<void> Function() reload, {bool automatic = false}) async {
    if (_closed) return;
    if (checking) {
      if (!automatic) _again = reload;
      return;
    }
    _poll.cancel(reset: !automatic);
    checking = true;
    final previous = payment;
    try {
      final current = automatic && previous != null
          ? await api.progress(previous.paymentIntentId)
          : (await api.options()).activePayment;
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
        } else if (visible) {
          _poll.schedule(() => refresh(reload, automatic: true));
        }
      }
    }
  }

  Future<void> Function()? _again;

  @override
  void dispose() {
    _closed = true;
    _poll.cancel();
    super.dispose();
  }
}

String payinMessage(AppLocalizations l, MobileMoneyFundingProgress p) {
  if (p.status == 'REFUND_PENDING') return l.payinRefundPending;
  if (p.terminal) return l.payinFailed;
  if (p.transferId != null || p.depositStatus == 'COMPLETED') return l.transferTrackingPending;
  return l.payinPending;
}

class PendingPayinCard extends StatelessWidget {
  const PendingPayinCard(this.tracker, this.reload, {super.key});
  final PendingPayin tracker;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = tracker.payment!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.schedule_rounded),
            const SizedBox(width: 8),
            Expanded(child: Text('Mobile Money · ${l.transferStatusPending}',
                style: Theme.of(context).textTheme.titleSmall)),
          ]),
          const SizedBox(height: 8),
          Text(p.maskedIban, textDirection: TextDirection.ltr),
          Text(payinMessage(l, p)),
          if (tracker.failed) Text(l.homeUnexpectedError),
          TextButton.icon(
            icon: const Icon(Icons.refresh),
            label: Text(l.payinCheckStatus),
            onPressed: () async {
              final latest = await tracker.api.progress(p.paymentIntentId)
                  .then<MobileMoneyFundingProgress?>((v) => v, onError: (_) => null);
              if (!context.mounted) return;
              if (latest == null) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.homeUnexpectedError)));
                return;
              }
              final id = latest.transferId;
              if (id != null) {
                await context.push(AppRoutes.transactionDetailPath(id));
              } else {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(payinMessage(l, latest))));
              }
              if (context.mounted) await tracker.refresh(reload);
            },
          ),
        ]),
      ),
    );
  }
}
