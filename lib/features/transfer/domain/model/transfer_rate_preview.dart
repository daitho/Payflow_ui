import 'transfer_quote.dart';

class TransferRatePreview {
  final String sourceCurrency, targetCurrency, rate;
  final int sourcePrecision, targetPrecision;
  final DateTime expiresAt;
  final List<TransferFundingMethod> methods;
  const TransferRatePreview({required this.sourceCurrency, required this.targetCurrency,
    required this.rate, required this.sourcePrecision, required this.targetPrecision,
    required this.expiresAt, required this.methods});
  bool get valid => DateTime.now().isBefore(expiresAt);
}
abstract interface class TransferRatePreviewRepository {
  Future<TransferRatePreview> read(String beneficiaryId, String destinationId);
}
