import 'package:flutter_test/flutter_test.dart';
import 'package:pay_flow_ui/features/beneficiaries/domain/model/beneficiary_contact.dart';
import 'package:pay_flow_ui/features/beneficiaries/domain/repository/beneficiary_repository.dart';
import 'package:pay_flow_ui/features/beneficiaries/domain/service/beneficiary_service.dart';
import 'package:pay_flow_ui/features/transfer/domain/exception/transfer_exception.dart';
import 'package:pay_flow_ui/features/transfer/domain/model/transfer_draft_seed.dart';
import 'package:pay_flow_ui/features/transfer/domain/model/transfer_quote.dart';
import 'package:pay_flow_ui/features/transfer/domain/repository/transfer_repository.dart';
import 'package:pay_flow_ui/features/transfer/domain/service/transfer_service.dart';
import 'package:pay_flow_ui/features/transfer/presentation/view_model/transfer_view_model.dart';
import 'package:pay_flow_ui/features/payment_cards/domain/model/saved_payment_card.dart';
import 'package:pay_flow_ui/features/payment_cards/domain/repository/saved_payment_card_repository.dart';
import 'package:pay_flow_ui/features/payment_cards/domain/service/saved_payment_card_service.dart';

const contact = BeneficiaryContact(
  id: 'beneficiary-1',
  fullName: 'Amina Test',
  countryId: 'country-cm',
  countryName: 'Cameroun',
  countryCode: 'CM',
  destinationId: 'destination-1',
  operatorId: 'mtn',
  operatorName: 'MTN',
  phoneE164: '+237690000000',
  currencyCode: 'XAF',
);

class BeneficiariesFake implements BeneficiaryRepository {
  BeneficiariesFake({this.savedContact = contact, this.catalogOperators});
  final BeneficiaryContact savedContact;
  final List<BeneficiaryOperator>? catalogOperators;
  int alternativeCreates = 0;
  @override
  Future<String> ensureSecondaryDestination({
    required String beneficiaryId,
    required String operatorId,
    required String phoneE164,
  }) async {
    alternativeCreates++;
    expect(beneficiaryId, savedContact.id);
    expect(operatorId, 'wave');
    expect(phoneE164, savedContact.phoneE164);
    return 'wave-destination';
  }
  @override
  Future<BeneficiaryContact> get(String id) async => savedContact;
  @override
  Future<List<BeneficiaryContact>> list() async => [savedContact];
  @override
  Future<BeneficiaryCatalog> catalog() async => BeneficiaryCatalog(
    [const BeneficiaryCountry('country-cm', 'Cameroun', 'CM', '237')],
    catalogOperators ?? [
      const BeneficiaryOperator('mtn', 'country-cm', 'MTN', 'XAF'),
      const BeneficiaryOperator(
        'wave',
        'country-cm',
        'Wave',
        'XAF',
        networkIndependent: true,
      ),
      const BeneficiaryOperator('other', 'country-sn', 'Other', 'XOF'),
    ],
  );
  @override
  Future<BeneficiaryContact> save(
    BeneficiaryContactInput input, {
    String? id,
  }) => throw UnimplementedError();
}

class TransfersFake implements TransferRepository {
  DuplicateTransferCheck duplicateDecision = const DuplicateTransferCheck(DuplicateWarning.none);
  int duplicateChecks = 0;
  @override
  Future<DuplicateTransferCheck> checkDuplicate(String quoteId) async {
    duplicateChecks++;
    return duplicateDecision;
  }

  int quoteRequests = 0;
  String? beneficiaryId, destinationId, sentCurrency, idempotencyKey;
  TransferFundingMethod? confirmedFundingMethod;
  String? confirmedPaymentIntentId;
  String? confirmedCardId;
  num? sentAmount, receivedAmount;
  TransferFailure? quoteFailure, confirmationFailure;

  @override
  Future<TransferQuote> createQuote({
    required String beneficiaryId,
    required String destinationId,
    num? sentAmount,
    num? receivedAmount,
    required String sentCurrency,
  }) async {
    quoteRequests++;
    final failure = quoteFailure;
    if (failure != null) throw TransferException(failure);
    this.beneficiaryId = beneficiaryId;
    this.destinationId = destinationId;
    this.sentAmount = sentAmount;
    this.receivedAmount = receivedAmount;
    this.sentCurrency = sentCurrency;
    final resolvedSentAmount =
        sentAmount ?? (receivedAmount! / 655.96);
    return TransferQuote(
      id: 'quote-1',
      beneficiaryId: beneficiaryId,
      destinationId: destinationId,
      sentAmount: resolvedSentAmount,
      sentCurrency: sentCurrency,
      customerRate: 655.96,
      fee: 1,
      totalDebited: resolvedSentAmount + 1,
      receivedAmount: receivedAmount ?? resolvedSentAmount * 655.96,
      receivedCurrency: 'XAF',
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      status: 'ACTIVE',
    );
  }

  @override
  Future<PaypalPaymentIntent> createPaypalPayment({
    required String quoteId,
    required String idempotencyKey, String? duplicateConfirmation,
  }) async => const PaypalPaymentIntent(
    id: 'payment-1',
    status: 'PAYER_ACTION_REQUIRED',
    approvalUrl: 'https://www.sandbox.paypal.com/checkoutnow?token=ORDER-1',
  );

  @override
  Future<PaypalPaymentIntent> capturePaypalPayment({
    required String paymentIntentId,
    required String idempotencyKey,
  }) async => const PaypalPaymentIntent(
    id: 'payment-1',
    status: 'COMPLETED',
  );

  @override
  Future<ConfirmedTransfer> confirm({
    required String quoteId,
    required TransferFundingMethod fundingMethod,
    String? paymentIntentId,
    String? cardId,
    required String idempotencyKey, String? duplicateConfirmation,
  }) async {
    if (confirmationFailure != null) throw TransferException(confirmationFailure!);
    this.idempotencyKey = idempotencyKey;
    confirmedFundingMethod = fundingMethod;
    confirmedPaymentIntentId = paymentIntentId;
    confirmedCardId = cardId;
    return const ConfirmedTransfer(id: 'transfer-1', status: 'COMPLETED');
  }
}

class CardsFake implements SavedPaymentCardRepository {
  List<SavedPaymentCard> saved = [
    const SavedPaymentCard(id: 'card-1', holderName: 'Amina Test',
        brand: 'VISA', lastFour: '4242', expiryMonth: 12, expiryYear: 2030),
    const SavedPaymentCard(id: 'card-2', holderName: 'Amina Test',
        brand: 'MASTERCARD', lastFour: '4444', expiryMonth: 12, expiryYear: 2030),
  ];

  @override
  Future<List<SavedPaymentCard>> list() async => saved;
  @override
  Future<SavedPaymentCard> add(NewSavedPaymentCard card) => throw UnimplementedError();
  @override
  Future<void> remove(String id) async {
    saved = saved.where((card) => card.id != id).toList();
  }
}

void main() {
  test('repeat seed resolves beneficiary and requests backend quote', () async {
    final transfers = TransfersFake();
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(
        beneficiaryId: 'beneficiary-1',
        sentAmount: 25,
        sentCurrency: 'eur',
      ),
    );
    await vm.initialize();
    expect(vm.beneficiary, contact);
    expect(transfers.beneficiaryId, 'beneficiary-1');
    expect(transfers.destinationId, 'destination-1');
    expect(transfers.sentAmount, 25);
    expect(transfers.sentCurrency, 'EUR');
    expect(vm.quote!.receivedCurrency, 'XAF');
    vm.dispose();
  });

  test(
    'confirmation reuses the active quote and sends idempotency key',
    () async {
      final transfers = TransfersFake();
      final vm = TransferViewModel(
        transferService: TransferService(transfers),
        beneficiaryService: BeneficiaryService(BeneficiariesFake()),
        seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
      );
      await vm.initialize();
      final result = await vm.confirm();
      expect(result!.id, 'transfer-1');
      expect(transfers.quoteRequests, 1);
      expect(transfers.idempotencyKey, isNotEmpty);
      vm.dispose();
    },
  );

  test('PayPal is captured before transfer confirmation', () async {
    final transfers = TransfersFake();
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await vm.initialize();
    vm.selectFundingMethod(TransferFundingMethod.paypal);

    final payment = await vm.startPaypalPayment();
    expect(payment!.requiresPayerAction, isTrue);

    final transfer = await vm.capturePaypalAndConfirm();
    expect(transfer!.id, 'transfer-1');
    expect(transfers.confirmedFundingMethod, TransferFundingMethod.paypal);
    expect(transfers.confirmedPaymentIntentId, 'payment-1');
    vm.dispose();
  });

  test('saved card selection is sent and deleted cards cannot fund transfers', () async {
    final transfers = TransfersFake();
    final cards = CardsFake();
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      savedCardService: SavedPaymentCardService(cards),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await vm.initialize();
    expect(vm.hasSavedCard, isTrue);
    vm.selectFundingMethod(TransferFundingMethod.card);
    vm.selectCard('card-2');
    await vm.confirm();
    expect(transfers.confirmedFundingMethod, TransferFundingMethod.card);
    expect(transfers.confirmedCardId, 'card-2');

    await cards.remove('card-2');
    await vm.refreshCards();
    expect(vm.selectedCardId, 'card-1');
    await cards.remove('card-1');
    await vm.refreshCards();
    expect(vm.hasSavedCard, isFalse);
    expect(vm.fundingMethod, TransferFundingMethod.applePay);
    vm.dispose();
  });

  test('alternative payout uses Wave without changing the saved default', () async {
    final transfers = TransfersFake();
    final beneficiaries = BeneficiariesFake();
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(beneficiaries),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await vm.initialize();
    expect(vm.selectedPayoutOperatorId, 'mtn');
    expect(vm.payoutOptions.map((o) => o.id), ['mtn', 'wave']);
    expect(transfers.destinationId, 'destination-1');
    vm.selectPayoutOperator('other');
    expect(vm.selectedPayoutOperatorId, 'mtn');

    vm.selectPayoutOperator('wave');
    expect(vm.quote, isNull);
    await vm.ensureQuote();
    expect(beneficiaries.alternativeCreates, 1);
    expect(transfers.destinationId, 'wave-destination');
    expect(vm.selectedPayoutName, 'Wave');
    expect(vm.beneficiary!.operatorId, 'mtn');

    vm.setSentAmount('50');
    await vm.ensureQuote();
    expect(beneficiaries.alternativeCreates, 1);
    expect(transfers.destinationId, 'wave-destination');

    vm.selectPayoutOperator('mtn');
    await vm.ensureQuote();
    expect(transfers.destinationId, 'destination-1');
    vm.dispose();
  });

  test('the phone network is exclusive; independent modes keep their order', () async {
    const orange = BeneficiaryContact(
      id: 'beneficiary-1', fullName: 'Amina Test', countryId: 'country-cm',
      countryName: 'Cameroun', countryCode: 'CM',
      destinationId: 'orange-destination', operatorId: 'orange',
      operatorName: 'Orange Money', phoneE164: '+237690000000',
      currencyCode: 'XAF',
    );
    const wave = BeneficiaryContact(
      id: 'beneficiary-1', fullName: 'Amina Test', countryId: 'country-cm',
      countryName: 'Cameroun', countryCode: 'CM',
      destinationId: 'wave-destination', operatorId: 'wave',
      operatorName: 'Wave', phoneE164: '+237690000000',
      currencyCode: 'XAF',
    );
    const wallet = BeneficiaryContact(
      id: 'beneficiary-1', fullName: 'Amina Test', countryId: 'country-cm',
      countryName: 'Cameroun', countryCode: 'CM',
      destinationId: 'wallet-destination', operatorId: 'wallet',
      operatorName: 'Other Wallet', phoneE164: '+237690000000',
      currencyCode: 'XAF',
    );
    const operators = <BeneficiaryOperator>[
      BeneficiaryOperator('mtn', 'country-cm', 'MTN', 'XAF'),
      BeneficiaryOperator('orange', 'country-cm', 'Orange Money', 'XAF'),
      BeneficiaryOperator(
        'wave', 'country-cm', 'Wave', 'XAF',
        networkIndependent: true,
      ),
      BeneficiaryOperator(
        'wallet', 'country-cm', 'Other Wallet', 'XAF',
        networkIndependent: true,
      ),
    ];

    Future<List<String>> optionsFor(
      BeneficiaryContact saved,
      List<BeneficiaryOperator> catalog,
    ) async {
      final vm = TransferViewModel(
        transferService: TransferService(TransfersFake()),
        beneficiaryService: BeneficiaryService(BeneficiariesFake(
          savedContact: saved, catalogOperators: catalog,
        )),
        seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
      );
      await vm.initialize();
      final result = vm.payoutOptions.map((o) => o.id).toList();
      vm.dispose();
      return result;
    }

    expect(await optionsFor(orange, operators), ['orange', 'wave', 'wallet']);
    expect(await optionsFor(wave, operators), ['wave', 'wallet']);
    expect(await optionsFor(wallet, operators), ['wallet', 'wave']);
    expect(
      await optionsFor(orange, operators.where((o) => o.id != 'wave').toList()),
      ['orange', 'wallet'],
    );
    expect(
      await optionsFor(orange, operators.where((o) => o.id == 'orange').toList()),
      ['orange'],
    );
    expect(
      await optionsFor(wave, operators.where((o) => o.id == 'wave').toList()),
      ['wave'],
    );
  });

  test('a removed country mode is no longer available for a saved contact', () async {
    final vm = TransferViewModel(
      transferService: TransferService(TransfersFake()),
      beneficiaryService: BeneficiaryService(
        BeneficiariesFake(catalogOperators: [
          const BeneficiaryOperator('orange', 'country-cm', 'Orange Money', 'XAF'),
        ]),
      ),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );

    await vm.initialize();
    expect(vm.payoutOptions, isEmpty);
    expect(vm.selectedPayoutOperatorId, isNull);
    expect(vm.canContinue, isFalse);
    vm.dispose();

    final waveVm = TransferViewModel(
      transferService: TransferService(TransfersFake()),
      beneficiaryService: BeneficiaryService(
        BeneficiariesFake(catalogOperators: [
          const BeneficiaryOperator(
            'wave', 'country-cm', 'Wave', 'XAF',
            networkIndependent: true,
          ),
        ]),
      ),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await waveVm.initialize();
    expect(waveVm.payoutOptions.map((option) => option.id), ['wave']);
    expect(waveVm.selectedPayoutOperatorId, 'wave');
    waveVm.dispose();
  });

  test('received amount requests a backend reverse quote', () async {
    final transfers = TransfersFake();
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await vm.initialize();

    vm.setReceivedAmount('6560');
    await vm.ensureQuote();

    expect(transfers.sentAmount, isNull);
    expect(transfers.receivedAmount, 6560);
    expect(vm.quote!.receivedAmount, 6560);
    expect(vm.sentAmount, closeTo(10, .01));
    vm.dispose();
  });

  test('amount limit errors disable continue until amount changes', () async {
    final transfers = TransfersFake();
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await vm.initialize();

    transfers.quoteFailure = TransferFailure.amountBelowMinimum;
    vm.setSentAmount('1');
    await vm.ensureQuote();

    expect(vm.error, TransferFailure.amountBelowMinimum);
    expect(vm.canContinue, isFalse);

    transfers.quoteFailure = null;
    vm.setSentAmount('20');

    expect(vm.error, isNull);
    expect(vm.canContinue, isTrue);
    vm.dispose();
  });

  test('amount suggestions follow the source currency', () {
    final eur = TransferViewModel(
      transferService: TransferService(TransfersFake()),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(sentCurrency: 'EUR'),
    );
    expect(eur.suggestedAmounts, [20, 50, 100, 250, 500]);
    eur.dispose();

    final usd = TransferViewModel(
      transferService: TransferService(TransfersFake()),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(sentCurrency: 'USD'),
    );
    expect(usd.suggestedAmounts, [20, 50, 100, 250, 500]);
    usd.dispose();
  });
  test('provider outage retains beneficiary and supports quote retry after recovery', () async {
    final transfers = TransfersFake()..quoteFailure = TransferFailure.providerUnavailable;
    final vm = TransferViewModel(
      transferService: TransferService(transfers),
      beneficiaryService: BeneficiaryService(BeneficiariesFake()),
      seed: const TransferDraftSeed(beneficiaryId: 'beneficiary-1'),
    );
    await vm.initialize();
    await vm.ensureQuote();
    expect(vm.error, TransferFailure.providerUnavailable);
    expect(vm.beneficiary, contact);
    expect(vm.selectedPayoutOperatorId, 'mtn');
    expect(vm.canContinue, isFalse);
    expect(vm.canRequestQuote, isTrue);
    transfers.quoteFailure = null;
    expect(await vm.ensureQuote(), isNotNull);
    expect(vm.error, isNull);
    expect(vm.beneficiary, contact);
    expect(vm.canContinue, isTrue);
    vm.dispose();
  });
}
