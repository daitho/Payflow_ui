import 'package:dio/dio.dart';

import '../../domain/model/transfer_quote.dart';
import '../dto/transfer_quote_dto.dart';

class TransferApiService {
  final Dio _dio;
  const TransferApiService(this._dio);

  Future<DuplicateTransferCheck> checkDuplicate(String quoteId) async {
    final data = (await _dio.get<Map<String, dynamic>>(
      '/api/v1/transfers/duplicate-check',
      queryParameters: {'quoteId': quoteId},
    )).data;
    if (data == null) throw StateError('Empty duplicate check response');
    final warning = switch (data['warning']) {
      'NONE' => DuplicateWarning.none,
      'PENDING' => DuplicateWarning.pending,
      'RECENT_COMPLETED' => DuplicateWarning.recentCompleted,
      _ => throw StateError('Invalid duplicate check warning'),
    };
    final token = data['confirmationToken'] as String?;
    if (warning != DuplicateWarning.none && (token == null || token.isEmpty)) {
      throw StateError('Missing duplicate confirmation');
    }
    return DuplicateTransferCheck(warning, confirmationToken: token);
  }

  Future<TransferQuoteDto> createQuote({
    required String beneficiaryId,
    required String destinationId,
    num? sentAmount,
    num? receivedAmount,
    required String sentCurrency,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/transfer-quotes',
      data: {
        'beneficiaryId': beneficiaryId,
        'destinationId': destinationId,
        if (sentAmount != null) 'sentAmount': sentAmount,
        if (receivedAmount != null) 'receivedAmount': receivedAmount,
        'sentCurrency': sentCurrency,
      },
    );
    final data = response.data;
    if (data == null) throw StateError('Empty transfer quote response');
    return TransferQuoteDto(data);
  }

  Future<PaypalPaymentIntentDto> createPaypalPayment({
    required String quoteId,
    required String idempotencyKey,
    String? duplicateConfirmation,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/payment-intents/paypal',
      data: {'quoteId': quoteId},
      options: Options(headers: {'Idempotency-Key': idempotencyKey,
        if (duplicateConfirmation != null) 'X-Duplicate-Confirmation': duplicateConfirmation}),
    );
    final data = response.data;
    if (data == null) throw StateError('Empty PayPal payment response');
    return PaypalPaymentIntentDto(data);
  }

  Future<PaypalPaymentIntentDto> capturePaypalPayment({
    required String paymentIntentId,
    required String idempotencyKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/payment-intents/paypal/$paymentIntentId/capture',
      options: Options(headers: {'Idempotency-Key': idempotencyKey}),
    );
    final data = response.data;
    if (data == null) throw StateError('Empty PayPal capture response');
    return PaypalPaymentIntentDto(data);
  }

  Future<ConfirmedTransferDto> confirm({
    required String quoteId,
    required TransferFundingMethod fundingMethod,
    String? paymentIntentId,
    String? cardId,
    required String idempotencyKey,
    String? duplicateConfirmation,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/transfers',
      data: {
        'quoteId': quoteId,
        'paymentMethod': fundingMethod.apiValue,
        if (paymentIntentId != null) 'paymentIntentId': paymentIntentId,
        if (cardId != null) 'cardId': cardId,
      },
      options: Options(headers: {'Idempotency-Key': idempotencyKey,
        if (duplicateConfirmation != null) 'X-Duplicate-Confirmation': duplicateConfirmation}),
    );
    final data = response.data;
    if (data == null) throw StateError('Empty transfer response');
    return ConfirmedTransferDto(data);
  }
}
