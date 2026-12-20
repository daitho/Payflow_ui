import '../model/transfer_quote.dart';

abstract interface class TransferRepository {
  Future<DuplicateTransferCheck> checkDuplicate(String quoteId);

  Future<TransferQuote> createQuote({
    required String beneficiaryId,
    required String destinationId,
    num? sentAmount,
    num? receivedAmount,
    required String sentCurrency,
  });

  Future<PaypalPaymentIntent> createPaypalPayment({
    required String quoteId,
    required String idempotencyKey,
    String? duplicateConfirmation,
  });

  Future<PaypalPaymentIntent> capturePaypalPayment({
    required String paymentIntentId,
    required String idempotencyKey,
  });

  Future<ConfirmedTransfer> confirm({
    required String quoteId,
    required TransferFundingMethod fundingMethod,
    String? paymentIntentId,
    String? cardId,
    required String idempotencyKey,
    String? duplicateConfirmation,
  });
}
