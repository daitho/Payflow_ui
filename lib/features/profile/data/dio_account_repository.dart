import 'package:dio/dio.dart';
import '../domain/account_repository.dart';

class DioAccountRepository implements AccountRepository {
  DioAccountRepository(this._dio);
  final Dio _dio;
  static const _path = '/api/v1/account/information';

  Future<T> _request<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on DioException catch (e) {
      final body = e.response?.data;
      throw AccountFailure(body is Map ? body['code']?.toString() ?? '' : '');
    }
  }

  @override
  Future<AccountInfo> read() => _request(() async {
    final u = (await _dio.get<Map<String, dynamic>>(_path)).data!;
    final a = u['address'] as Map? ?? const {};
    return (
      publicId: u['publicId'] as String, firstName: u['firstName'] as String?,
      lastName: u['lastName'] as String, email: u['email'] as String, phone: u['phone'] as String?,
      emailVerified: u['emailVerified'] == true, phoneVerified: u['phoneVerified'] == true,
      verified: u['verified'] == true, role: u['role'] as String, status: u['status'] as String,
      country: u['country'] as String?, currency: u['currency'] as String?,
      createdAt: DateTime.tryParse(u['createdAt'] ?? '')?.toLocal(),
      address: (street: a['street'] as String? ?? '', complement: a['complement'] as String? ?? '',
        postalCode: a['postalCode'] as String? ?? '', city: a['city'] as String? ?? ''),
    );
  });

  @override
  Future<void> saveAddress(PostalAddress address) => _request(() async {
    await _dio.put<void>('$_path/address', data: {
      'street': address.street, 'complement': address.complement,
      'postalCode': address.postalCode, 'city': address.city,
    });
  });

  @override
  Future<PhoneChallenge> startChange(String number) => _request(() async {
    final r = (await _dio.post<Map<String, dynamic>>('$_path/phone', data: {'phone': number})).data!;
    return (id: r['id'] as String, channel: r['channel'] as String, resendSeconds: r['resendSeconds'] as int);
  });

  @override
  Future<void> confirmChange(String id, String trustedCode, String smsCode) => _request(() async {
    await _dio.post<void>('$_path/phone/confirm', data: {
      'id': id, 'trustedCode': trustedCode, 'smsCode': smsCode,
    });
  });
}
