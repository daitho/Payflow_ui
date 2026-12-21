import '../../domain/model/transfer_rate_preview.dart';
import '../../domain/service/transfer_amount_preview.dart';
import '../../../payments/domain/test_funding_service.dart';
import '../../../payments/domain/mobile_money_sandbox_funding.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../beneficiaries/domain/exception/beneficiary_exception.dart';
import '../../../beneficiaries/domain/model/beneficiary_contact.dart';
import '../../../beneficiaries/domain/service/beneficiary_service.dart';
import '../../../payment_cards/domain/model/saved_payment_card.dart';
import '../../../payment_cards/domain/service/saved_payment_card_service.dart';
import '../../domain/exception/transfer_exception.dart';
import '../../domain/model/transfer_draft_seed.dart';
import '../../domain/model/transfer_amount_input.dart';
import '../../domain/model/transfer_quote.dart';
import '../../domain/service/transfer_service.dart';
import '../../domain/service/transfer_amount_suggestions.dart';
import '../../domain/service/transfer_funding_availability.dart';

class TransferViewModel extends ChangeNotifier {
  final TransferService _transfers;
  final TransferRatePreviewRepository? ratePreviewRepository;
  TransferRatePreview? _preview;
  String? _previewKey, _loadingPreviewKey;
  int _previewGeneration = 0;
  String get _rateKey => '${_beneficiary?.id}:${_selectedOperatorId}:$_sentCurrency';
  TransferRatePreview? get _validPreview =>
      _previewKey == _rateKey && _preview?.valid == true ? _preview : null;
  bool get hasEstimatedAmount => _quote == null && _validPreview != null &&
      _sentAmount > 0 && _receivedAmount > 0;
  bool get operatorSelectionRequired => _mobileOptions?.operatorSelectionRequired == true;
  List<TransferFundingMethod>? get _policyMethods => _quote?.allowedFundingMethods ?? _validPreview?.methods;
  bool get cardManagementAvailable => !isBankTransfer &&
      (_policyMethods?.contains(TransferFundingMethod.card) ??
          (ratePreviewRepository == null || !(const {'XAF', 'XOF'}.contains(_sentCurrency))));
  void _applyEstimate() {
    final preview = _validPreview;
    if (preview == null || _quote != null) return;
    if (_amountInput == TransferAmountInput.sent) {
      _receivedAmount = TransferAmountPreview.convert(amount: _sentAmount,
          rate: preview.rate, reverse: false, precision: preview.targetPrecision);
    } else {
      _sentAmount = TransferAmountPreview.convert(amount: _receivedAmount,
          rate: preview.rate, reverse: true, precision: preview.sourcePrecision);
    }
  }
  Future<void> _loadRatePreview({String? destinationId}) async {
    final repository = ratePreviewRepository, contact = _beneficiary;
    if (_disposed || repository == null || contact == null || unresolvedSubmission || collectionPending) return;
    final destination = destinationId ?? (_selectedOperatorId == contact.operatorId ? contact.destinationId : null);
    final key = _rateKey;
    if (destination == null || _validPreview != null || _loadingPreviewKey == key) return;
    final generation = ++_previewGeneration;
    _loadingPreviewKey = key;
    try {
      final result = await repository.read(contact.id, destination);
      if (_disposed || generation != _previewGeneration || key != _rateKey || result.sourceCurrency != _sentCurrency) return;
      _preview = result;
      _previewKey = key;
      _applyEstimate();
      _notify();
    } catch (_) {
      // Degrade to the authoritative debounced quote; never reuse an old corridor rate.
    } finally {
      if (generation == _previewGeneration) _loadingPreviewKey = null;
    }
  }

  final BeneficiaryService _beneficiaries;
  final SavedPaymentCardService? _savedCardService;
  final TestFundingService? _fundingService;
  final MobileMoneySandboxFunding? _mobileMoneyFunding;
  MobileMoneyFundingOptions? _mobileOptions;
  MobileMoneyFundingProgress? _mobilePayment;
  String? _sourceProvider;
  String? _submittedQuoteId;
  String? _stripePaymentId;
  bool _submissionConfirmed = false;
  bool get unresolvedSubmission => _submittedQuoteId != null && _mobilePayment == null && !_submissionConfirmed;
  String? _reviewedQuoteId;
  String? _duplicateConfirmation;
  MobileMoneySandboxFunding? get mobileMoneyFunding => _mobileMoneyFunding;
  bool get isBankTransfer => _beneficiary?.isBankAccount == true || collectionPending;
  MobileMoneyFundingProgress? get mobilePayment => _mobilePayment;
  bool get collectionPending => _mobilePayment != null;
  List<MobileMoneyFundingOption> get sourceProviders => _mobileOptions?.providers ?? const [];
  String? get sourceProvider => _sourceProvider;
  String? get sourceFundingLabel {
    for (final p in sourceProviders) { if(p.provider == _sourceProvider) return '${p.label} · ${p.maskedPhone}'; }
    return null;
  }
  bool _sourcesLoading = false;
  bool get sourcesLoading => _sourcesLoading;
  bool _sourcesFailed = false;
  bool get sourcesFailed => _sourcesFailed;
  bool get mobileMoneyAvailable => !_sourcesLoading && !_sourcesFailed &&
      _mobileOptions?.enabled == true &&
      sourceProviders.any((p) => p.provider == _sourceProvider && p.currency == _sentCurrency);
  void selectSourceProvider(String? value) {
    if (_confirming || collectionPending || unresolvedSubmission || !sourceProviders.any((p) => p.provider == value)) return;
    _sourceProvider = value; _notify();
  }
  Future<void> refreshMobileMoney() async {
    if (_disposed || _sourcesLoading) return;
    _sourcesLoading = true;
    _sourcesFailed = false;
    _notify();
    try {
      final api = _mobileMoneyFunding;
      final options = _submittedQuoteId == null && api is DraftFundingSources
          ? await (api as DraftFundingSources).fundingSources()
          : await api?.options();
      if (_disposed) return;
      _mobileOptions = options;
      // A fresh form never adopts a different transfer's pending payment.
      // Retry the same idempotent request on a lost response; only recover an
      // intent matching this draft's submitted quote.
      if (_submittedQuoteId != null && _mobilePayment == null) {
        for (final payment in options?.activePayments ?? const <MobileMoneyFundingProgress>[]) {
          if (payment.quoteId == _submittedQuoteId) {
            _mobilePayment = payment;
            break;
          }
        }
      }
      if (!unresolvedSubmission && !sourceProviders.any((p) => p.provider == _sourceProvider)) {
        _sourceProvider = sourceProviders.isEmpty ? null : sourceProviders.first.provider;
      }
      // Source currency is owned profile data returned by the server, never a phone/country selector.
      final currency = options?.sourceCurrency;
      if (currency != null && currency != _sentCurrency && _submittedQuoteId == null) {
        _sentCurrency = currency;
        _invalidateQuote();
        _scheduleQuote();
      }
    } catch (_) {
      if (!_disposed) _sourcesFailed = true;
    } finally {
      _sourcesLoading = false;
      if (!_disposed) _notify();
    }
  }
  // Payment verification is user-initiated; never start polling on visibility.
  void setTrackingVisible(bool value) {}
  bool _checkingStatus = false;
  bool get checkingStatus => _checkingStatus;

  // A restored intent is never submitted again, even after a timeout.
  Future<void> checkCollection() async {
    final current = _mobilePayment;
    if (_disposed || _confirming || _checkingStatus || current == null ||
        !current.pending || _mobileMoneyFunding == null) return;
    _checkingStatus = true;
    _error = null;
    _notify();
    try {
      final result = await _mobileMoneyFunding!.progress(current.paymentIntentId);
      if (_disposed || _mobilePayment != current) return;
      if (result.paymentIntentId != current.paymentIntentId) {
        throw const TransferException(TransferFailure.invalidResponse);
      }
      _mobilePayment = result;
      if (result.terminal && result.transferId == null) {
        _error = TransferFailure.paymentNotCompleted;
      }
    } on TransferException catch (e) {
      _error = e.failure;
    } catch (_) {
      _error = TransferFailure.unexpected;
    } finally {
      _checkingStatus = false;
      if (!_disposed) {
        _notify();
      }
    }
  }

  Future<ConfirmedTransfer?> continueMobileMoney() async {
    if (_disposed || _confirming || _checkingStatus || _mobileMoneyFunding == null) return null;
    final pending = _mobilePayment;
    final existingTransfer = pending?.transferId;
    if (existingTransfer != null && pending != null) {
      return ConfirmedTransfer(id: existingTransfer, status: pending.bankStatus);
    }
    if (pending?.pending == true) {
      await checkCollection();
      final latest = _mobilePayment;
      if (latest == null || latest.transferId == null) return null;
      return ConfirmedTransfer(id: latest.transferId!, status: latest.bankStatus);
    }
    if (pending != null) return null;
    _confirming = true; _error = null; _notify();
    try {
      final currentQuote = await _quoteForSubmission();
      if (_disposed || currentQuote == null || !mobileMoneyAvailable || _sourceProvider == null) return null;
      _submittedQuoteId = currentQuote.id;
      final payment = await _mobileMoneyFunding!.start(
        quoteId: currentQuote.id,
        provider: _sourceProvider!,
        idempotencyKey: _paymentIdempotencyKey ??= _uuid.v4(),
        duplicateConfirmation: _duplicateConfirmation,
      );
      if (_disposed) return null;
      _mobilePayment = payment;
      if (payment.transferId != null) {
        return ConfirmedTransfer(id: payment.transferId!, status: payment.bankStatus);
      }
      if (payment.terminal) _error = TransferFailure.paymentNotCompleted;
      // Retain the review. Only an explicit user action can request status.
      return null;
    } on TransferException catch(e) {
      if (!_disposed) _error = e.failure;
      if (e.failure == TransferFailure.duplicateConfirmationRequired) {
        _submittedQuoteId = null;
        _duplicateConfirmation = null;
      }
      await refreshMobileMoney(); // Recover a server-created payment after a lost POST response.
      return null;
    } catch (_) {
      if (!_disposed) _error = TransferFailure.unexpected;
      await refreshMobileMoney(); return null;
    } finally {
      if (!_disposed) { _confirming = false; _notify(); }
    }
  }
  bool _paymentConfigurationFailed = false;
  bool _loadingPaymentOptions = false;
  bool _paymentOptionsLoaded = false;
  bool get paymentConfigurationFailed => !isBankTransfer && _paymentConfigurationFailed;
  bool get paymentConfigurationLoading =>
      !isBankTransfer && (_loadingPaymentOptions || (_fundingService != null && !_paymentOptionsLoaded));
  bool get stripeEnabled => _fundingService?.enabled == true;
  bool get stripeUnsupported => !isBankTransfer && stripeEnabled && _fundingService?.supported != true;
  bool get supportsStripeApplePay => _fundingService?.supportsApplePay == true;
  bool get supportsStripeGooglePay => _fundingService?.supportsGooglePay == true;
  bool get applePayRequiresIos => kIsWeb || defaultTargetPlatform != TargetPlatform.iOS;
  List<TransferFundingMethod> get availableFundingMethods {
    final local = isBankTransfer ? const [TransferFundingMethod.mobileMoney] : TransferFundingAvailability.resolve(
        supportsApplePay: !stripeEnabled || supportsStripeApplePay,
        supportsGooglePay: stripeEnabled ? supportsStripeGooglePay
            : kIsWeb || (defaultTargetPlatform != TargetPlatform.iOS &&
                defaultTargetPlatform != TargetPlatform.fuchsia),
        hasSavedCard: hasSavedCard,
      );
    final policy = _policyMethods;
    if (policy == null) {
      if (ratePreviewRepository != null && !isBankTransfer && const {'XAF', 'XOF'}.contains(_sentCurrency)) return const [];
      return local;
    }
    return local.where(policy.contains).toList(growable: false);
  }
  String? get fundingSelectionValue {
    if (paymentConfigurationLoading || !availableFundingMethods.contains(_fundingMethod)) return null;
    return _fundingMethod == TransferFundingMethod.card
        ? (selectedCard == null ? null : 'card:${selectedCard!.id}')
        : _fundingMethod.apiValue;
  }
  final TransferDraftSeed seed;
  final Uuid _uuid;

  TransferViewModel({
    required TransferService transferService,
    required BeneficiaryService beneficiaryService,
    SavedPaymentCardService? savedCardService,
    TestFundingService? fundingService,
    MobileMoneySandboxFunding? mobileMoneyFunding,
    this.ratePreviewRepository,
    this.seed = const TransferDraftSeed(),
    Uuid uuid = const Uuid(),
  }) : _transfers = transferService,
       _beneficiaries = beneficiaryService,
       _savedCardService = savedCardService,
       _fundingService = fundingService,
       _mobileMoneyFunding = mobileMoneyFunding,
       _uuid = uuid,
       _sentAmount = seed.sentAmount ??
           (const {'XAF', 'XOF'}.contains(seed.sentCurrency?.toUpperCase()) ? 0 : 10),
       _sentCurrency = (seed.sentCurrency ?? 'EUR').toUpperCase();

  BeneficiaryContact? _beneficiary;
  BeneficiaryCatalog? _catalog;
  String? _selectedOperatorId;
  String? _quotedOperatorId;
  final Map<String, Future<String>> _alternativeDestinations = {};
  TransferQuote? _quote;
  TransferFailure? _error;
  num _sentAmount;
  num _receivedAmount = 0;
  TransferAmountInput _amountInput = TransferAmountInput.sent;
  String _sentCurrency;
  TransferFundingMethod _fundingMethod = TransferFundingMethod.applePay;
  PaypalPaymentIntent? _paypalPayment;
  List<SavedPaymentCard> _savedCards = const [];
  String? _selectedCardId;
  bool _initializing = false;
  bool _quoting = false;
  bool _confirming = false;
  bool _disposed = false;
  int _quoteGeneration = 0;
  Timer? _quoteDebounce;
  String? _idempotencyKey;
  String? _paymentIdempotencyKey;
  String? _captureIdempotencyKey;

  BeneficiaryContact? get beneficiary => _beneficiary;
  String? get selectedPayoutOperatorId => _selectedOperatorId;
  String? get selectedPayoutName {
    for (final option in payoutOptions) {
      if (option.id == _selectedOperatorId) return option.name;
    }
    return _beneficiary?.operatorName;
  }

  List<BeneficiaryOperator> get payoutOptions {
    final contact = _beneficiary;
    if (contact == null) return const [];
    final options = <BeneficiaryOperator>[];
    BeneficiaryOperator? primary;
    for (final option in _catalog?.operators ?? const <BeneficiaryOperator>[]) {
      if (option.countryId == contact.countryId &&
          option.id == contact.operatorId) {
        primary = option;
        break;
      }
    }
    if (contact.operatorId != null && (_catalog == null || primary != null)) {
      options.add(
        primary ??
            BeneficiaryOperator(
              contact.operatorId!,
              contact.countryId,
              contact.operatorName ?? '',
              contact.currencyCode ?? '',
              networkIndependent:
                  contact.operatorName?.trim().toUpperCase() == 'WAVE',
              payoutMethod: contact.payoutMethod,
            ),
      );
    }
    final independentOptions = <BeneficiaryOperator>[];
    for (final option in _catalog?.operators ?? const <BeneficiaryOperator>[]) {
      if (!contact.isBankAccount && contact.phoneE164?.trim().isNotEmpty == true &&
          option.countryId == contact.countryId &&
          option.id != contact.operatorId &&
          option.networkIndependent &&
          !independentOptions.any((existing) => existing.id == option.id)) {
        independentOptions.add(option);
      }
    }
    // Wave is the first alternative; later independent services follow it.
    independentOptions.sort((a, b) {
      final aWave = a.name.trim().toUpperCase() == 'WAVE';
      final bWave = b.name.trim().toUpperCase() == 'WAVE';
      if (aWave != bWave) return aWave ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    options.addAll(independentOptions);
    return options;
  }
  TransferQuote? get quote => _quote;
  TransferFailure? get error => _error;
  num get sentAmount => _sentAmount;
  num get receivedAmount => _receivedAmount;
  TransferAmountInput get amountInput => _amountInput;
  String get sentCurrency => _sentCurrency;
  List<num> get suggestedAmounts =>
      TransferAmountSuggestions.forCurrency(_sentCurrency);
  TransferFundingMethod get fundingMethod => _fundingMethod;
  bool get hasSavedCard => savedCards.isNotEmpty;
  List<SavedPaymentCard> get savedCards => {
    for (final card in _savedCards)
      if (card.id.isNotEmpty && !card.expired && (!stripeEnabled || card.tokenized))
        card.id: card,
  }.values.toList(growable: false);
  String? get selectedCardId => _selectedCardId;
  SavedPaymentCard? get selectedCard {
    for (final card in savedCards) {
      if (card.id == _selectedCardId) return card;
    }
    return null;
  }
  PaypalPaymentIntent? get paypalPayment => _paypalPayment;
  bool get initializing => _initializing;
  bool get quoting => _quoting;
  bool get confirming => _confirming;
  bool get busy => _initializing || _quoting || _confirming || collectionPending || paymentConfigurationLoading;
  bool get hasUsableDestination =>
      _selectedOperatorId != null &&
      (_catalog == null ||
          payoutOptions.any((option) => option.id == _selectedOperatorId)) &&
      _beneficiary?.destinationId?.trim().isNotEmpty == true &&
      (_selectedOperatorId == _beneficiary?.operatorId ||
          _beneficiary?.phoneE164?.trim().isNotEmpty == true);
  num get _activeAmount => _amountInput == TransferAmountInput.sent
      ? _sentAmount
      : _receivedAmount;
  bool get hasBlockingAmountError =>
      _error == TransferFailure.amountBelowMinimum ||
      _error == TransferFailure.amountAboveMaximum;
  bool get canRequestQuote =>
      _beneficiary != null && hasUsableDestination && _activeAmount > 0 && !busy;
  bool get hasBlockingDestinationError =>
      _error == TransferFailure.feeUnavailable ||
      _error == TransferFailure.rateUnavailable ||
      _error == TransferFailure.corridorUnavailable ||
      _error == TransferFailure.notFound ||
      _error == TransferFailure.payoutUnavailable ||
      (_error == TransferFailure.providerUnavailable && _quote?.isUsable != true);

  bool get canContinue =>
      _beneficiary != null &&
      hasUsableDestination &&
      _activeAmount > 0 &&
      (_fundingMethod != TransferFundingMethod.card || selectedCard != null) &&
      availableFundingMethods.contains(_fundingMethod) &&
      !busy &&
      !stripeUnsupported &&
      !paymentConfigurationFailed &&
      (!isBankTransfer || (mobileMoneyAvailable && _quote != null)) &&
      !hasBlockingAmountError && !hasBlockingDestinationError;

  String get initialAmountText {
    if (_sentAmount == 0) return '';
    final value = _sentAmount.toDouble();
    return value == value.roundToDouble()
        ? value.toStringAsFixed(2)
        : value.toString();
  }

  Future<void> initialize() async {
    await refreshMobileMoney();
    if (collectionPending) {
      await _loadCatalog();
      await refreshCards();
      return;
    }
    final id = seed.beneficiaryId?.trim();
    if (_initializing || _disposed) return;
    if (id == null || id.isEmpty) {
      await _loadCatalog();
      await refreshCards();
      return;
    }
    _initializing = true;
    _error = null;
    _notify();
    try {
      final contact = await _beneficiaries.get(id);
      if (_disposed) return;
      _beneficiary = contact;
      if (contact.isBankAccount) _fundingMethod = TransferFundingMethod.mobileMoney;
      _selectedOperatorId = contact.operatorId;
      unawaited(_loadRatePreview());
      await _requestQuote();
    } on BeneficiaryException {
      if (!_disposed) _error = TransferFailure.notFound;
    } catch (_) {
      if (!_disposed) _error = TransferFailure.unexpected;
    } finally {
      if (!_disposed) {
        _initializing = false;
        _notify();
      }
    }
    await _loadCatalog();
    await refreshCards();
  }

  Future<void> refreshCards() async {
    if (unresolvedSubmission) return;
    final service = _savedCardService;
    if (_disposed || _loadingPaymentOptions) return;
    _loadingPaymentOptions = true;
    _notify();
    try {
      await _fundingService?.initialize();
      if (_disposed) return;
      _paymentConfigurationFailed = false;
      final cards = service == null ? <SavedPaymentCard>[] : await service.list();
      if (_disposed) return;
      _savedCards = cards;
      final available = savedCards;
      if (!available.any((card) => card.id == _selectedCardId)) {
        _selectedCardId = available.isEmpty ? null : available.first.id;
        if (_fundingMethod == TransferFundingMethod.card) {
          _invalidateQuote();
          _scheduleQuote();
        }
      }
    } catch (_) {
      if (!_disposed) _paymentConfigurationFailed = true;
    } finally {
      if (!_disposed) {
        _paymentOptionsLoaded = true;
        _loadingPaymentOptions = false;
        _notify();
      }
    }
  }

  void selectCard(String id) {
    if (_disposed || !savedCards.any((card) => card.id == id)) return;
    if (_confirming || unresolvedSubmission || collectionPending) return;
    _selectedCardId = id;
    _invalidateQuote();
    _scheduleQuote();
    _notify();
  }

  Future<void> _loadCatalog() async {
    if (_catalog != null || _disposed) return;
    try {
      final catalog = await _beneficiaries.catalog();
      if (!_disposed) {
        _catalog = catalog;
        if (!unresolvedSubmission && _beneficiary != null &&
            !payoutOptions.any((option) => option.id == _selectedOperatorId)) {
          final options = payoutOptions;
          _selectedOperatorId = options.isEmpty ? null : options.first.id;
          _invalidateQuote();
          _scheduleQuote();
        }
        _notify();
      }
    } catch (_) {
      // The saved primary destination remains usable if the catalog is down.
    }
  }

  void selectBeneficiary(BeneficiaryContact contact) {
    if (_disposed || _confirming || collectionPending || unresolvedSubmission) return;
    _beneficiary = contact;
    _preview = null;
    if (_amountInput == TransferAmountInput.sent) { _receivedAmount = 0; } else { _sentAmount = 0; }
    if (contact.isBankAccount) {
      _fundingMethod = TransferFundingMethod.mobileMoney;
      if (!mobileMoneyAvailable) unawaited(refreshMobileMoney());
    }
    _selectedOperatorId = contact.operatorId;
    _invalidateQuote();
    _scheduleQuote();
    _notify();
    if (_catalog == null) _loadCatalog();
  }

  void selectPayoutOperator(String operatorId) {
    if (_disposed || _confirming || collectionPending || unresolvedSubmission || _selectedOperatorId == operatorId ||
        !payoutOptions.any((option) => option.id == operatorId)) return;
    _selectedOperatorId = operatorId;
    _preview = null;
    if (_amountInput == TransferAmountInput.sent) { _receivedAmount = 0; } else { _sentAmount = 0; }
    _invalidateQuote();
    _scheduleQuote();
    _notify();
  }

  void setSentAmount(String rawValue) {
    if (_disposed || _confirming || collectionPending || unresolvedSubmission) return;
    _amountInput = TransferAmountInput.sent;
    _sentAmount = _parseAmount(rawValue);
    _receivedAmount = 0;
    _invalidateQuote();
    _scheduleQuote();
    _notify();
  }

  void setReceivedAmount(String rawValue) {
    if (_disposed || _confirming || collectionPending || unresolvedSubmission) return;
    _amountInput = TransferAmountInput.received;
    _receivedAmount = _parseAmount(rawValue);
    _sentAmount = 0;
    _invalidateQuote();
    _scheduleQuote();
    _notify();
  }

  void selectSuggestedAmount(num amount) {
    if (_disposed || _confirming || collectionPending || unresolvedSubmission || amount <= 0) return;
    _amountInput = TransferAmountInput.sent;
    _sentAmount = amount;
    _receivedAmount = 0;
    _invalidateQuote();
    _scheduleQuote();
    _notify();
  }

  void selectFundingMethod(TransferFundingMethod method) {
    if (_disposed || _confirming || collectionPending || unresolvedSubmission || paymentConfigurationLoading ||
        _fundingMethod == method || !availableFundingMethods.contains(method)) return;
    _fundingMethod = method;
    _invalidateQuote();
    _scheduleQuote();
    _paypalPayment = null;
    _paymentIdempotencyKey = null;
    _captureIdempotencyKey = null;
    _notify();
  }

  Future<TransferQuote?> ensureQuote() async {
    _quoteDebounce?.cancel();
    if (_submittedQuoteId != null) {
      if (_quote?.id == _submittedQuoteId && _quote?.isUsable == true) return _quote;
      _error = TransferFailure.quoteExpired;
      _notify();
      return null;
    }
    final quoteMatchesInput = _amountInput == TransferAmountInput.sent
        ? _quote?.sentAmount == _sentAmount
        : _quote?.receivedAmount == _receivedAmount;
    if (_mobilePayment?.terminal != true && _quote?.isUsable == true &&
        quoteMatchesInput &&
        _quotedOperatorId == _selectedOperatorId &&
        _quote!.beneficiaryId == _beneficiary?.id) {
      return _quote;
    }
    await _requestQuote();
    return _quote?.isUsable == true ? _quote : null;
  }

  /// The duplicate check concerns exactly the quote displayed in the recap.
  /// A changed or expired quote must be reviewed again; never silently refresh
  /// it and carry confirmation to a different amount/destination.
  Future<DuplicateTransferCheck?> checkDuplicate(String reviewedQuoteId) async {
    if (_disposed || _confirming || _quote?.id != reviewedQuoteId) return null;
    _confirming = true;
    _error = null;
    _notify();
    try {
      if (_quote?.isUsable != true) {
        throw const TransferException(TransferFailure.quoteExpired);
      }
      final result = await _transfers.checkDuplicate(reviewedQuoteId);
      if (_disposed || _quote?.id != reviewedQuoteId) return null;
      _reviewedQuoteId = reviewedQuoteId;
      _duplicateConfirmation = null;
      return result;
    } on TransferException catch (error) {
      if (!_disposed) _error = error.failure;
      return null;
    } catch (_) {
      if (!_disposed) _error = TransferFailure.unexpected;
      return null;
    } finally {
      if (!_disposed) {
        _confirming = false;
        _notify();
      }
    }
  }

  bool acceptDuplicate(String reviewedQuoteId, DuplicateTransferCheck check) {
    if (_disposed || _quote?.id != reviewedQuoteId ||
        _reviewedQuoteId != reviewedQuoteId || _quote?.isUsable != true) {
      _error = TransferFailure.quoteExpired;
      _notify();
      return false;
    }
    _duplicateConfirmation = check.confirmationToken;
    return true;
  }

  Future<TransferQuote?> _quoteForSubmission() async {
    final lockedQuoteId = _submittedQuoteId ?? _reviewedQuoteId;
    if (lockedQuoteId == null) return ensureQuote();
    if (_quote?.id != lockedQuoteId || _quote?.isUsable != true) {
      _error = TransferFailure.quoteExpired;
      _notify();
      return null;
    }
    return _quote;
  }

  /// Declining a warning only discards this local, not-yet-submitted draft.
  void abandonDraft() {
    if (_disposed || _mobilePayment != null || _submittedQuoteId != null ||
        _paypalPayment != null) return;
    _quoteDebounce?.cancel();
    _beneficiary = null;
    _selectedOperatorId = null;
    _sentAmount = 10;
    _receivedAmount = 0;
    _amountInput = TransferAmountInput.sent;
    _fundingMethod = TransferFundingMethod.applePay;
    _invalidateQuote();
    _notify();
  }

  Future<PaypalPaymentIntent?> startPaypalPayment() async {
    if (_confirming || _disposed) return null;
    _confirming = true;
    _error = null;
    _notify();
    try {
      final currentQuote = await _quoteForSubmission();
      if (currentQuote == null || _disposed) return null;
      _submittedQuoteId = currentQuote.id;
      final payment = await _transfers.createPaypalPayment(
        quoteId: currentQuote.id,
        idempotencyKey: _paymentIdempotencyKey ??= _uuid.v4(),
        duplicateConfirmation: _duplicateConfirmation,
      );
      if (!_disposed) _paypalPayment = payment;
      return _disposed ? null : payment;
    } on TransferException catch (error) {
      if (!_disposed) {
        _error = error.failure;
        if (error.failure == TransferFailure.duplicateConfirmationRequired) {
          _submittedQuoteId = null;
          _duplicateConfirmation = null;
        }
      }
      return null;
    } catch (_) {
      if (!_disposed) _error = TransferFailure.unexpected;
      return null;
    } finally {
      if (!_disposed) {
        _confirming = false;
        _notify();
      }
    }
  }

  Future<ConfirmedTransfer?> capturePaypalAndConfirm() async {
    if (_confirming || _disposed) return null;
    final payment = _paypalPayment;
    if (payment == null) return null;
    _confirming = true;
    _error = null;
    _notify();
    try {
      final currentQuote = await _quoteForSubmission();
      if (currentQuote == null || _disposed) return null;
      _submittedQuoteId = currentQuote.id;
      final captured = await _transfers.capturePaypalPayment(
        paymentIntentId: payment.id,
        idempotencyKey: _captureIdempotencyKey ??= _uuid.v4(),
      );
      if (!captured.completed) {
        _error = TransferFailure.unavailable;
        return null;
      }
      _paypalPayment = captured;
      final result = await _transfers.confirm(
        quoteId: currentQuote.id,
        fundingMethod: TransferFundingMethod.paypal,
        paymentIntentId: captured.id,
        idempotencyKey: _idempotencyKey ??= _uuid.v4(),
        duplicateConfirmation: _duplicateConfirmation,
      );
      if (!_disposed) _submissionConfirmed = true;
      return _disposed ? null : result;
    } on TransferException catch (error) {
      if (!_disposed) _error = error.failure;
      return null;
    } catch (_) {
      if (!_disposed) _error = TransferFailure.unexpected;
      return null;
    } finally {
      if (!_disposed) {
        _confirming = false;
        _notify();
      }
    }
  }

  Future<ConfirmedTransfer?> confirm() async {
    if (isBankTransfer || collectionPending) return continueMobileMoney();
    if (paymentConfigurationLoading || !availableFundingMethods.contains(_fundingMethod)) return null;
    if (!stripeEnabled && _fundingMethod == TransferFundingMethod.paypal) {
      return capturePaypalAndConfirm();
    }
    if (_confirming || _disposed || _paymentConfigurationFailed || stripeUnsupported) return null;
    if (_fundingMethod == TransferFundingMethod.card && selectedCard == null) {
      _error = TransferFailure.invalid;
      _notify();
      return null;
    }
    _confirming = true;
    _error = null;
    _notify();
    try {
      final currentQuote = await _quoteForSubmission();
      if (currentQuote == null || _disposed) return null;
      _submittedQuoteId = currentQuote.id;
      if (stripeEnabled && _stripePaymentId == null) {
        final stripePaymentId = await _fundingService!.pay(
          quoteId: currentQuote.id, method: _fundingMethod,
          cardId: _fundingMethod == TransferFundingMethod.card ? _selectedCardId : null,
          idempotencyKey: _paymentIdempotencyKey ??= _uuid.v4(),
          duplicateConfirmation: _duplicateConfirmation);
        if (stripePaymentId == null || _disposed) {
          if (!_disposed) _submittedQuoteId = null; // SDK explicitly cancelled.
          return null;
        }
        _stripePaymentId = stripePaymentId;
      }
      final stripePaymentId = _stripePaymentId;
      final result = await _transfers.confirm(
        quoteId: currentQuote.id,
        fundingMethod: _fundingMethod,
        paymentIntentId: stripePaymentId,
        cardId: _fundingMethod == TransferFundingMethod.card
            ? _selectedCardId : null,
        idempotencyKey: stripePaymentId == null ? (_idempotencyKey ??= _uuid.v4()) : 'stripe-$stripePaymentId',
        duplicateConfirmation: _duplicateConfirmation,
      );
      if (!_disposed) _submissionConfirmed = true;
      return _disposed ? null : result;
    } on TransferException catch (error) {
      if (!_disposed) {
        _error = error.failure;
        if (error.failure == TransferFailure.duplicateConfirmationRequired &&
            _stripePaymentId == null) {
          _submittedQuoteId = null;
          _duplicateConfirmation = null;
        }
      }
      return null;
    } catch (_) {
      if (!_disposed) _error = TransferFailure.unexpected;
      return null;
    } finally {
      if (!_disposed) {
        _confirming = false;
        _notify();
      }
    }
  }

  void _scheduleQuote() {
    _quoteDebounce?.cancel();
    if (_validPreview == null) unawaited(_loadRatePreview());
    _applyEstimate();
    if (_beneficiary == null || !hasUsableDestination || _activeAmount <= 0) {
      return;
    }
    _quoteDebounce = Timer(const Duration(milliseconds: 300), _requestQuote);
  }

  Future<void> _requestQuote() async {
    final contact = _beneficiary;
    final operatorId = _selectedOperatorId;
    if (_disposed ||
        contact == null ||
        operatorId == null ||
        !hasUsableDestination ||
        _activeAmount <= 0) {
      return;
    }
    final generation = ++_quoteGeneration;
    _quoting = true;
    _error = null;
    _notify();
    try {
      final destinationId = operatorId == contact.operatorId
          ? contact.destinationId!
          : await _resolveAlternativeDestination(contact, operatorId);
      if (_disposed || generation != _quoteGeneration) return;
      unawaited(_loadRatePreview(destinationId: destinationId));
      final result = await _transfers.createQuote(
        beneficiaryId: contact.id,
        destinationId: destinationId,
        sentAmount: _amountInput == TransferAmountInput.sent
            ? _sentAmount
            : null,
        receivedAmount: _amountInput == TransferAmountInput.received
            ? _receivedAmount
            : null,
        sentCurrency: _sentCurrency,
      );
      if (!_disposed && generation == _quoteGeneration) {
        if (result.destinationId != destinationId) {
          throw const TransferException(TransferFailure.invalidResponse);
        }
        _quote = result;
        _quotedOperatorId = operatorId;
        _sentAmount = result.sentAmount;
        _receivedAmount = result.receivedAmount;
        _idempotencyKey = _uuid.v4();
      }
    } on BeneficiaryException {
      if (!_disposed && generation == _quoteGeneration) {
        _error = TransferFailure.unavailable;
      }
    } on TransferException catch (error) {
      if (!_disposed && generation == _quoteGeneration) {
        _error = error.failure;
      }
    } catch (_) {
      if (!_disposed && generation == _quoteGeneration) {
        _error = TransferFailure.unexpected;
      }
    } finally {
      if (!_disposed && generation == _quoteGeneration) {
        _quoting = false;
        _notify();
      }
    }
  }

  Future<String> _resolveAlternativeDestination(
    BeneficiaryContact contact,
    String operatorId,
  ) async {
    final phone = contact.phoneE164!;
    final key = '${contact.id}:$operatorId:$phone';
    final request = _alternativeDestinations.putIfAbsent(
      key,
      () => _beneficiaries.ensureSecondaryDestination(
        beneficiaryId: contact.id,
        operatorId: operatorId,
        phoneE164: phone,
      ),
    );
    try {
      return await request;
    } catch (_) {
      _alternativeDestinations.remove(key);
      rethrow;
    }
  }

  num _parseAmount(String rawValue) {
    final normalized = rawValue.trim().replaceAll(',', '.');
    final parsed = num.tryParse(normalized);
    return parsed != null && parsed.isFinite && parsed > 0 ? parsed : 0;
  }

  void _invalidateQuote() {
    if (_mobilePayment?.terminal == true) _mobilePayment = null;
    _reviewedQuoteId = null;
    _duplicateConfirmation = null;
    _submittedQuoteId = null;
    _stripePaymentId = null;
    _submissionConfirmed = false;
    _quoteGeneration++;
    _quote = null;
    _quotedOperatorId = null;
    _quoting = false;
    _idempotencyKey = null;
    _paymentIdempotencyKey = null;
    _captureIdempotencyKey = null;
    _paypalPayment = null;
    _error = null;
  }

  void _notify() {
    if (_disposed) return;
    if (!unresolvedSubmission && !collectionPending && !paymentConfigurationLoading && availableFundingMethods.isNotEmpty && !availableFundingMethods.contains(_fundingMethod)) {
      _fundingMethod = availableFundingMethods.first;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _quoteDebounce?.cancel();
    _quoteGeneration++;
    _previewGeneration++;
    super.dispose();
  }
}
