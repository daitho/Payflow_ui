class MobileMoneyFundingOption {
  final String provider, label, countryCode, currency, maskedPhone;
  const MobileMoneyFundingOption({required this.provider, required this.label,
    required this.countryCode, required this.currency, required this.maskedPhone});
}

class MobileMoneyFundingProgress {
  final String paymentIntentId, status, depositId, depositStatus, bankStatus, maskedIban;
  final String? transferId, quoteId, beneficiaryName, beneficiaryId, currency, targetCurrency, paymentMethod;
  final num? amount, receivedAmount, fee, totalAmount;
  final DateTime? createdAt;
  final bool cancellationRequested;
  const MobileMoneyFundingProgress({required this.paymentIntentId, required this.status,
    required this.depositId, required this.depositStatus, required this.bankStatus,
    required this.maskedIban, this.transferId, this.quoteId, this.beneficiaryName,
    this.beneficiaryId, this.currency, this.targetCurrency, this.amount,
    this.receivedAmount, this.fee, this.totalAmount, this.createdAt,
    this.cancellationRequested = false, this.paymentMethod});
  bool get terminal => const ['FAILED', 'REFUNDED', 'CANCELLED', 'EXPIRED'].contains(status);
  bool get mobileMoney => paymentMethod == null || paymentMethod == 'MOBILE_MONEY';
  bool get canRequestCancellation => pending && !cancellationRequested && status != 'REFUND_PENDING';
  bool get pending => !terminal && transferId == null;
}

class MobileMoneyFundingOptions {
  final bool enabled;
  final bool operatorSelectionRequired;
  final String? sourceCurrency;
  final List<MobileMoneyFundingOption> providers;
  final MobileMoneyFundingProgress? activePayment;
  final List<MobileMoneyFundingProgress>? _activePayments;
  List<MobileMoneyFundingProgress> get activePayments =>
      _activePayments ?? (activePayment == null ? const [] : [activePayment!]);
  const MobileMoneyFundingOptions({required this.enabled, this.operatorSelectionRequired = false, this.sourceCurrency,
    this.providers = const [], this.activePayment, List<MobileMoneyFundingProgress>? activePayments})
      : _activePayments = activePayments;
}

abstract interface class DraftFundingSources {
  Future<MobileMoneyFundingOptions> fundingSources();
}

abstract class MobileMoneySandboxFunding {
  Future<MobileMoneyFundingOptions> options();
  Future<MobileMoneyFundingProgress> start({required String quoteId,
    required String provider, required String idempotencyKey, String? duplicateConfirmation});
  Future<MobileMoneyFundingProgress> progress(String paymentId);
}

/// Optional capability kept separate from funding/verification.
abstract interface class PayinCancellationRequests {
  Future<void> requestCancellation(String paymentId, {bool mobileMoney = true});
}


/// Read model of submitted payments that have not yet produced a transfer.
abstract interface class PendingPaymentHistory {
  Future<List<MobileMoneyFundingProgress>> pendingPayments();
  Future<MobileMoneyFundingProgress> pendingPayment(String paymentId);
}
