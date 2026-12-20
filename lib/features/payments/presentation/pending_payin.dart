import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import '../../../app/router/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../domain/mobile_money_sandbox_funding.dart';

/// Route-scoped. A payment intent is not a transaction and has no receipt.
class PendingPayin extends ChangeNotifier {
  PendingPayin(this.api);
  final MobileMoneySandboxFunding api;
  List<MobileMoneyFundingProgress> _payments = const [];
  List<MobileMoneyFundingProgress> get payments => _payments;
  MobileMoneyFundingProgress? get payment => _payments.isEmpty ? null : _payments.first;
  bool checking = false, failed = false, _closed = false;
  // Visibility no longer triggers automatic provider status requests.
  void setVisible(bool value) {}

  bool get visible => _payments.isNotEmpty;

  Future<void> refresh(Future<void> Function() reload, {bool automatic = false}) async {
    if (_closed) return;
    if (checking) {
      if (!automatic) _again = reload;
      return;
    }
    checking = true;
    final previous = _payments.map((p) => p.paymentIntentId).toSet();
    try {
      final source = api;
      var partial = false;
      final snapshots = <String, MobileMoneyFundingProgress>{};
      void merge(Iterable<MobileMoneyFundingProgress> rows) {
        for (final p in rows) {
          if (p.pending) {
            snapshots[p.paymentIntentId] = p;
          } else {
            snapshots.remove(p.paymentIntentId);
          }
        }
      }

      if (source is PendingPaymentHistory) {
        try {
          merge(await (source as PendingPaymentHistory).pendingPayments());
        } catch (_) {
          partial = true;
          merge(_payments);
        }
        if (_closed) return;
        // A missing or empty generic list does not prove that there are no
        // mobile deposits. This reads stored snapshots only, never provider status.
        try {
          final mobile = (await source.options()).activePayments;
          if (partial) snapshots.removeWhere((_, p) => p.mobileMoney);
          merge(mobile.where((p) => snapshots[p.paymentIntentId]?.mobileMoney != false));
        } catch (_) {
          if (partial) rethrow;
          partial = true;
          for (final p in _payments.where((p) => p.mobileMoney)) {
            snapshots.putIfAbsent(p.paymentIntentId, () => p);
          }
        }
      } else {
        merge((await source.options()).activePayments);
      }
      if (_closed) return;
      _payments = List.unmodifiable(snapshots.values);
      failed = partial;
      final remaining = _payments.map((p) => p.paymentIntentId).toSet();
      if (previous.difference(remaining).isNotEmpty) {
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
  if (!p.mobileMoney && p.pending) return l.transferTrackingPending;
  if (p.status == 'REFUND_PENDING') return l.payinRefundPending;
  if (p.terminal) return l.payinFailed;
  if (p.transferId != null || p.depositStatus == 'COMPLETED') return l.transferTrackingPending;
  return l.payinPending;
}

/// A pending intent is navigable, not an inline payment action in the history.
class PendingPayinCard extends StatelessWidget {
  const PendingPayinCard(this.tracker, this.reload, {super.key, this.payment});
  final MobileMoneyFundingProgress? payment;
  final PendingPayin tracker;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = payment ?? tracker.payment!;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.schedule_rounded)),
        title: Text(p.beneficiaryName ?? (p.mobileMoney ? 'Mobile Money' : l.transferDetailTitle)),
        subtitle: Text(p.amount != null && p.currency != null
            ? _amount(context, p.amount!, p.currency!) : p.maskedIban),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(l.transferStatusPending),
          const Icon(Icons.chevron_right),
        ]),
        onTap: () async {
          final transferId = await Navigator.of(context).push<String>(
            MaterialPageRoute(builder: (_) => PendingPayinDetail(api: tracker.api, payment: p)),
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
class PendingPayinDetail extends StatefulWidget {
  const PendingPayinDetail({super.key, required this.api, required this.payment, this.onLinked});
  final ValueChanged<String>? onLinked;
  final MobileMoneySandboxFunding api;
  final MobileMoneyFundingProgress payment;

  @override
  State<PendingPayinDetail> createState() => _PendingPayinDetailState();
}

class _PendingPayinDetailState extends State<PendingPayinDetail> {
  late MobileMoneyFundingProgress _payment = widget.payment;
  bool _checking = false;
  bool _failed = false, _requesting = false;
  bool _requested = false, _requestFailed = false;

  Future<void> _check() async {
    if (_checking || _requesting || !_payment.pending) return;
    setState(() { _checking = true; _failed = false; });
    try {
      final api = widget.api;
      final result = !_payment.mobileMoney && api is PendingPaymentHistory
          ? await (api as PendingPaymentHistory).pendingPayment(_payment.paymentIntentId)
          : await api.progress(_payment.paymentIntentId);
      if (!mounted) return;
      if (result.paymentIntentId != _payment.paymentIntentId) {
        throw StateError('Unexpected payment reference');
      }
      setState(() => _payment = result);
      if (result.transferId != null) {
        if (widget.onLinked != null) {
          widget.onLinked!(result.transferId!);
        } else {
          Navigator.of(context).pop(result.transferId);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _requestCancellation() async {
    if (_requesting || _checking || _requested || !_payment.canRequestCancellation) return;
    final api = widget.api;
    if (api is! PayinCancellationRequests) return;
    setState(() { _requesting = true; _requestFailed = false; });
    try {
      final l = AppLocalizations.of(context);
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(l.cancellationRequest),
          content: Text(l.cancellationConfirm),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(l.cancellationRequest)),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      await (api as PayinCancellationRequests).requestCancellation(
        _payment.paymentIntentId, mobileMoney: _payment.mobileMoney);
      if (mounted) setState(() => _requested = true);
    } catch (_) {
      if (mounted) setState(() => _requestFailed = true);
    } finally {
      if (mounted) setState(() => _requesting = false);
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
          Text(_payment.beneficiaryName ?? (_payment.mobileMoney ? 'Mobile Money' : l.transferDetailTitle), style: Theme.of(context).textTheme.titleLarge),
          if (_payment.amount != null && _payment.currency != null)
            ListTile(contentPadding: EdgeInsets.zero, title: Text(l.transferSent),
              trailing: Text(_amount(context, _payment.amount!, _payment.currency!))),
          if (_payment.receivedAmount != null && _payment.targetCurrency != null)
            ListTile(contentPadding: EdgeInsets.zero, title: Text(l.transferReceived),
              trailing: Text(_amount(context, _payment.receivedAmount!, _payment.targetCurrency!))),
          if (_payment.fee != null && _payment.currency != null)
            ListTile(contentPadding: EdgeInsets.zero, title: Text(l.transferFee),
              trailing: Text(_amount(context, _payment.fee!, _payment.currency!))),
          if (_payment.totalAmount != null && _payment.currency != null)
            ListTile(contentPadding: EdgeInsets.zero, title: Text(l.transferTotalAmount),
              trailing: Text(_amount(context, _payment.totalAmount!, _payment.currency!))),
          if (_payment.createdAt != null)
            Text(DateFormat.yMMMd(l.localeName).add_jm().format(_payment.createdAt!.toLocal())),
          const SizedBox(height: 16),
          if (_payment.maskedIban.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.bankIbanLabel),
            trailing: Text(_payment.maskedIban, textDirection: TextDirection.ltr),
          ),
          const Divider(),
          Text(payinMessage(l, _payment)),
          if (_failed) Text(l.homeUnexpectedError),
          if (_requested || _payment.cancellationRequested) Text(l.cancellationRequested),
          if (_requestFailed) Text(l.cancellationUnavailable),
          const SizedBox(height: 24),
          if (_payment.pending)
            FilledButton(
              onPressed: _checking || _requesting ? null : _check,
              child: _checking ? const SizedBox(height: 20, width: 20,
                child: CircularProgressIndicator(strokeWidth: 2)) : Text(l.payinCheckStatus),
            ),
          if (_payment.transferId != null)
            FilledButton(onPressed: () {
              if (widget.onLinked != null) {
                widget.onLinked!(_payment.transferId!);
              } else {
                Navigator.of(context).pop(_payment.transferId);
              }
            }, child: Text(l.transferDetailTitle)),
          if (widget.api is PayinCancellationRequests &&
              !_requested && _payment.canRequestCancellation)
            OutlinedButton(onPressed: _checking || _requesting ? null : _requestCancellation,
              child: Text(l.cancellationRequest)),
        ],
      )),
    );
  }
}

String _amount(BuildContext context, num value, String currency) =>
    NumberFormat.simpleCurrency(locale: Localizations.localeOf(context).toLanguageTag(),
      name: currency, decimalDigits: currency == 'XAF' || currency == 'XOF' ? 0 : 2).format(value);
