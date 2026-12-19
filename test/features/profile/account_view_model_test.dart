import 'package:flutter_test/flutter_test.dart';
import 'package:pay_flow_ui/features/profile/domain/account_repository.dart';
import 'package:pay_flow_ui/features/profile/presentation/view_model/account_view_model.dart';

class _Repository extends Fake implements AccountRepository {
  int sends = 0;
  @override
  Future<PhoneChallenge> startChange(String number) async {
    sends++;
    return (id: 'challenge-$sends', channel: 'EMAIL', resendSeconds: 60);
  }

  @override
  Future<void> confirmChange(String id, String trustedCode, String smsCode) async {
    expect(id, 'challenge-2');
    throw const AccountFailure('VERIFY_002');
  }
}

void main() {
  test('normalizes international numbers and rejects local input', () {
    expect(AccountViewModel.normalizePhone('+237 600 000 000'), '+237600000000');
    for (final value in ['0612345678', '+0123456789', '+33123456789012345']) {
      expect(() => AccountViewModel.normalizePhone(value), throwsA(isA<AccountFailure>()));
    }
  });

  test('resending replaces challenge and invalid codes never update session', () async {
    final repository = _Repository();
    final vm = AccountViewModel(repository, (_, phone, verified) => fail('Unexpected change'));
    addTearDown(vm.dispose);
    await vm.send('+33600000000');
    await vm.send('+33600000000');
    await expectLater(vm.confirm('123456', '654321'), throwsA(isA<AccountFailure>()));
    expect(vm.challenge?.id, 'challenge-2');
    vm.reset();
    expect(vm.pendingNumber, isNull);
  });
}
