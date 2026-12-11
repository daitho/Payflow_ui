import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pay_flow_ui/features/beneficiaries/data/dto/beneficiary_contact_dto.dart';
import 'package:pay_flow_ui/features/beneficiaries/domain/model/beneficiary_contact.dart';
import 'package:pay_flow_ui/features/beneficiaries/domain/service/beneficiary_service.dart';
import 'package:pay_flow_ui/features/beneficiaries/presentation/view/beneficiary_form_view.dart';
import 'package:pay_flow_ui/features/beneficiaries/presentation/view_model/beneficiary_form_view_model.dart';
import 'package:pay_flow_ui/l10n/app_localizations.dart';
import 'package:provider/provider.dart';

import 'beneficiaries_test.dart' show FakeRepository;

const _france = BeneficiaryCountry('fr', 'France', 'FR', '+33');
const _germany = BeneficiaryCountry('de', 'Allemagne', 'DE', '+49');
const _bank = BeneficiaryOperator(
  'bank', 'fr', 'Banque · simulation', 'EUR', payoutMethod: 'BANK_ACCOUNT',
);
const _iban = 'FR1420041010050500013M02606';
const _contact = BeneficiaryContact(
  id: 'bank-contact', fullName: 'Alice Martin', countryId: 'fr',
  countryName: 'France', countryCode: 'FR', operatorId: 'bank',
  phoneE164: '+33612345678', iban: _iban, payoutMethod: 'BANK_ACCOUNT',
);

class _BankRepository extends FakeRepository {
  _BankRepository(this.value);
  BeneficiaryCatalog value;
  int catalogCalls = 0;

  @override
  Future<BeneficiaryCatalog> catalog() async {
    catalogCalls++;
    return value;
  }

  @override
  Future<BeneficiaryContact> get(String id) async => _contact;
}

Future<void> _show(WidgetTester tester, BeneficiaryFormViewModel model) async {
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: model,
    child: const MaterialApp(
      locale: Locale('fr'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BeneficiaryFormView(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final type in ['BANK_ACCOUNT', 'BANQUE']) {
    test('server $type destination opens the sole bank form immediately', () async {
      final catalog = BeneficiaryCatalogDto({
        'countries': [
          {'id': 'fr', 'name': 'France', 'isoCode': 'FR', 'phoneCode': '+33'},
        ],
        'operators': [
          {'id': 'bank', 'countryId': 'fr', 'name': 'Banque · simulation',
            'currencyCode': 'EUR', 'payoutMethod': type},
        ],
      }).toModel();
      final model = BeneficiaryFormViewModel(
        BeneficiaryService(_BankRepository(catalog)),
      );
      addTearDown(model.dispose);
      await model.load();

      expect(model.countryId, 'fr');
      expect(model.operatorId, 'bank');
      expect(model.isBankAccount, isTrue);
    });
  }

  test('multiple countries require a country choice and then select its sole bank', () async {
    final model = BeneficiaryFormViewModel(BeneficiaryService(_BankRepository(
      BeneficiaryCatalog([_france, _germany], [
        _bank,
        const BeneficiaryOperator('bank', 'de', 'Banque · simulation', 'EUR',
          payoutMethod: 'BANK_ACCOUNT'),
      ]),
    )));
    addTearDown(model.dispose);
    await model.load();
    expect(model.countryId, isNull);
    model.selectCountry('de');
    expect(model.operatorId, 'bank');
    expect(model.isBankAccount, isTrue);
    model.selectCountry(null);
    expect(model.operatorId, isNull);
    expect(model.isBankAccount, isFalse);
    model.selectCountry('unknown');
    expect(model.countryId, isNull);
  });

  test('mixed receiving methods require an explicit choice', () async {
    final model = BeneficiaryFormViewModel(BeneficiaryService(_BankRepository(
      BeneficiaryCatalog([_france], [
        _bank, const BeneficiaryOperator('wallet', 'fr', 'Wallet', 'EUR'),
      ]),
    )));
    addTearDown(model.dispose);
    await model.load();
    expect(model.countryId, isNull);
    model.selectCountry('fr');
    expect(model.operatorId, isNull);
    expect(model.isBankAccount, isFalse);
  });

  test('a sole Mobile Money operator retains manual selection', () async {
    final model = BeneficiaryFormViewModel(BeneficiaryService(_BankRepository(
      BeneficiaryCatalog(
        [const BeneficiaryCountry('cm', 'Cameroun', 'CM', '+237')],
        [const BeneficiaryOperator('mtn', 'cm', 'MTN', 'XAF')],
      ),
    )));
    addTearDown(model.dispose);
    await model.load();
    expect(model.countryId, isNull);
    model.selectCountry('cm');
    expect(model.operatorId, isNull);
  });

  test('editing an unavailable bank does not silently replace its identity', () async {
    final model = BeneficiaryFormViewModel(BeneficiaryService(_BankRepository(
      BeneficiaryCatalog([_france], [
        const BeneficiaryOperator('other-bank', 'fr', 'Other bank', 'EUR',
          payoutMethod: 'BANK_ACCOUNT'),
      ]),
    )), id: 'bank-contact');
    addTearDown(model.dispose);
    await model.load();
    expect(model.countryId, 'fr');
    expect(model.operatorId, isNull);
    expect(model.original!.operatorId, 'bank');
  });

  test('bank save requires a valid IBAN and submits its normalized value', () async {
    final repository = _BankRepository(BeneficiaryCatalog([_france], [_bank]));
    final model = BeneficiaryFormViewModel(BeneficiaryService(repository));
    addTearDown(model.dispose);
    await model.load();

    expect(await model.save('Alice Martin', '+33612345678'), isNull);
    expect(await model.save('Alice Martin', '+33612345678', iban: 'invalid'), isNull);
    expect(repository.saves, 0);
    final saving = model.save('Alice Martin', '+33612345678',
      iban: 'fr14 2004 1010 0505 0001 3m02 606');
    expect(repository.savedInput!.iban, _iban);
    expect(repository.savedInput!.operatorId, 'bank');
    repository.pending.complete(_contact);
    expect(await saving, _contact);
  });

  testWidgets('a new bank form displays IBAN and the sandbox notice', (tester) async {
    final model = BeneficiaryFormViewModel(BeneficiaryService(_BankRepository(
      BeneficiaryCatalog([_france], [_bank]),
    )));
    await model.load();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    });
    await _show(tester, model);

    expect(find.byKey(const ValueKey('beneficiary-iban')), findsOneWidget);
    expect(find.text('France'), findsOneWidget);
    expect(find.textContaining('versement bancaire simulé'), findsOneWidget);
    expect(find.textContaining('Aucun service Mobile Money'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty catalogue offers retry and restores bank edit fields after setup', (tester) async {
    final repository = _BankRepository(BeneficiaryCatalog([], []));
    final model = BeneficiaryFormViewModel(BeneficiaryService(repository), id: 'bank-contact');
    await model.load();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      model.dispose();
    });
    await _show(tester, model);
    expect(find.byKey(const ValueKey('beneficiary-empty-catalog')), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Aucune destination de réception disponible pour votre compte actuellement.'), findsOneWidget);

    repository.value = BeneficiaryCatalog([_france], [_bank]);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(repository.catalogCalls, 2);
    expect(find.byKey(const ValueKey('beneficiary-empty-catalog')), findsNothing);
    final ibanField = tester.widget<TextFormField>(
      find.byKey(const ValueKey('beneficiary-iban')),
    );
    expect(ibanField.controller!.text, _iban);
    final phoneFields = tester.widgetList<TextFormField>(find.byType(TextFormField))
        .where((field) => field.controller?.text == '612345678');
    expect(phoneFields.length, 2);
    expect(tester.takeException(), isNull);
  });
}
