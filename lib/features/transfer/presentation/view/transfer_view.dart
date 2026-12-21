import '../../../payments/presentation/payin_copy.dart';
import '../../../payments/presentation/pending_payin.dart';
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/payment_operator_logo.dart';
import '../../../beneficiaries/domain/model/beneficiary_contact.dart';
import '../../../beneficiaries/presentation/widget/beneficiary_avatar.dart';
import '../../../payment_cards/presentation/view/card_text.dart';
import '../../../payment_cards/domain/model/saved_payment_card.dart';
import '../../domain/exception/transfer_exception.dart';
import '../../domain/model/paypal_return_link.dart';
import '../../domain/model/transfer_amount_input.dart';
import '../../domain/model/transfer_quote.dart';
import '../view_model/transfer_view_model.dart';

class TransferView extends StatefulWidget {
  const TransferView({super.key});
  @override
  State<TransferView> createState() => _TransferViewState();
}

class _TransferViewState extends State<TransferView> {
  late final AppLinks _appLinks;
  late final TextEditingController _sentAmount;
  late final TextEditingController _receivedAmount;
  bool _openingReview = false;

  @override
  void initState() {
    super.initState();
    _appLinks = AppLinks();
    _sentAmount = TextEditingController(
      text: context.read<TransferViewModel>().initialAmountText,
    );
    _receivedAmount = TextEditingController();
  }

  @override
  void dispose() {
    _sentAmount.dispose();
    _receivedAmount.dispose();
    super.dispose();
  }

  void _synchronizeQuotedAmount(TransferViewModel viewModel) {
    final input = viewModel.amountInput;
    final amount = input == TransferAmountInput.sent ? viewModel.receivedAmount : viewModel.sentAmount;
    final controller = input == TransferAmountInput.sent ? _receivedAmount : _sentAmount;
    final expected = amount > 0 ? _editableDecimal(amount) : '';
    if (controller.text == expected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || viewModel.amountInput != input) return;
      final current = input == TransferAmountInput.sent ? viewModel.receivedAmount : viewModel.sentAmount;
      if (current != amount || controller.text == expected) return;
      if (amount > 0) { _setAmountText(controller, amount); } else { controller.clear(); }
    });
  }

  void _setAmountText(TextEditingController controller, num amount) {
    final text = _editableDecimal(amount);
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _changeSentAmount(TransferViewModel viewModel, String value) {
    viewModel.setSentAmount(value);
    if (viewModel.receivedAmount > 0) { _setAmountText(_receivedAmount, viewModel.receivedAmount); } else { _receivedAmount.clear(); }
  }

  void _changeReceivedAmount(TransferViewModel viewModel, String value) {
    viewModel.setReceivedAmount(value);
    if (viewModel.sentAmount > 0) { _setAmountText(_sentAmount, viewModel.sentAmount); } else { _sentAmount.clear(); }
  }

  void _selectSuggestedAmount(TransferViewModel viewModel, num amount) {
    FocusScope.of(context).unfocus();
    _setAmountText(_sentAmount, amount);
    viewModel.selectSuggestedAmount(amount);
    if (viewModel.receivedAmount > 0) { _setAmountText(_receivedAmount, viewModel.receivedAmount); } else { _receivedAmount.clear(); }
  }

  Future<void> _chooseBeneficiary(TransferViewModel vm) async {
    final selected = await context.push<BeneficiaryContact>(
      AppRoutes.transferBeneficiaryPicker,
    );
    if (selected != null && mounted) vm.selectBeneficiary(selected);
  }

  Future<void> _continue(TransferViewModel vm) async {
    if (_openingReview) return;
    _openingReview = true;
    try {
      FocusScope.of(context).unfocus();
      final quote = await vm.ensureQuote();
      if (!mounted) return;
      if (quote == null) {
        _showError(vm.error);
        return;
      }
      final confirmedTransferId = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) => _TransferReviewSheet(
          viewModel: vm,
          reviewedQuoteId: quote.id,
          onConfirm: () => _confirmPayment(vm),
          onAbandoned: () {
            vm.abandonDraft();
            _sentAmount.text = vm.initialAmountText;
            _receivedAmount.clear();
            Navigator.of(sheetContext).pop();
          },
          onSubmitted: () => Navigator.of(sheetContext).pop(),
          onConfirmed: (transferId) {
            if (sheetContext.mounted) {
              Navigator.of(sheetContext).pop(transferId);
            }
          },
        ),
      );
      if (mounted && confirmedTransferId != null) {
        context.pop(confirmedTransferId);
      }
    } finally {
      _openingReview = false;
    }
  }

  Future<ConfirmedTransfer?> _confirmPayment(
    TransferViewModel viewModel,
  ) async {
    if (viewModel.stripeEnabled || viewModel.fundingMethod != TransferFundingMethod.paypal) {
      return viewModel.confirm();
    }

    final payment = await viewModel.startPaypalPayment();
    if (!mounted) return null;
    if (payment == null) {
      _showError(viewModel.error);
      return null;
    }

    if (payment.completed) return viewModel.capturePaypalAndConfirm();
    final approvalUrl = Uri.tryParse(payment.approvalUrl ?? '');
    if (approvalUrl == null || !payment.requiresPayerAction) {
      _showPaypalLaunchError();
      return null;
    }

    BuildContext? returnDialog;
    bool? callbackResult;
    final subscription = _appLinks.uriLinkStream.listen((uri) {
      final action = paypalReturnAction(uri, payment.id);
      if (action == null || callbackResult != null) return;
      callbackResult = action == PaypalReturnAction.approved;
      final dialog = returnDialog;
      if (dialog != null && dialog.mounted) {
        returnDialog = null;
        Navigator.of(dialog).pop(callbackResult);
      }
    });

    try {
      bool launched;
      try {
        launched = await launchUrl(
          approvalUrl,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        launched = false;
      }
      if (!launched) {
        if (mounted) _showPaypalLaunchError();
        return null;
      }

      if (!mounted) return null;
      final l10n = AppLocalizations.of(context);
      bool? shouldVerify = callbackResult;
      if (shouldVerify == null) {
        shouldVerify = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) {
            returnDialog = dialogContext;
            // A callback may arrive between opening and building the dialog.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (callbackResult != null &&
                  returnDialog == dialogContext &&
                  dialogContext.mounted) {
                returnDialog = null;
                Navigator.of(dialogContext).pop(callbackResult);
              }
            });
            return AlertDialog(
              title: Text(l10n.transferPaypalReturnTitle),
              content: Text(l10n.transferPaypalReturnMessage),
              actions: [
                TextButton(
                  onPressed: () {
                    returnDialog = null;
                    Navigator.of(dialogContext).pop(false);
                  },
                  child: Text(l10n.cancel),
                ),
                FilledButton(
                  onPressed: () {
                    returnDialog = null;
                    Navigator.of(dialogContext).pop(true);
                  },
                  child: Text(l10n.transferPaypalVerify),
                ),
              ],
            );
          },
        );
      }
      returnDialog = null;
      if (shouldVerify != true || !mounted) return null;
      final result = await viewModel.capturePaypalAndConfirm();
      if (result == null && mounted) _showError(viewModel.error);
      return result;
    } finally {
      await subscription.cancel();
    }
  }

  void _showPaypalLaunchError() {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.transferPaypalLaunchError)),
      );
  }

  void _showError(TransferFailure? failure) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(_errorText(l10n, failure))));
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TransferViewModel>();
    vm.setTrackingVisible(ModalRoute.of(context)?.isCurrent ?? true);
    final l10n = AppLocalizations.of(context);
    if (vm.collectionPending && vm.mobileMoneyFunding != null) {
      return PendingPayinDetail(
        api: vm.mobileMoneyFunding!,
        payment: vm.mobilePayment!,
        onLinked: (id) => context.pop(id),
      );
    }
    final contact = vm.beneficiary;
    final quote = vm.quote;
    final flag = contact == null ? '' : beneficiaryFlag(contact.countryCode);
    final fundingMethods = vm.availableFundingMethods;
    final cards = fundingMethods.contains(TransferFundingMethod.card) ? vm.savedCards : const <SavedPaymentCard>[];
    final fundingValue = vm.fundingSelectionValue;
    final fundingValues = [
      for (final method in fundingMethods)
        if (method != TransferFundingMethod.card) method.apiValue,
      for (final card in cards) 'card:${card.id}',
    ];
    _synchronizeQuotedAmount(vm);
    return PopScope(
      canPop: !vm.confirming || vm.collectionPending,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          onPressed: vm.confirming && !vm.collectionPending ? null : () => context.pop(),
                          icon: const Icon(Icons.close_rounded, size: 28),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.transferSendTitle,
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          if (contact != null)
                            Text(
                              ('$flag ' + contact.countryName).trim(),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      _BeneficiaryCard(
                        contact: contact,
                        loading: vm.initializing,
                        onTap: vm.confirming || vm.collectionPending || vm.unresolvedSubmission
                            ? null
                            : () => _chooseBeneficiary(vm),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _AmountField(
                              label: l10n.transferYouSend,
                              controller: _sentAmount,
                              currency: _displayCurrency(vm.sentCurrency),
                              enabled: !vm.confirming && !vm.collectionPending && !vm.unresolvedSubmission,
                              loading:
                                  vm.quoting &&
                                  vm.amountInput == TransferAmountInput.received,
                              onChanged: (value) => _changeSentAmount(vm, value),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _AmountField(
                              label: l10n.transferAmountReceived,
                              controller: _receivedAmount,
                              currency: _displayCurrency(
                                quote?.receivedCurrency ??
                                    contact?.currencyCode ??
                                    '',
                              ),
                              enabled: !vm.confirming && !vm.collectionPending && !vm.unresolvedSubmission && contact != null,
                              loading:
                                  vm.quoting &&
                                  vm.amountInput == TransferAmountInput.sent,
                              onChanged: (value) =>
                                  _changeReceivedAmount(vm, value),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _SuggestedAmounts(
                        title: l10n.transferSuggestedAmounts,
                        amounts: vm.suggestedAmounts,
                        currency: vm.sentCurrency,
                        selectedAmount:
                            vm.amountInput == TransferAmountInput.sent
                            ? vm.sentAmount
                            : null,
                        enabled: !vm.confirming && !vm.collectionPending && !vm.unresolvedSubmission,
                        onSelected: (amount) =>
                            _selectSuggestedAmount(vm, amount),
                      ),
                      if (contact != null && vm.payoutOptions.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        Text(
                          l10n.transferOperator.toUpperCase(),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final option in vm.payoutOptions) ...[
                          _PayoutOptionTile(
                            key: ValueKey('transfer-payout-${option.id}'),
                            name: option.name,
                            selected: option.id == vm.selectedPayoutOperatorId,
                            enabled: !vm.confirming && !vm.collectionPending && !vm.unresolvedSubmission,
                            onTap: () => vm.selectPayoutOperator(option.id),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                      if (contact != null && vm.payoutOptions.isEmpty) ...[
                        const SizedBox(height: 24),
                        _InlineError(message: l10n.transferBeneficiaryUnavailable),
                      ],
                      if (contact != null) ...[
                        const SizedBox(height: 18),
                        Text(
                          l10n.transferFundingLabel.toUpperCase(),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 9),
                        if (vm.isBankTransfer) ...[
                          Row(children: [
                            const Icon(Icons.phone_android_rounded, size: 20),
                            const SizedBox(width: 10),
                            Text(l10n.fundingMobileMoney),
                          ]),
                          const SizedBox(height: 12),
                          if (vm.sourcesLoading)
                            const LinearProgressIndicator()
                          else if (vm.operatorSelectionRequired)
                            TextButton(
                              onPressed: vm.confirming || vm.unresolvedSubmission ? null : () async {
                                await context.push(AppRoutes.accountInformation);
                                if (mounted) await vm.refreshMobileMoney();
                              },
                              child: Text(payinText(context, 'choose')),
                            )
                          else if (!vm.mobileMoneyAvailable)
                            _InlineError(
                              message: vm.sourcesFailed ? l10n.walletLoadFailed : l10n.payinNoSource,
                              onRetry: vm.refreshMobileMoney,
                            )
                          else
                            Text(vm.sourceFundingLabel ?? l10n.fundingMobileMoney,
                              style: Theme.of(context).textTheme.bodyMedium),
                          const SizedBox(height: 12),
                        ],
                        if (vm.mobilePayment != null) _MobileMoneyStatus(viewModel: vm),
                        if (vm.paymentConfigurationFailed)
                          _InlineError(message: cardText(context, 'stripeUnavailable'), onRetry: vm.refreshCards),
                        if (vm.stripeUnsupported)
                          _InlineError(message: cardText(context, 'stripeUnsupported')),
                        if (!vm.isBankTransfer && vm.stripeEnabled && !vm.paymentConfigurationLoading &&
                            !vm.paymentConfigurationFailed && !vm.supportsStripeApplePay)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(cardText(context, vm.applePayRequiresIos
                                ? 'applePayIosOnly' : 'applePayUnavailable'),
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          ),
                        if (!vm.isBankTransfer) SizedBox(
                          key: const ValueKey('transfer-funding-field'),
                          height: _transferMethodFieldHeight,
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('$fundingValue:${fundingValues.join(',')}'),
                            initialValue: fundingValues.contains(fundingValue) ? fundingValue : null,
                            hint: vm.paymentConfigurationLoading
                                ? Text(cardText(context, 'paymentLoading')) : null,
                            decoration: _methodFieldDecoration(context),
                            isExpanded: true,
                            items: [
                              for (final method in fundingMethods)
                                if (method != TransferFundingMethod.card)
                                  DropdownMenuItem(value: method.apiValue,
                                    child: Row(children: [Icon(_fundingIcon(method), size: 20,
                                      color: const Color(0xFF24466E)), const SizedBox(width: 10),
                                      Text(_fundingLabel(l10n, method))])),
                              for (final card in cards)
                                DropdownMenuItem(value: 'card:${card.id}',
                                  child: Row(children: [const Icon(Icons.credit_card_rounded,
                                    size: 20, color: Color(0xFF24466E)), const SizedBox(width: 10),
                                    Text(card.displayLabel)])),
                            ],
                            onChanged: vm.confirming || vm.collectionPending || vm.unresolvedSubmission || vm.paymentConfigurationLoading ||
                                vm.stripeUnsupported || vm.paymentConfigurationFailed
                                ? null : (value) {
                                    if (value == null) return;
                                    if (value.startsWith('card:')) {
                                      vm.selectCard(value.substring(5));
                                      vm.selectFundingMethod(TransferFundingMethod.card);
                                    } else {
                                      vm.selectFundingMethod(TransferFundingMethod.values.firstWhere(
                                        (method) => method.apiValue == value));
                                    }
                                  },
                          ),
                        ),
                        if (vm.cardManagementAvailable) Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: vm.confirming || vm.unresolvedSubmission ? null : () async {
                              await context.push(AppRoutes.paymentCards);
                              if (mounted) await vm.refreshCards();
                            },
                            icon: Icon(vm.hasSavedCard ? Icons.credit_card_rounded
                                : Icons.add_circle_outline_rounded),
                            label: Text(cardText(context,
                                vm.hasSavedCard ? 'manage' : 'add')),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      if (quote != null) ...[
                        _QuoteLine(
                          label: l10n.transferCurrentRate,
                          value:
                              '1 ${quote.sentCurrency} = ${_exchangeRateDecimal(quote.customerRate)} ${quote.receivedCurrency}',
                        ),
                        const SizedBox(height: 8),
                        _QuoteLine(
                          label: l10n.transferFee,
                          value: _money(context, quote.fee, quote.sentCurrency),
                        ),
                      ] else if (vm.hasEstimatedAmount) ...[
                        Text(payinText(context, 'estimate'),
                          style: Theme.of(context).textTheme.bodySmall),
                        if (vm.quoting) const LinearProgressIndicator(),
                      ] else if (contact != null && vm.quoting)
                        const LinearProgressIndicator()
                      else if (contact == null)
                        Text(
                          l10n.transferChooseForQuote,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      if (vm.error != null) ...[
                        const SizedBox(height: 20),
                        _InlineError(
                          message: quote == null && contact != null &&
                              const {TransferFailure.server, TransferFailure.invalidResponse,
                                TransferFailure.unexpected}.contains(vm.error)
                              ? l10n.quoteLoadFailed : _errorText(l10n, vm.error),
                          onRetry: vm.canRequestQuote ? vm.ensureQuote : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: FilledButton(
                  onPressed: vm.canContinue ? () => _continue(vm) : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(58),
                    backgroundColor: const Color(0xFFFF9400),
                    disabledBackgroundColor: const Color(0xFFFFD49A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: vm.quoting
                      ? SizedBox(
                          width: 23,
                          height: 23,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          l10n.transferContinue,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BeneficiaryCard extends StatelessWidget {
  final BeneficiaryContact? contact;
  final bool loading;
  final VoidCallback? onTap;
  const _BeneficiaryCard({
    required this.contact,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: contact == null
              ? const Color(0xFFFF9800)
              : Theme.of(context).colorScheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(9),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: loading
              ? const SizedBox(
                  height: 42,
                  child: Center(child: CircularProgressIndicator()),
                )
              : contact == null
              ? Row(
                  children: [
                    const CircleAvatar(
                      radius: 22,
                      backgroundColor: Color(0xFFFFF3DF),
                      child: Icon(
                        Icons.person_add_alt_1_rounded,
                        color: Color(0xFFFF9400),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.transferBeneficiary.toUpperCase(),
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            l10n.transferChooseBeneficiary,
                            style: const TextStyle(
                              color: Color(0xFFFF9400),
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFFFF9400),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.transferBeneficiary.toUpperCase(),
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.swap_horiz_rounded,
                          color: Color(0xFFFF9400),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(
                      '${beneficiaryFlag(contact!.countryCode)}  ${contact!.fullName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (contact!.phoneE164?.isNotEmpty == true)
                          contact!.phoneE164!,
                      ].join('  '),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _PayoutOptionTile extends StatelessWidget {
  const _PayoutOptionTile({
    super.key,
    required this.name,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? Theme.of(context).colorScheme.surfaceContainerLow : Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(
          color: selected ? const Color(0xFFFF9400) : Theme.of(context).colorScheme.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: SizedBox(
        height: _transferMethodFieldHeight,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(9),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                PaymentOperatorLogo(name: name, width: 64, height: 40),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: selected ? const Color(0xFFFF9400) : Theme.of(context).colorScheme.outlineVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AmountField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String currency;
  final bool enabled;
  final bool loading;
  final ValueChanged<String> onChanged;
  const _AmountField({
    required this.label,
    required this.controller,
    required this.currency,
    required this.enabled,
    this.loading = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      LengthLimitingTextInputFormatter(12),
    ],
    onChanged: onChanged,
    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
    decoration: _fieldDecoration(context).copyWith(
      labelText: label.toUpperCase(),
      suffixIcon: loading
          ? const Padding(
              padding: EdgeInsets.all(15),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : null,
      suffixText: loading ? null : currency,
      suffixStyle: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _SuggestedAmounts extends StatelessWidget {
  final String title;
  final List<num> amounts;
  final String currency;
  final num? selectedAmount;
  final bool enabled;
  final ValueChanged<num> onSelected;

  const _SuggestedAmounts({
    required this.title,
    required this.amounts,
    required this.currency,
    required this.selectedAmount,
    required this.enabled,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title.toUpperCase(),
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final amount in amounts)
            ChoiceChip(
              label: Text(_suggestedAmountLabel(amount, currency)),
              selected: selectedAmount == amount,
              onSelected: enabled ? (_) => onSelected(amount) : null,
              selectedColor: Theme.of(context).colorScheme.surfaceContainerHigh,
              side: BorderSide(
                color: selectedAmount == amount
                    ? const Color(0xFFFF9400)
                    : Theme.of(context).colorScheme.outlineVariant,
              ),
              labelStyle: TextStyle(
                color: selectedAmount == amount
                    ? const Color(0xFFC86E00)
                    : Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              showCheckmark: false,
            ),
        ],
      ),
    ],
  );
}

class _QuoteLine extends StatelessWidget {
  final String label;
  final String value;
  const _QuoteLine({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Text(
    '$label : $value',
    textAlign: TextAlign.center,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 14),
  );
}

class _InlineError extends StatelessWidget {
  final String message;
  final Future<Object?> Function()? onRetry;
  const _InlineError({required this.message, this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline, color: Color(0xFFE96C15)),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
        if (onRetry != null)
          IconButton(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
          ),
      ],
    ),
  );
}

class _TransferReviewSheet extends StatefulWidget {
  final TransferViewModel viewModel;
  final Future<ConfirmedTransfer?> Function() onConfirm;
  final ValueChanged<String> onConfirmed;
  final VoidCallback onAbandoned, onSubmitted;
  final String reviewedQuoteId;
  const _TransferReviewSheet({
    required this.viewModel,
    required this.onConfirm,
    required this.onConfirmed,
    required this.onAbandoned,
    required this.onSubmitted,
    required this.reviewedQuoteId,
  });

  @override
  State<_TransferReviewSheet> createState() => _TransferReviewSheetState();
}

class _TransferReviewSheetState extends State<_TransferReviewSheet> {
  TransferViewModel get viewModel => widget.viewModel;
  bool _submitting = false;

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      if (!viewModel.unresolvedSubmission) {
        final check = await viewModel.checkDuplicate(widget.reviewedQuoteId);
        if (!mounted || check == null) return;
        if (check.warning != DuplicateWarning.none) {
          final l = AppLocalizations.of(context);
          final accepted = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialog) => AlertDialog(
              title: Text(l.duplicateTitle),
              content: Text(check.warning == DuplicateWarning.pending
                  ? l.duplicatePending : l.duplicateCompleted),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialog, false),
                  child: Text(l.duplicateDecline)),
                FilledButton(onPressed: () => Navigator.pop(dialog, true),
                  child: Text(l.duplicateProceed)),
              ],
            ),
          );
          if (!mounted) return;
          if (accepted != true) {
            widget.onAbandoned();
            return;
          }
        }
        if (!viewModel.acceptDuplicate(widget.reviewedQuoteId, check)) return;
      }
      final result = await widget.onConfirm();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (result != null) {
        widget.onConfirmed(result.id);
      } else if (viewModel.collectionPending) {
        widget.onSubmitted();
      }
      // A server-side duplicate race returns 409. A new click repeats the
      // check and requires explicit acceptance of the newly detected warning.
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: viewModel,
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final quote = viewModel.quote;
      if (quote == null) {
        return SafeArea(child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_errorText(l10n, viewModel.error)),
        ));
      }
      final contact = viewModel.beneficiary!;
      return PopScope(
        canPop: !_submitting && !viewModel.confirming,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            12,
            24,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('transfer-review-back'),
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    icon: const BackButtonIcon(),
                    onPressed: _submitting || viewModel.confirming
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.transferReviewTitle,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _ReviewLine(
                label: l10n.transferBeneficiary,
                value: contact.fullName,
              ),
              _ReviewLine(
                key: const ValueKey('transfer-review-phone'),
                label: l10n.contactPhone,
                value: contact.phoneE164 ?? l10n.contactNoPhone,
              ),
              _PaymentPartyCard(
                key: const ValueKey('transfer-review-payout'),
                label: l10n.transferOperator,
                name: viewModel.selectedPayoutName ?? '—',
                operatorName: viewModel.selectedPayoutName,
              ),
              if (contact.isBankAccount) ...[
                _ReviewLine(label: l10n.bankIbanLabel, value: contact.maskedIban ?? '—'),
                const SizedBox(height: 12),
              ],
              _ReviewLine(
                key: const ValueKey('transfer-review-sent'),
                label: l10n.transferSent,
                value: _money(context, quote.sentAmount, quote.sentCurrency),
              ),
              _PaymentPartyCard(
                key: const ValueKey('transfer-review-funding'),
                label: l10n.transferFundingLabel,
                name: viewModel.fundingMethod == TransferFundingMethod.card &&
                        viewModel.selectedCard != null
                    ? viewModel.selectedCard!.displayLabel
                    : viewModel.isBankTransfer ? (viewModel.sourceFundingLabel ?? l10n.fundingMobileMoney) : _fundingLabel(l10n, viewModel.fundingMethod),
                logoAsset: _fundingLogoAsset(viewModel.fundingMethod),
                fallbackIcon: _fundingIcon(viewModel.fundingMethod),
              ),
              _ReviewLine(
                key: const ValueKey('transfer-review-fee'),
                label: l10n.transferFee,
                value: _money(context, quote.fee, quote.sentCurrency),
              ),
              _ReviewLine(
                label: l10n.transferRate,
                value:
                    '1 ${quote.sentCurrency} = ${_exchangeRateDecimal(quote.customerRate)} ${quote.receivedCurrency}',
              ),
              _ReviewLine(
                label: l10n.transferReceived,
                value: _money(
                  context,
                  quote.receivedAmount,
                  quote.receivedCurrency,
                ),
              ),
              _ReviewLine(
                label: l10n.transferTotalAmount,
                value: _money(context, quote.totalDebited, quote.sentCurrency),
                emphasized: true,
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  l10n.transferTrustWarning,
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4),
                ),
              ),
              if (viewModel.mobilePayment != null)
                _MobileMoneyStatus(viewModel: viewModel),
              if (viewModel.error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _errorText(l10n, viewModel.error),
                  style: const TextStyle(color: Colors.red),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _submitting || viewModel.confirming || viewModel.checkingStatus
                    ? null : _submit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: const Color(0xFFFF9400),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                child: _submitting || viewModel.confirming
                    ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        viewModel.collectionPending ? l10n.payinCheckStatus : l10n.transferConfirm,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                    ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _MobileMoneyStatus extends StatelessWidget {
  final TransferViewModel viewModel;
  const _MobileMoneyStatus({required this.viewModel});
  @override
  Widget build(BuildContext context) {
    final payment = viewModel.mobilePayment;
    if (payment == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final message = payinMessage(l10n, payment);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12), padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(message), const SizedBox(height: 6),
        Text(payment.maskedIban, textDirection: TextDirection.ltr),
      ]),
    );
  }
}

class _ReviewLine extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasized;
  final Widget? trailing;
  const _ReviewLine({
    super.key,
    required this.label,
    required this.value,
    this.emphasized = false,
    this.trailing,
  });
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
                      fontSize: emphasized ? 17 : 15,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _PaymentPartyCard extends StatelessWidget {
  const _PaymentPartyCard({
    super.key,
    required this.label,
    required this.name,
    this.operatorName,
    this.logoAsset,
    this.fallbackIcon = Icons.account_balance_wallet_outlined,
  });

  final String label;
  final String name;
  final String? operatorName;
  final String? logoAsset;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) => _ReviewLine(
    label: label,
    value: name,
    trailing: operatorName != null
        ? PaymentOperatorLogo(
            name: operatorName,
            width: _reviewLogoWidth,
            height: _reviewLogoHeight,
          )
        : ExcludeSemantics(
            child: SizedBox(
              width: _reviewLogoWidth,
              height: _reviewLogoHeight,
              child: logoAsset == null
                  ? Icon(fallbackIcon, size: 24)
                  : Image.asset(
                      logoAsset!,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          Icon(fallbackIcon, size: 24),
                    ),
            ),
          ),
  );
}

const double _transferMethodFieldHeight = 64;
const double _reviewLogoWidth = 56;
const double _reviewLogoHeight = 28;

InputDecoration _methodFieldDecoration(BuildContext context) => _fieldDecoration(context).copyWith(
  constraints: const BoxConstraints.tightFor(height: _transferMethodFieldHeight),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
);

InputDecoration _fieldDecoration(BuildContext context) => InputDecoration(
  filled: true,
  fillColor: Theme.of(context).colorScheme.surface,
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: Color(0xFFFF9400), width: 1.3),
  ),
  labelStyle: TextStyle(
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    fontSize: 11,
    fontWeight: FontWeight.w700,
  ),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
);

String _displayCurrency(String currency) {
  final normalized = currency.trim().toUpperCase();
  return normalized == 'XAF' || normalized == 'XOF' ? 'CFA' : normalized;
}

String _editableDecimal(num value) {
  final decimal = value.toDouble();
  return decimal == decimal.roundToDouble()
      ? decimal.toStringAsFixed(0)
      : decimal.toStringAsFixed(2);
}

String _suggestedAmountLabel(num amount, String currency) {
  final code = currency.trim().toUpperCase();
  final symbol = switch (code) {
    'EUR' => '€',
    'USD' => r'$',
    'GBP' => '£',
    'JPY' || 'CNY' => '¥',
    'KRW' => '₩',
    'INR' => '₹',
    'CAD' => r'CA$',
    'AUD' => r'A$',
    'NZD' => r'NZ$',
    'HKD' => r'HK$',
    'SGD' => r'S$',
    _ => null,
  };
  return symbol == null
      ? '${_editableDecimal(amount)} $code'
      : '$symbol${_editableDecimal(amount)}';
}

String? _fundingLogoAsset(TransferFundingMethod method) => switch (method) {
  TransferFundingMethod.applePay => 'assets/images/transfer/apple_pay.png',
  TransferFundingMethod.googlePay => 'assets/images/transfer/google_pay.png',
  TransferFundingMethod.paypal => 'assets/images/transfer/paypal.png',
  TransferFundingMethod.card || TransferFundingMethod.mobileMoney => null,
};

String _exchangeRateDecimal(num value) {
  if (value > 0 && value < 0.01) {
    var fixed = value.toStringAsFixed(10);
    while (fixed.endsWith('0')) {
      fixed = fixed.substring(0, fixed.length - 1);
    }
    return fixed.endsWith('.') ? fixed.substring(0, fixed.length - 1) : fixed;
  }
  return _decimal(value);
}

String _decimal(num value) {
  final asDouble = value.toDouble();
  return asDouble == asDouble.roundToDouble()
      ? asDouble.toStringAsFixed(0)
      : asDouble.toStringAsFixed(2);
}

String _money(BuildContext context, num amount, String currency) =>
    NumberFormat.currency(
      locale: Localizations.localeOf(context).toLanguageTag(),
      name: currency,
      symbol: currency == 'XAF' || currency == 'XOF' ? 'CFA' : null,
      decimalDigits: currency == 'XAF' || currency == 'XOF' ? 0 : 2,
    ).format(amount);

String _errorText(AppLocalizations l10n, TransferFailure? failure) =>
    switch (failure) {
      TransferFailure.feeUnavailable => l10n.feeUnavailable,
      TransferFailure.rateUnavailable => l10n.homeNoRateAvailable,
      TransferFailure.corridorUnavailable => l10n.transferUnavailableError,
      TransferFailure.invalid => l10n.transferInvalidError,
      TransferFailure.sessionExpired => l10n.contactSessionError,
      TransferFailure.notFound => l10n.transferBeneficiaryUnavailable,
      TransferFailure.conflict => l10n.transferConflictError,
      TransferFailure.duplicateConfirmationRequired => l10n.duplicateRetry,
      TransferFailure.quoteExpired => l10n.transferQuoteExpired,
      TransferFailure.amountBelowMinimum =>
        l10n.transferAmountBelowMinimumError,
      TransferFailure.amountAboveMaximum =>
        l10n.transferAmountAboveMaximumError,
      TransferFailure.unavailable => l10n.transferUnavailableError,
      TransferFailure.payoutUnavailable => _payoutUnavailableText(l10n.localeName),
      TransferFailure.providerUnavailable => _providerUnavailableText(l10n.localeName),
      TransferFailure.paymentNotCompleted => _paymentNotCompletedText(l10n.localeName),
      TransferFailure.network => l10n.contactNetworkError,
      TransferFailure.timeout => l10n.homeTimeoutError,
      TransferFailure.server ||
      TransferFailure.invalidResponse ||
      TransferFailure.unexpected ||
      null => l10n.contactServerError,
    };

String _payoutUnavailableText(String locale) => switch (locale.split(RegExp('[-_]')).first) {
  'fr' => 'Ce moyen de réception est indisponible pour ce pays. Choisissez un autre moyen.',
  'es' => 'Este método de recepción no está disponible en este país. Elige otro método.',
  'zh' => '此国家暂不支持该收款方式。请选择其他方式。',
  'hi' => 'इस देश में यह प्राप्ति विधि उपलब्ध नहीं है। दूसरी विधि चुनें।',
  _ => 'This receiving method is unavailable for this country. Choose another method.',
};

String _paymentNotCompletedText(String locale) => switch (locale.split(RegExp('[-_]')).first) {
  'fr' => 'La validation du paiement a échoué. Vérifiez votre historique avant de réessayer.',
  'es' => 'No se pudo validar el pago. Revisa tu historial antes de volver a intentarlo.',
  'zh' => '付款验证失败。请先查看交易记录，再重试。',
  'hi' => 'भुगतान सत्यापन विफल हुआ। फिर से प्रयास करने से पहले अपना इतिहास देखें।',
  _ => 'Payment verification failed. Check your history before trying again.',
};

String _providerUnavailableText(String locale) => switch (locale.split(RegExp('[-_]')).first) {
  'fr' => 'Le service de transfert est momentanément indisponible. Réessayez dans un instant.',
  'es' => 'El servicio de transferencias no está disponible temporalmente. Inténtalo de nuevo en un momento.',
  'zh' => '转账服务暂时不可用。请稍后重试。',
  'hi' => 'स्थानांतरण सेवा अस्थायी रूप से अनुपलब्ध है। थोड़ी देर में फिर से प्रयास करें।',
  _ => 'The transfer service is temporarily unavailable. Please try again shortly.',
};


String _fundingLabel(
  AppLocalizations l10n,
  TransferFundingMethod method,
) => switch (method) {
  TransferFundingMethod.applePay => l10n.transferFundingApplePay,
  TransferFundingMethod.googlePay => l10n.transferFundingGooglePay,
  TransferFundingMethod.paypal => l10n.transferFundingPaypal,
  TransferFundingMethod.card => l10n.transferFundingCard,
  TransferFundingMethod.mobileMoney => l10n.fundingMobileMoney,
};

IconData _fundingIcon(TransferFundingMethod method) => switch (method) {
  TransferFundingMethod.applePay => Icons.apple,
  TransferFundingMethod.googlePay => Icons.g_mobiledata_rounded,
  TransferFundingMethod.paypal => Icons.account_balance_wallet_rounded,
  TransferFundingMethod.card => Icons.credit_card_rounded,
  TransferFundingMethod.mobileMoney => Icons.phone_android_rounded,
};
