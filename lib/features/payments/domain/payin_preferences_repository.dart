class PayinOperator {
  final String code, label;
  const PayinOperator(this.code, this.label);
  factory PayinOperator.fromJson(Map json) =>
      PayinOperator(json['code'] as String, json['label'] as String);
}
class PayinPreferences {
  final String? operatorCode;
  final bool phoneVerified, cardAvailable;
  final List<PayinOperator> operators;
  const PayinPreferences({this.operatorCode, required this.phoneVerified,
    required this.cardAvailable, required this.operators});
  factory PayinPreferences.fromJson(Map json) => PayinPreferences(
    operatorCode: json['operatorCode'] as String?,
    phoneVerified: json['phoneVerified'] == true,
    cardAvailable: json['cardAvailable'] == true,
    operators: (json['operators'] as List).map((e) => PayinOperator.fromJson(e as Map)).toList(growable: false));
}
abstract interface class PayinPreferencesRepository {
  Future<List<PayinOperator>> operators(String country);
  Future<PayinPreferences> read();
  Future<PayinPreferences> select(String code);
}
