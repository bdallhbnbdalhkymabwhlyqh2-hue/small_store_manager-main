import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/offline/sync_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/tenant/tenant_scope.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/application/auth_providers.dart';
import '../../auth/application/auth_state_provider.dart';

/// Redeems a short lived, single-use store invitation for the signed-in user.
class AcceptInvitationScreen extends ConsumerStatefulWidget {
  const AcceptInvitationScreen({super.key});

  @override
  ConsumerState<AcceptInvitationScreen> createState() =>
      _AcceptInvitationScreenState();
}

class _AcceptInvitationScreenState
    extends ConsumerState<AcceptInvitationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tokenController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _accept() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final client = ref.read(supabaseClientProvider);
      await client.rpc<String>(
        'accept_store_invitation',
        params: <String, dynamic>{'p_token': _tokenController.text.trim()},
      );
      final scope = await TenantScopeRepository(
        client: client,
      ).activateForCurrentUser();
      if (!mounted) return;
      if (scope != null) {
        ref.read(authStateProvider.notifier).refreshTenantScopeStatus();
      }
      await ref.read(syncControllerProvider.notifier).syncNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم قبول الدعوة. أصبح المتجر متاحًا لحسابك.'),
        ),
      );
      context.go(AppRoutes.settings);
    } on Object {
      if (!mounted) return;
      setState(
        () => _error = 'تعذر قبول الدعوة. تحقق من الرمز والحساب والاتصال.',
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('قبول دعوة موظف')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTheme.screenPadding),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const Icon(Icons.mark_email_read_outlined, size: 48),
                    const SizedBox(height: 16),
                    const Text(
                      'أدخل رمز الدعوة الذي أنشأه مدير المتجر. يجب أن يكون تسجيل الدخول بالحساب الذي تلقى الدعوة.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: _tokenController,
                      minLines: 1,
                      maxLines: 2,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'رمز الدعوة',
                        prefixIcon: Icon(Icons.key_outlined),
                      ),
                      validator: (String? value) =>
                          value == null || value.trim().isEmpty
                          ? 'أدخل رمز الدعوة.'
                          : null,
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _accept,
                      icon: _submitting
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: const Text('قبول الدعوة'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
