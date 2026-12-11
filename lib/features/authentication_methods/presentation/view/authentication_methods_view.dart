import 'package:flutter/material.dart';
import 'package:dio/dio.dart';

import '../../../auth/data/social/social_credential_service.dart';
import '../../../auth/presentation/widget/social_provider_logo.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/router/app_routes.dart';
import '../../../auth/domain/model/verification_channel.dart';
import '../../domain/model/linked_provider.dart';
import '../view_model/authentication_methods_view_model.dart';
import 'authentication_methods_copy.dart';

class AuthenticationMethodsView extends StatefulWidget {
  const AuthenticationMethodsView({super.key});

  @override
  State<AuthenticationMethodsView> createState() => _AuthenticationMethodsViewState();
}

class _AuthenticationMethodsViewState extends State<AuthenticationMethodsView> {
  bool _linkInProgress = false;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthenticationMethodsViewModel>();
    final copy = AuthenticationMethodsCopy.of(context);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        centerTitle: true,
        title: Text(
          copy.title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        leading: IconButton(
          onPressed: context.pop,
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
        ),
      ),
      body: vm.loading && vm.email.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              children: [
                _Section(copy.identifiers),
                _Card(
                  children: [
                    _MethodTile(
                      icon: Icons.alternate_email_rounded,
                      title: copy.email,
                      subtitle: vm.email,
                      verified: vm.emailVerified,
                      verifiedLabel: copy.verified,
                      verifyLabel: copy.verify,
                      onTap: vm.emailVerified || vm.loading
                          ? null
                          : () =>
                                _start(context, vm, VerificationChannel.email),
                    ),
                    const Divider(height: 1, indent: 68),
                    _MethodTile(
                      icon: Icons.phone_iphone_rounded,
                      title: copy.phone,
                      subtitle: vm.phone,
                      verified: vm.phoneVerified,
                      verifiedLabel: copy.verified,
                      verifyLabel: copy.verify,
                      onTap: vm.phoneVerified || vm.loading
                          ? null
                          : () =>
                                _start(context, vm, VerificationChannel.phone),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _Section(copy.linkedAccounts),
                _Card(
                  children: [
                    _ProviderTile(
                      name: 'Google',
                      status: _providerStatus(vm, copy, ExternalProvider.google),
                      linked: vm.provider(ExternalProvider.google)?.linked ?? false,
                      onTap: _canLink(vm, ExternalProvider.google) ? () => _link(context, vm, ExternalProvider.google) : null,
                    ),
                    const Divider(height: 1, indent: 68),
                    _ProviderTile(
                      name: 'Apple',
                      status: _providerStatus(vm, copy, ExternalProvider.apple),
                      linked: vm.provider(ExternalProvider.apple)?.linked ?? false,
                      onTap: _canLink(vm, ExternalProvider.apple) ? () => _link(context, vm, ExternalProvider.apple) : null,
                    ),
                    const Divider(height: 1, indent: 68),
                    _ProviderTile(
                      name: 'Facebook',
                      status: _providerStatus(vm, copy, ExternalProvider.facebook),
                      linked: vm.provider(ExternalProvider.facebook)?.linked ?? false,
                      onTap: _canLink(vm, ExternalProvider.facebook) ? () => _link(context, vm, ExternalProvider.facebook) : null,
                    ),
                  ],
                ),
                if (vm.error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    copy.error,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFD43C3C)),
                  ),
                ],
                if (vm.linking) const Center(child: CircularProgressIndicator()),
              ],
            ),
    );
  }

  String _providerStatus(
    AuthenticationMethodsViewModel vm,
    AuthenticationMethodsCopy copy,
    ExternalProvider provider,
  ) {
    if (vm.providersLoading) return copy.loadingProviders;
    final linked = vm.provider(provider);
    if (linked == null) return copy.error;
    if (linked.linked) return copy.linked;
    if (!linked.available || !SocialCredentialService.supportsProvider(provider.apiValue)) return copy.unavailable;
    return copy.notLinked;
  }

  bool _canLink(AuthenticationMethodsViewModel vm, ExternalProvider provider) {
    final state = vm.provider(provider);
    return state != null && state.available && !state.linked &&
        SocialCredentialService.supportsProvider(provider.apiValue) &&
        !vm.providersLoading && !vm.linking && !_linkInProgress;
  }

  Future<void> _link(BuildContext context, AuthenticationMethodsViewModel vm, ExternalProvider provider) async {
    if (!_canLink(vm, provider)) return;
    setState(() => _linkInProgress = true);
    final password = TextEditingController();
    try {
      final currentPassword = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Lier ${provider.name}'),
          content: TextField(controller: password, obscureText: true, autofocus: true,
            decoration: const InputDecoration(labelText: 'Mot de passe PayFlow actuel')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Annuler')),
            FilledButton(onPressed: () { if (password.text.isNotEmpty) Navigator.pop(dialogContext, password.text); }, child: const Text('Continuer')),
          ],
        ),
      );
      if (currentPassword == null || !context.mounted) return;
      final credential = await SocialCredentialService.instance.acquire(provider.name);
      if (credential == null || !context.mounted) return;
      await vm.link(provider: provider, credential: credential.token, currentPassword: currentPassword, expectedNonce: credential.expectedNonce);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Compte associé.')));
    } on DioException catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.response?.data is Map ? ((error.response!.data as Map)['message']?.toString() ?? 'Impossible de lier ce compte.') : 'Impossible de lier ce compte.')));
    } on StateError catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message.toString())));
    } on UnsupportedError catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message?.toString() ?? 'Connexion indisponible.')));
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('La liaison a échoué. Réessaie.')));
    } finally {
      password.dispose();
      if (mounted) setState(() => _linkInProgress = false);
    }
  }

  Future<void> _start(
    BuildContext context,
    AuthenticationMethodsViewModel vm,
    VerificationChannel channel,
  ) async {
    final challenge = await vm.start(channel);
    if (!context.mounted || challenge == null) return;

    final verified = await context.push<bool>(
      AppRoutes.verifyIdentifier,
      extra: challenge,
    );
    if (verified == true) {
      await vm.load();
    }
  }
}

class _Section extends StatelessWidget {
  final String label;
  const _Section(this.label);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: .7,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Theme.of(context).colorScheme.surfaceContainerLow),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _MethodTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool verified;
  final String verifiedLabel;
  final String verifyLabel;
  final VoidCallback? onTap;

  const _MethodTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.verified,
    required this.verifiedLabel,
    required this.verifyLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        child: Icon(icon, color: const Color(0xFF167C73)),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: verified
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.verified_rounded,
                  color: Color(0xFF2E9B62),
                  size: 18,
                ),
                const SizedBox(width: 5),
                Text(
                  verifiedLabel,
                  style: const TextStyle(
                    color: Color(0xFF2E9B62),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            )
          : Text(
              verifyLabel,
              style: const TextStyle(
                color: Color(0xFFFF8A00),
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

class _ProviderTile extends StatelessWidget {
  final String name;
  final String status;
  final bool linked;
  final VoidCallback? onTap;
  const _ProviderTile({
    required this.name,
    required this.status,
    required this.linked,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        child: SocialProviderLogo(provider: name),
      ),
      title: Text(name),
      subtitle: Text(status),
      trailing: linked
          ? const Icon(Icons.verified_rounded, color: Color(0xFF2E9B62))
          : onTap == null ? null : const Icon(Icons.chevron_right_rounded),
    );
  }
}
