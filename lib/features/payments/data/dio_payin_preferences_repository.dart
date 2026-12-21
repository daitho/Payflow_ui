import 'package:dio/dio.dart';
import '../domain/payin_preferences_repository.dart';

class DioPayinPreferencesRepository implements PayinPreferencesRepository {
  final Dio _dio;
  const DioPayinPreferencesRepository(this._dio);
  static const _path = '/api/v1/account/payin-preferences';
  @override
  Future<List<PayinOperator>> operators(String country) async {
    final result = await _dio.get<List<dynamic>>('/api/v1/countries/$country/payin-operators');
    return result.data!.map((e) => PayinOperator.fromJson(e as Map)).toList(growable: false);
  }
  @override
  Future<PayinPreferences> read() async =>
      PayinPreferences.fromJson((await _dio.get<Map<String, dynamic>>(_path)).data!);
  @override
  Future<PayinPreferences> select(String code) async =>
      PayinPreferences.fromJson((await _dio.put<Map<String, dynamic>>(
        '$_path/mobile-money', data: {'operatorCode': code})).data!);
}
