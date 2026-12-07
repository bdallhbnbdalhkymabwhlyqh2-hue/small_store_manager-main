import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/yemeni_phone.dart';
import '../application/auth_state_provider.dart';
import '../domain/auth_models.dart';

/// Creates an account through the existing Supabase-backed auth provider.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _storeNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _storeNameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit(AppLocalizations texts) async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final registered = await ref
        .read(authStateProvider.notifier)
        .signUp(
          fullName: _nameController.text.trim(),
          phone: _phoneController.text,
          email: _emailController.text.trim(),
          password: _passwordController.text,
          storeName: _storeNameController.text.trim(),
        );
    if (!mounted || !registered) return;

    if (ref.read(authStateProvider).isAuthenticated) {
      context.go(AppRoutes.home);
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(texts.signupConfirmationMessage)),
      );
    context.go(AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final theme = Theme.of(context);
    final texts = AppLocalizations.of(context);

    ref.listen<AuthState>(authStateProvider, (previous, next) {
      if (next.error == null || next.error == previous?.error) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(next.error!)));
    });

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          onPressed: authState.isSubmitting
              ? null
              : () => context.go(AppRoutes.login),
          tooltip: 'تسجيل الدخول',
          icon: const Icon(Icons.arrow_back),
        ),
        title: Text(texts.createAccount),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.storefront,
                      size: 52,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 18),
                    TextFormField(
                      key: const ValueKey<String>('register-name'),
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: texts.name,
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? texts.enterName
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey<String>('register-store-name'),
                      controller: _storeNameController,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: texts.storeName,
                        prefixIcon: const Icon(Icons.store_outlined),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? texts.enterStoreName
                          : value.trim().length <= 120
                          ? null
                          : 'اسم المتجر طويل جدًا',
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey<String>('register-phone'),
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: texts.phoneNumber,
                        hintText: '771234567',
                        prefixIcon: const Icon(Icons.phone),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return texts.enterPhone;
                        }
                        return YemeniPhone.isValidInput(value)
                            ? null
                            : texts.invalidPhone;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey<String>('register-email'),
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      textDirection: TextDirection.ltr,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: texts.email,
                        prefixIcon: const Icon(Icons.email_outlined),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return texts.enterEmail;
                        }
                        return AuthInputValidation.isValidEmail(value)
                            ? null
                            : texts.invalidEmail;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey<String>('register-password'),
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textDirection: TextDirection.ltr,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: texts.password,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _obscurePassword
                              ? 'إظهار ${texts.password}'
                              : 'إخفاء ${texts.password}',
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return texts.enterPassword;
                        }
                        return value.length >=
                                AuthInputValidation.minimumPasswordLength
                            ? null
                            : texts.weakPassword;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const ValueKey<String>('register-confirm-password'),
                      controller: _confirmPasswordController,
                      obscureText: _obscureConfirmPassword,
                      textDirection: TextDirection.ltr,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: texts.confirmPassword,
                        prefixIcon: const Icon(Icons.lock_reset_outlined),
                        suffixIcon: IconButton(
                          tooltip: _obscureConfirmPassword
                              ? 'إظهار ${texts.confirmPassword}'
                              : 'إخفاء ${texts.confirmPassword}',
                          icon: Icon(
                            _obscureConfirmPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(
                            () => _obscureConfirmPassword =
                                !_obscureConfirmPassword,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return texts.enterPasswordAgain;
                        }
                        return value == _passwordController.text
                            ? null
                            : texts.passwordsDoNotMatch;
                      },
                      onFieldSubmitted: (_) => _submit(texts),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: authState.isSubmitting
                          ? null
                          : () => _submit(texts),
                      child: authState.isSubmitting
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(texts.register),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: authState.isSubmitting
                          ? null
                          : () => context.go(AppRoutes.login),
                      child: Text(texts.alreadyHaveAccount),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
