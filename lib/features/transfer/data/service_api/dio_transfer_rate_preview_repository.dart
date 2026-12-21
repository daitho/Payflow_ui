import 'package:dio/dio.dart';
import '../../domain/model/transfer_quote.dart';
import '../../domain/model/transfer_rate_preview.dart';

class DioTransferRatePreviewRepository implements TransferRatePreviewRepository {
  final Dio _dio;
  const DioTransferRatePreviewRepository(this._dio);
  @override
  Future<TransferRatePreview> read(String beneficiaryId, String destinationId) async {
    final data = (await _dio.get<Map<String, dynamic>>('/api/v1/transfer-quotes/preview-rate',
      queryParameters: {'beneficiaryId': beneficiaryId, 'destinationId': destinationId})).data!;
    final rate = data['rate'] as Map;
    final methods = data['allowedFundingMethods'] as List;
    return TransferRatePreview(sourceCurrency: rate['sourceCurrency'] as String,
      targetCurrency: rate['targetCurrency'] as String, rate: rate['customerRate'] as String,
      sourcePrecision: rate['sourcePrecision'] as int, targetPrecision: rate['targetPrecision'] as int,
      expiresAt: DateTime.parse(rate['expiresAt'] as String),
      methods: TransferFundingMethod.values.where((m) => methods.contains(m.apiValue)).toList());
  }
}
