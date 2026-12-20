import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pay_flow_ui/l10n/app_localizations.dart';
import 'package:pay_flow_ui/features/beneficiaries/domain/service/beneficiary_service.dart';
import 'package:pay_flow_ui/features/payments/domain/mobile_money_sandbox_funding.dart';
import 'package:pay_flow_ui/features/payments/presentation/pending_payin.dart';
import 'package:pay_flow_ui/features/transfer/domain/service/transfer_service.dart';
import 'package:pay_flow_ui/features/transfer/presentation/view_model/transfer_view_model.dart';

class _Transfers extends Fake implements TransferService {}
class _Contacts extends Fake implements BeneficiaryService {}

MobileMoneyFundingProgress payment(String status, {String? transfer, String id = 'intent'}) =>
    MobileMoneyFundingProgress(paymentIntentId: id, status: status,
      depositId: 'deposit', depositStatus: 'PENDING', bankStatus: 'NOT_STARTED',
      maskedIban: 'FR••1234', transferId: transfer);

class _Api implements MobileMoneySandboxFunding {
  MobileMoneyFundingProgress? active = payment('PENDING');
  List<MobileMoneyFundingProgress>? activePayments;
  bool offline = false;
  int starts = 0, reads = 0, optionsCalls = 0;
  @override
  Future<MobileMoneyFundingOptions> options() async {
    if (offline) throw StateError('offline');
    optionsCalls++;
    return MobileMoneyFundingOptions(enabled: true, activePayment: active, activePayments: activePayments);
  }
  @override
  Future<MobileMoneyFundingProgress> progress(String paymentId) async {
    reads++;
    expect(paymentId, 'intent');
    if (offline) throw StateError('offline');
    return active!;
  }
  @override
  Future<MobileMoneyFundingProgress> start({required String quoteId,
      required String provider, required String idempotencyKey, String? duplicateConfirmation,}) async {
    starts++;
    throw StateError('unexpected POST');
  }
}

void main() {
  testWidgets('display and elapsed time never trigger provider status reads', (tester) async {
    final api = _Api();
    final tracker = PendingPayin(api);
    addTearDown(tracker.dispose);
    await tracker.refresh(() async {});
    tracker.setVisible(false);
    await tester.pump(const Duration(seconds: 20));
    expect(api.reads, 0);
    tracker.setVisible(true);
    for (var i = 0; i < 13; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    expect(api.optionsCalls, 1);
    expect(api.reads, 0);
    expect(api.starts, 0);
  });

  testWidgets('history row opens detail without checking until user taps', (tester) async {
    final api = _Api();
    final tracker = PendingPayin(api);
    addTearDown(tracker.dispose);
    await tracker.refresh(() async {});
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: PendingPayinCard(tracker, () async {})),
    ));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(PendingPayinCard)));
    expect(find.text(l10n.payinCheckStatus), findsNothing);
    await tester.tap(find.text('Mobile Money'));
    await tester.pumpAndSettle();
    expect(api.reads, 0);
    await tester.tap(find.text(l10n.payinCheckStatus));
    await tester.pumpAndSettle();
    expect(api.reads, 1);
    expect(api.starts, 0);
  });

  test('intent survives network loss and gives way to transaction once', () async {
    final api = _Api();
    final tracker = PendingPayin(api);
    addTearDown(tracker.dispose);
    var loads = 0;
    Future<void> reload() async { loads++; }
    await tracker.refresh(reload);
    expect(tracker.visible, isTrue);
    api.offline = true;
    await tracker.refresh(reload);
    expect(tracker.visible, isTrue);
    expect(tracker.failed, isTrue);
    api.offline = false;
    api.active = payment('CONSUMED', transfer: 'bank');
    await tracker.refresh(reload);
    await tracker.refresh(reload);
    expect(tracker.visible, isFalse);
    expect(loads, 1);
    expect(api.starts, 0);
  });

  test('multiple pending intents remain independently visible until linked', () async {
    final api = _Api()..activePayments = [payment('PENDING'), payment('PENDING', id: 'other')];
    final tracker = PendingPayin(api);
    addTearDown(tracker.dispose);
    var loads = 0;
    Future<void> reload() async { loads++; }
    await tracker.refresh(reload);
    expect(tracker.payments.map((p) => p.paymentIntentId), ['intent', 'other']);
    api.activePayments = [payment('CONSUMED', transfer: 'bank'), payment('PENDING', id: 'other')];
    await tracker.refresh(reload);
    expect(tracker.payments.single.paymentIntentId, 'other');
    expect(loads, 1);
    expect(api.starts, 0);
  });

  test('fresh draft never adopts an unrelated pending intent', () async {
    final api = _Api();
    final vm = TransferViewModel(transferService: _Transfers(),
        beneficiaryService: _Contacts(), mobileMoneyFunding: api);
    addTearDown(vm.dispose);
    await vm.refreshMobileMoney();
    expect(vm.collectionPending, isFalse);
    expect(vm.mobilePayment, isNull);
    expect(api.starts, 0);
    expect(api.reads, 0);
  });
}
