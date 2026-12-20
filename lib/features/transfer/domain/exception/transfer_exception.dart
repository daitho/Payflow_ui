enum TransferFailure {
  invalid,
  sessionExpired,
  notFound,
  conflict,
  duplicateConfirmationRequired,
  quoteExpired,
  feeUnavailable,
  rateUnavailable,
  corridorUnavailable,
  amountBelowMinimum,
  amountAboveMaximum,
  unavailable,
  payoutUnavailable,
  providerUnavailable,
  paymentNotCompleted,
  network,
  timeout,
  server,
  invalidResponse,
  unexpected,
}

class TransferException implements Exception {
  final TransferFailure failure;
  const TransferException(this.failure);
}
