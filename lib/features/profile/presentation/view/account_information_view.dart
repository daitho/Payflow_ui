import '../../../payments/presentation/payin_copy.dart';
import 'dart:async';
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../view_model/account_view_model.dart';
import '../../domain/account_repository.dart';
import '../../../../l10n/app_localizations.dart';

class AccountInformationView extends StatefulWidget {
  const AccountInformationView({super.key});

  @override
  State<AccountInformationView> createState() => _AccountInformationState();
}

class _AccountInformationState extends State<AccountInformationView> {
  late final AccountViewModel vm;
  AccountInfo? get data => vm.account;
  PhoneChallenge? get challenge => vm.challenge;
  final streetController = TextEditingController();
  final complementController = TextEditingController();
  final postalCodeController = TextEditingController();
  final cityController = TextEditingController();
  final phoneController = TextEditingController();
  final trustedCodeController = TextEditingController();
  final smsCodeController = TextEditingController();
  List<TextEditingController> get fields => [streetController, complementController, postalCodeController, cityController, phoneController, trustedCodeController, smsCodeController];
  bool busy = false;
  String? error;
  int wait = 0;
  Timer? timer;
  String edit = '';
  String tr(String fr, String en) => Localizations.localeOf(context).languageCode == 'fr' ? fr : en;

  @override
  void initState() {
    super.initState();
    vm = context.read<AccountViewModel>();
    _run(vm.load);
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final field in fields) { field.dispose(); }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    if (busy) return;
    setState(() { busy = true; error = null; });
    try {
      await task();
    } catch (e) {
      if (!mounted) return;
      error = switch (e is AccountFailure ? e.code : '') {
        'format' => tr('Utilisez le format international avec l’indicatif.', 'Include the country code.'),
        'unchanged' => tr('Ce numéro est déjà vérifié.', 'Already verified.'),
        'codes' => tr('Saisissez les deux codes à six chiffres.', 'Enter both six-digit codes.'),
        'AUTH_010' => tr('Ce numéro est déjà utilisé.', 'Number already in use.'),
        'VERIFY_002' => tr('Vérifiez les deux codes.', 'Check both codes.'),
        'VERIFY_003' || 'VERIFY_004' || 'VERIFY_007' =>
          tr('Demandez de nouveaux codes.', 'Request new codes.'),
        'VERIFY_005' => tr('Limite d’envoi atteinte. Réessayez plus tard.', 'Sending limit reached. Try later.'),
        'VERIFY_006' || 'TECH_005' => tr('Envoi indisponible. Vérifiez vos moyens de contact ou contactez le support.', 'Delivery unavailable. Check your contacts or contact support.'),
        _ => tr('Opération impossible. Actualisez vos informations.', 'Unable to complete. Refresh your information.'),
      };
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _edit(String mode) {
    final a = data!.address;
    setState(() {
      edit = mode;
      error = null;
      vm.reset();
      for (final f in fields) { f.clear(); }
      streetController.text = a.street;
      complementController.text = a.complement;
      postalCodeController.text = a.postalCode;
      cityController.text = a.city;
      phoneController.text = data!.phone ?? '';
    });
  }

  Future<void> _save() async {
    final address = (street: streetController.text.trim(), complement: complementController.text.trim(),
      postalCode: postalCodeController.text.trim(), city: cityController.text.trim());
    if (address.street.isEmpty || address.city.isEmpty) {
      error = tr('Renseignez la rue et la ville.', 'Enter street and city.');
      return;
    }
    await vm.saveAddress(address);
    if (mounted) _done();
  }

  Future<void> _send() async {
    await vm.send(phoneController.text);
    if (!mounted) return;
    phoneController.text = vm.pendingNumber!;
    trustedCodeController.clear();
    smsCodeController.clear();
    wait = challenge!.resendSeconds;
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || wait <= 1) t.cancel();
      if (mounted && wait > 0) setState(() => wait--);
    });
  }

  Future<void> _confirm() async {
    await vm.confirm(trustedCodeController.text, smsCodeController.text);
    if (mounted) _done();
  }

  void _done() {
    _edit('');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('Informations enregistrées.', 'Information saved.'))));
  }

  Widget _field(TextEditingController controller, String label, int limit) {
    final isCode = controller == trustedCodeController || controller == smsCodeController;
    final isPhone = controller == phoneController;
    return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller, enabled: !busy && (!isPhone || challenge == null),
      maxLength: limit, obscureText: isCode, autocorrect: false,
      keyboardType: isCode ? TextInputType.number : isPhone ? TextInputType.phone : TextInputType.text,
      inputFormatters: isCode ? [FilteringTextInputFormatter.digitsOnly] : null,
      decoration: InputDecoration(labelText: label, counterText: '', border: const OutlineInputBorder()),
    ),
  );

  }

  Widget _row(String label, Object? value, {bool? verified}) => ListTile(
    contentPadding: EdgeInsets.zero, title: Text(label, style: Theme.of(context).textTheme.bodySmall),
    subtitle: Text(value == null || value.toString().trim().isEmpty ? '—' : value.toString(),
      style: Theme.of(context).textTheme.titleMedium),
    trailing: verified == null ? null : Tooltip(
      message: verified ? tr('Vérifié', 'Verified') : tr('Non vérifié', 'Unverified'),
      child: Icon(verified ? Icons.verified : Icons.info_outline,
        color: verified ? Theme.of(context).colorScheme.secondary : null)),
  );

  Widget _section(String title, List<Widget> children, {String? mode}) => Card(
    elevation: 0, color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
          if (mode != null && edit.isEmpty)
            IconButton(tooltip: tr('Modifier', 'Edit'), icon: const Icon(Icons.edit_outlined),
              onPressed: busy ? null : () => _edit(mode)),
        ]),
        ...children,
        if (mode != null && mode == edit) ...[
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (busy) const LinearProgressIndicator(),
          FilledButton(onPressed: busy || (mode == 'phone' && challenge == null && wait > 0)
              ? null : () => _run(mode == 'address' ? _save : challenge == null ? _send : _confirm),
            child: Text(mode == 'address' ? tr('Enregistrer', 'Save') : challenge != null
              ? tr('Confirmer le numéro', 'Confirm number') : wait > 0 ? '$wait s' : tr('Envoyer les codes', 'Send codes'))),
          if (challenge != null)
            TextButton(onPressed: busy || wait > 0 ? null : () => _run(_send),
              child: Text(wait > 0 ? '$wait s' : tr('Renvoyer les codes', 'Resend codes'))),
          TextButton(onPressed: busy ? null : () => _edit(''),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel)),
        ],
      ],
    )),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final u = data;
    final a = u?.address;
    final date = u?.createdAt;
    return Scaffold(
      appBar: AppBar(title: Text(l.accountInformation), centerTitle: true),
      body: SafeArea(child: u == null ? Center(child: busy ? const CircularProgressIndicator()
        : TextButton(onPressed: () => _run(vm.load), child: Text('${error ?? ''}  ${l.retry}')))
        : ListView(padding: const EdgeInsets.all(16), children: [
          _section(tr('Identité', 'Identity'), [
            _row(tr('Prénom', 'First name'), u.firstName),
            _row(tr('Nom', 'Last name'), u.lastName),
            _row(tr('Identifiant PayFlow', 'PayFlow ID'), u.publicId),
            _row(tr('E-mail', 'Email'), u.email, verified: u.emailVerified),
          ]),
          _section(tr('Téléphone', 'Phone'), [
            _row(tr('Numéro actuel', 'Current number'), u.phone, verified: u.phoneVerified),
            if (vm.payinFailed)
              TextButton(onPressed: busy ? null : () => _run(vm.refreshPayin), child: Text(l.retry)),
            if (vm.payin?.operators.isNotEmpty == true) ...[
              DropdownButtonFormField<String>(
                key: ValueKey('operator-${vm.payin?.operatorCode}'),
                initialValue: vm.payin!.operators.any((o) => o.code == vm.payin!.operatorCode)
                    ? vm.payin!.operatorCode : null,
                decoration: InputDecoration(labelText: payinText(context, 'operator')),
                isExpanded: true,
                items: [for (final operator in vm.payin!.operators)
                  DropdownMenuItem(value: operator.code, child: Text(operator.label))],
                onChanged: busy || !u.phoneVerified ? null : (code) {
                  if (code != null) _run(() => vm.selectOperator(code));
                },
              ),
              if (!u.phoneVerified) Text(payinText(context, 'verify')),
            ],
            if (edit == 'phone') ...[
              _field(phoneController, tr('Numéro à vérifier', 'Number to verify'), 24),
              if (challenge != null) ...[
                _field(trustedCodeController, challenge!.channel == 'EMAIL' ? tr('Code reçu par e-mail', 'Email code')
                  : tr('Code sur l’ancien numéro', 'Old number code'), 6),
                _field(smsCodeController, tr('Code SMS du nouveau numéro', 'New number SMS code'), 6),
              ] else Text(tr('Confirmez avec votre e-mail vérifié ou votre ancien numéro, puis avec le SMS reçu sur le nouveau numéro.',
                'Confirm using your verified email or old number and the SMS sent to the new number.')),
            ],
          ], mode: 'phone'),
          _section(tr('Adresse postale', 'Postal address'), [
            _row(tr('Pays de résidence', 'Residence country'), u.country),
            if (edit == 'address') ...[
              _field(streetController, tr('N° et rue', 'Street address'), 160),
              _field(complementController, tr('Complément (facultatif)', 'Address line 2 (optional)'), 120),
              _field(postalCodeController, tr('Code postal', 'Postal code'), 20),
              _field(cityController, tr('Ville', 'City'), 100),
            ] else _row(tr('Adresse', 'Address'), [a?.street, a?.complement, a?.postalCode, a?.city]
              .whereType<String>().where((s) => s.isNotEmpty).join(', ')),
          ], mode: 'address'),
          _section(tr('Compte', 'Account'), [
            _row(tr('Statut', 'Status'), u.status, verified: u.verified),
            _row(tr('Rôle', 'Role'), u.role),
            _row(tr('Devise principale', 'Main currency'), u.currency),
            _row(tr('Membre depuis', 'Member since'), date == null ? null : MaterialLocalizations.of(context).formatMediumDate(date)),
          ]),
        ])),
    );
  }
}
