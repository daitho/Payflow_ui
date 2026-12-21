import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import '../domain/mobile_money_sandbox_funding.dart';
import '../../transfer/domain/exception/transfer_exception.dart';

class PawaPaySandboxFundingService implements MobileMoneySandboxFunding, DraftFundingSources, PayinCancellationRequests, PendingPaymentHistory {
  final Dio _dio;
  const PawaPaySandboxFundingService(this._dio);
  static const _path = '/api/v1/payments/pawapay-sandbox';
  @override
  Future<MobileMoneyFundingOptions> options() => _options(includePending: true);

  @override
  Future<MobileMoneyFundingOptions> fundingSources() => _options(includePending: false);

  Future<MobileMoneyFundingOptions> _options({required bool includePending}) => _guard(() async {
    final data = (await _dio.get<Map<String, dynamic>>('$_path/options',
      queryParameters: includePending ? null : const {'includePending': false})).data!;
    return MobileMoneyFundingOptions(enabled: data['enabled'] == true,
      operatorSelectionRequired: data['operatorSelectionRequired'] == true,
      sourceCurrency: data['sourceCurrency'] as String?,
      activePayments: (data['activePayments'] as List?)?.map((raw) =>
          _progress(Map<String, dynamic>.from(raw as Map))).toList(growable: false),
      activePayment: data['activePayment'] == null ? null : _progress(Map<String,dynamic>.from(data['activePayment'] as Map)),
      providers: (data['providers'] as List).map((raw) {
        final p = Map<String,dynamic>.from(raw as Map);
        return MobileMoneyFundingOption(provider: p['provider'] as String,
          label: p['label'] as String, countryCode: p['countryCode'] as String,
          currency: p['currency'] as String, maskedPhone: p['maskedPhone'] as String);
      }).toList(growable: false));
  });
  @override
  Future<MobileMoneyFundingProgress> start({required String quoteId,
      required String provider, required String idempotencyKey, String? duplicateConfirmation}) => _guard(() async {
    final data = (await _dio.post<Map<String,dynamic>>(_path,
      data: {'quoteId': quoteId, 'provider': provider},
      options: Options(headers: {'Idempotency-Key': idempotencyKey,
        if (duplicateConfirmation != null) 'X-Duplicate-Confirmation': duplicateConfirmation}))).data!;
    return _progress(data);
  });
  @override
  Future<MobileMoneyFundingProgress> progress(String paymentId) => _guard(() async =>
    _progress((await _dio.get<Map<String,dynamic>>('$_path/$paymentId')).data!));
  MobileMoneyFundingProgress _progress(Map<String,dynamic> data, {bool requireSandbox = true}) {
    if (requireSandbox && data['sandbox'] != true) throw const TransferException(TransferFailure.invalidResponse);
    if (kDebugMode) {
      debugPrint('[PAYIN] status=${data['status']} deposit=${data['depositStatus']} '
          'bank=${data['bankStatus']} linked=${data['transferId'] != null}');
    }
    return MobileMoneyFundingProgress(paymentIntentId: data['paymentIntentId'] as String,
      status: data['status'] as String, depositId: data['depositId'] as String? ?? '',
      depositStatus: data['depositStatus'] as String? ?? '', bankStatus: data['bankStatus'] as String? ?? '',
      maskedIban: data['maskedIban'] as String? ?? '', transferId: data['transferId'] as String?,
      quoteId: data['quoteId'] as String?, beneficiaryName: data['beneficiaryName'] as String?,
      beneficiaryId: data['beneficiaryId'] as String?,
      amount: data['amount'] as num?, currency: data['currency'] as String?,
      receivedAmount: data['receivedAmount'] as num?, targetCurrency: data['targetCurrency'] as String?,
      fee: data['fee'] as num?, totalAmount: data['totalAmount'] as num?,
      createdAt: DateTime.tryParse(data['createdAt'] as String? ?? ''),
      cancellationRequested: data['cancellationRequested'] == true,
      paymentMethod: data['paymentMethod'] as String?);
  }
  @override
  Future<List<MobileMoneyFundingProgress>> pendingPayments() => _guard(() async {
    final data = (await _dio.get<List<dynamic>>('/api/v1/transfers/pending-payments')).data;
    if (data == null) throw const TransferException(TransferFailure.invalidResponse);
    return data.map((raw) => _progress(Map<String, dynamic>.from(raw as Map),
      requireSandbox: false)).toList(growable: false);
  });

  @override
  Future<MobileMoneyFundingProgress> pendingPayment(String paymentId) => _guard(() async {
    final data = (await _dio.get<Map<String, dynamic>>(
      '/api/v1/transfers/pending-payments/$paymentId')).data;
    if (data == null) throw const TransferException(TransferFailure.invalidResponse);
    return _progress(data, requireSandbox: false);
  });

  @override
  Future<void> requestCancellation(String paymentId, {bool mobileMoney = true}) => _guard(() async {
    final path = mobileMoney ? _path : '/api/v1/payment-intents';
    final data = (await _dio.post<Map<String, dynamic>>(
      '$path/$paymentId/cancellation-requests')).data;
    if (data?['status'] != 'REQUESTED') {
      throw const TransferException(TransferFailure.invalidResponse);
    }
  });

  Future<T> _guard<T>(Future<T> Function() run) async {
    try { return await run(); }
    on DioException catch(e) {
      throw TransferException(switch(e.response?.statusCode) {
        401 => TransferFailure.sessionExpired,
        409 => e.response?.data is Map && e.response?.data['code'] == 'DUPLICATE_CONFIRMATION_REQUIRED'
            ? TransferFailure.duplicateConfirmationRequired : TransferFailure.conflict,
        422 => TransferFailure.invalid,
        503 => TransferFailure.providerUnavailable,
        _ => e.response == null ? TransferFailure.network : TransferFailure.server,
      });
    }
  }
}
