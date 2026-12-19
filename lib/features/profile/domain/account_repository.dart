typedef PostalAddress = ({String street, String complement, String postalCode, String city});
typedef PhoneChallenge = ({String id, String channel, int resendSeconds});
typedef AccountInfo = ({
  String publicId, String? firstName, String lastName, String email, String? phone,
  bool emailVerified, bool phoneVerified, bool verified, String role, String status,
  String? country, String? currency, DateTime? createdAt, PostalAddress address,
});

class AccountFailure implements Exception {
  const AccountFailure(this.code);
  final String code;
}

abstract interface class AccountRepository {
  Future<AccountInfo> read();
  Future<void> saveAddress(PostalAddress address);
  Future<PhoneChallenge> startChange(String number);
  Future<void> confirmChange(String id, String trustedCode, String smsCode);
}
