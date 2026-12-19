import 'package:flutter/foundation.dart';
import '../../domain/account_repository.dart';

class AccountViewModel extends ChangeNotifier {
  AccountViewModel(this._repository, this._syncPhone);
  final AccountRepository _repository;
  final void Function(String, String?, bool) _syncPhone;
  AccountInfo? account;
  PhoneChallenge? challenge;
  String? pendingNumber;
  bool _disposed = false;

  Future<void> load() async {
    final info = await _repository.read();
    if (_disposed) return;
    account = info;
    _syncPhone(info.publicId, info.phone, info.phoneVerified);
    notifyListeners();
  }

  Future<void> saveAddress(PostalAddress address) async {
    await _repository.saveAddress(address);
    if (!_disposed) _apply(address: address);
  }

  static String normalizePhone(String input) {
    final number = input.replaceAll(RegExp(r'[\s().-]'), '');
    if (!RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(number)) {
      throw const AccountFailure('format');
    }
    return number;
  }

  Future<void> send(String input) async {
    final number = normalizePhone(input);
    if (number == account?.phone && account?.phoneVerified == true) {
      throw const AccountFailure('unchanged');
    }
    final result = await _repository.startChange(number);
    if (_disposed) return;
    pendingNumber = number;
    challenge = result;
    notifyListeners();
  }

  Future<void> confirm(String trusted, String sms) async {
    final current = challenge;
    if (current == null || trusted.length != 6 || sms.length != 6) {
      throw const AccountFailure('codes');
    }
    await _repository.confirmChange(current.id, trusted, sms);
    if (_disposed) return;
    final number = pendingNumber!;
    reset();
    _apply(phone: number);
    _syncPhone(account!.publicId, number, true);
  }

  void _apply({PostalAddress? address, String? phone}) {
    final current = account!;
    account = (
      publicId: current.publicId, firstName: current.firstName, lastName: current.lastName,
      email: current.email, phone: phone ?? current.phone, emailVerified: current.emailVerified,
      phoneVerified: phone != null || current.phoneVerified, verified: current.verified,
      role: current.role, status: current.status, country: current.country,
      currency: current.currency, createdAt: current.createdAt, address: address ?? current.address,
    );
    notifyListeners();
  }

  void reset() {
    pendingNumber = null;
    challenge = null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
