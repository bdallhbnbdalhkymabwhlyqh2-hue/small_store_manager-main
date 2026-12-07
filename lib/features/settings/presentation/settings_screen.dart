import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/data/hive_data_source.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/offline/sync_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/tenant/tenant_scope.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/application/auth_providers.dart';
import '../../auth/application/auth_state_provider.dart';
import '../application/print_settings_providers.dart';
import '../application/settings_providers.dart';
import '../application/store_profile_providers.dart';
import '../domain/print_settings.dart';
import '../domain/store_profile.dart';

typedef PrintSettingsPreviewCallback =
    Future<void> Function(
      BuildContext context,
      PrintSettingsScope scope,
      PrintSettings settings,
    );

/// Arabic RTL settings for store identity, appearance, printing and sync.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.onPrintSettingsPreview});

  /// Optional Phase 2 hook for opening a generated document preview.
  final PrintSettingsPreviewCallback? onPrintSettingsPreview;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _profileFormKey = GlobalKey<FormState>();
  final _storeNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  bool _profileDirty = false;
  bool _savingProfile = false;
  PrintSettingsScope _printScope = PrintSettingsScope.defaults;
  TenantScope? _tenantScope;
  bool _isPlatformOwner = false;

  @override
  void initState() {
    super.initState();
    _setProfileFields(
      HiveDataSource.hasActiveTenant
          ? ref.read(storeProfileProvider)
          : StoreProfile.empty,
    );
    unawaited(_loadTenantScope());
  }

  @override
  void dispose() {
    _storeNameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<StoreProfile>(storeProfileProvider, (previous, next) {
      if (!_profileDirty && HiveDataSource.hasActiveTenant) {
        _setProfileFields(next);
      }
    });
    final settings = ref.watch(settingsProvider);
    final sync = ref.watch(syncControllerProvider);
    final connection = ref.watch(networkStatusProvider);
    final printConfig = ref.watch(printSettingsProvider);
    final texts = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(texts.settings)),
      body: ListView(
        padding: const EdgeInsets.all(AppTheme.screenPadding),
        children: [
          _SettingsCard(
            title: 'المتجر والفرع النشط',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.store_mall_directory_outlined),
              title: Text(_tenantScope?.storeName ?? 'لا يوجد نطاق متجر نشط'),
              subtitle: Text(
                _tenantScope == null
                    ? 'سجّل الدخول واختر متجرًا وفرعًا لإدارة بياناته.'
                    : '${_tenantScope!.branchName} • ${_tenantScope!.role}',
              ),
              trailing: OutlinedButton(
                onPressed: _selectTenantScope,
                child: const Text('تغيير'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _SettingsCard(
            title: 'إدارة الوصول',
            child: Column(
              children: [
                if (_tenantScope != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.manage_accounts_outlined),
                    title: const Text('الموظفون والفروع والصلاحيات'),
                    subtitle: const Text(
                      'تُراجع الصلاحيات على الخادم عند كل عملية.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.storeManagement),
                  ),
                if (_tenantScope != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_balance_wallet_outlined),
                    title: const Text('الصندوق والحركات النقدية'),
                    subtitle: const Text(
                      'رصيد مستقل لكل فرع مع طابور تسويات يعمل دون اتصال.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.cashManagement),
                  ),
                if (_tenantScope != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.assignment_return_outlined),
                    title: const Text('مرتجعات المبيعات'),
                    subtitle: const Text(
                      'تُسجل محليًا ثم يتحقق الخادم من الكميات والمبالغ.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.saleReturns),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.mail_outline),
                  title: const Text('قبول دعوة موظف'),
                  subtitle: const Text(
                    'أدخل رمز الدعوة الذي استلمته من مدير المتجر.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.acceptInvitation),
                ),
                if (_isPlatformOwner)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.admin_panel_settings_outlined),
                    title: const Text('إدارة المنصة'),
                    subtitle: const Text(
                      'إعدادات المنصة وحالات المتاجر وسجلها الإداري.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.platformManagement),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SettingsCard(
            title: 'بيانات المتجر',
            child: Form(
              key: _profileFormKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _storeNameController,
                    maxLength: StoreProfile.maxNameLength,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'اسم المتجر'),
                    onChanged: (_) => _profileDirty = true,
                    validator: StoreProfile.validateName,
                  ),
                  TextFormField(
                    controller: _phoneController,
                    maxLength: StoreProfile.maxPhoneLength,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'رقم الهاتف'),
                    onChanged: (_) => _profileDirty = true,
                    validator: StoreProfile.validatePhone,
                  ),
                  TextFormField(
                    controller: _addressController,
                    maxLength: StoreProfile.maxAddressLength,
                    maxLines: 2,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(labelText: 'العنوان'),
                    onChanged: (_) => _profileDirty = true,
                    validator: StoreProfile.validateAddress,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton.icon(
                      onPressed: _savingProfile ? null : _saveProfile,
                      icon: _savingProfile
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: const Text('حفظ بيانات المتجر'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _SettingsCard(
            title: 'المظهر واللغة',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  texts.language,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                RadioGroup<String>(
                  groupValue: settings.localeCode,
                  onChanged: (String? value) {
                    if (value != null) {
                      ref.read(settingsProvider.notifier).setLocale(value);
                    }
                  },
                  child: Column(
                    children: [
                      RadioListTile<String>(
                        value: AppLocalizations.arLanguageCode,
                        title: Text(texts.arabic),
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<String>(
                        value: AppLocalizations.enLanguageCode,
                        title: Text(texts.english),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Text(
                  texts.theme,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                RadioGroup<ThemeMode>(
                  groupValue: settings.themeMode,
                  onChanged: (ThemeMode? value) {
                    if (value != null) {
                      ref.read(settingsProvider.notifier).setThemeMode(value);
                    }
                  },
                  child: Column(
                    children: [
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.system,
                        title: Text(texts.themeSystem),
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.light,
                        title: Text(texts.themeLight),
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<ThemeMode>(
                        value: ThemeMode.dark,
                        title: Text(texts.themeDark),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SettingsCard(
            title: 'الطباعة وتنسيق المستندات',
            child: _PrintSettingsControls(
              scope: _printScope,
              config: printConfig,
              onScopeChanged: (scope) => setState(() => _printScope = scope),
              onChanged: _savePrintSettings,
              onPreview: _previewPrintSettings,
              onRestoreDefaults: _restorePrintSettings,
            ),
          ),
          const SizedBox(height: 12),
          _SettingsCard(
            title: 'العمل دون اتصال والمزامنة',
            child: Column(
              children: [
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.phone_android_rounded),
                  title: Text('العمل دون اتصال مفعّل'),
                  subtitle: Text(
                    'تُحفظ البيانات على هذا الجهاز، وتنتظر العمليات الاتصال لمزامنتها.',
                  ),
                ),
                connection.when(
                  data: (online) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      online ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                      color: online
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                    title: Text(online ? 'الشبكة متاحة' : 'لا توجد شبكة'),
                    subtitle: const Text(
                      'حالة الشبكة لا تضمن الوصول إلى الإنترنت أو الخادم.',
                    ),
                  ),
                  loading: () => const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    title: Text('جارٍ التحقق من الاتصال'),
                  ),
                  error: (error, stack) => const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.help_outline_rounded),
                    title: Text('حالة الاتصال غير متاحة'),
                  ),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    sync.isSynced
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_upload_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(
                    sync.isSyncing ? 'جارٍ المزامنة...' : 'حالة المزامنة',
                  ),
                  subtitle: Text(
                    sync.isSynced
                        ? 'لا توجد عمليات بانتظار الإرسال'
                        : '${sync.pending} عملية بانتظار الإرسال',
                  ),
                  trailing: sync.isSyncing
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : IconButton(
                          icon: const Icon(Icons.sync_rounded),
                          tooltip: 'مزامنة الآن',
                          onPressed: () => ref
                              .read(syncControllerProvider.notifier)
                              .syncNow(),
                        ),
                ),
                if (sync.lastError != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            sync.lastError!,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const _SettingsCard(
            title: 'حول التطبيق',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.storefront_outlined),
              title: Text('مدير المتجر'),
              subtitle: Text('الإصدار 1.0.0+1'),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  void _setProfileFields(StoreProfile profile) {
    _storeNameController.text = profile.name;
    _phoneController.text = profile.phone;
    _addressController.text = profile.address;
  }

  Future<void> _loadTenantScope() async {
    try {
      final client = ref.read(supabaseClientProvider);
      final scope = await TenantScopeRepository(client: client).currentScope();
      final platformOwner = await client.rpc<bool>('is_platform_owner');
      if (mounted) {
        setState(() {
          _tenantScope = scope;
          _isPlatformOwner = platformOwner;
        });
      }
    } on Object {
      // The selected context remains cached locally when the backend is offline.
    }
  }

  Future<void> _selectTenantScope() async {
    final repository = TenantScopeRepository(
      client: ref.read(supabaseClientProvider),
    );
    try {
      final scopes = await repository.availableScopes();
      if (!mounted) return;
      if (scopes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لا توجد متاجر أو فروع متاحة لهذا الحساب.'),
          ),
        );
        return;
      }
      final selected = await showModalBottomSheet<TenantScope>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('اختر المتجر والفرع')),
              for (final scope in scopes)
                ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: Text(scope.storeName),
                  subtitle: Text('${scope.branchName} • ${scope.role}'),
                  selected:
                      scope.storeId == _tenantScope?.storeId &&
                      scope.branchId == _tenantScope?.branchId,
                  onTap: () => Navigator.of(context).pop(scope),
                ),
            ],
          ),
        ),
      );
      if (selected == null || !mounted) return;
      final active = await repository.select(selected);
      if (!mounted) return;
      ref.read(authStateProvider.notifier).refreshTenantScopeStatus();
      setState(() => _tenantScope = active);
      ref.invalidate(storeProfileProvider);
      ref.invalidate(printSettingsProvider);
      ref.read(syncDataRevisionProvider.notifier).bump();
      await ref.read(syncControllerProvider.notifier).syncNow();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تغيير المتجر أو الفرع: $error')),
      );
    }
  }

  Future<void> _saveProfile() async {
    if (!HiveDataSource.hasActiveTenant) {
      _showSaveMessage('اختر متجرًا وفرعًا قبل حفظ بيانات هوية المتجر.');
      return;
    }
    if (!_profileFormKey.currentState!.validate()) return;
    setState(() => _savingProfile = true);
    final profile = StoreProfile(
      name: _storeNameController.text.trim(),
      phone: _phoneController.text.trim(),
      address: _addressController.text.trim(),
    );
    final saved = await ref.read(storeProfileProvider.notifier).set(profile);
    if (!mounted) return;
    setState(() {
      _savingProfile = false;
      if (saved) {
        _profileDirty = false;
        _setProfileFields(profile);
      }
    });
    _showSaveMessage(
      saved ? 'تم حفظ بيانات المتجر' : 'تعذر حفظ البيانات على هذا الجهاز',
    );
  }

  Future<void> _savePrintSettings(PrintSettings settings) async {
    final saved = await ref
        .read(printSettingsProvider.notifier)
        .setForScope(_printScope, settings);
    if (mounted && !saved) {
      _showSaveMessage('تعذر حفظ إعدادات الطباعة على هذا الجهاز');
    }
  }

  Future<void> _previewPrintSettings(PrintSettings settings) async {
    final callback = widget.onPrintSettingsPreview;
    if (callback != null) {
      await callback(context, _printScope, settings);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) =>
          _PrintSettingsPreviewDialog(scope: _printScope, settings: settings),
    );
  }

  Future<void> _restorePrintSettings() async {
    final isShared = _printScope == PrintSettingsScope.defaults;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('استعادة الإعدادات الافتراضية؟'),
        content: Text(
          isShared
              ? 'سيتم مسح الإعدادات المخصصة لكل أنواع المستندات واستعادة القيم الافتراضية.'
              : 'سيتم حذف التخصيص لهذا النوع، وسيستخدم الإعدادات العامة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('استعادة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final notifier = ref.read(printSettingsProvider.notifier);
    final saved = isShared
        ? await notifier.restoreDefaults()
        : await notifier.clearOverride(_printScope);
    if (mounted) {
      _showSaveMessage(
        saved ? 'تمت استعادة الإعدادات' : 'تعذر حفظ الإعدادات على هذا الجهاز',
      );
    }
  }

  void _showSaveMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PrintSettingsControls extends StatelessWidget {
  const _PrintSettingsControls({
    required this.scope,
    required this.config,
    required this.onScopeChanged,
    required this.onChanged,
    required this.onPreview,
    required this.onRestoreDefaults,
  });

  final PrintSettingsScope scope;
  final PrintSettingsConfig config;
  final ValueChanged<PrintSettingsScope> onScopeChanged;
  final ValueChanged<PrintSettings> onChanged;
  final ValueChanged<PrintSettings> onPreview;
  final VoidCallback onRestoreDefaults;

  @override
  Widget build(BuildContext context) {
    final selected = config.settingsFor(scope);
    final thermal =
        selected.paperSize == PrintPaperSize.thermal80 ||
        selected.paperSize == PrintPaperSize.thermal58;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SettingsNotice(
          icon: Icons.info_outline_rounded,
          text:
              'تُحفظ هذه التفضيلات على الجهاز وتُطبّق على ملفات PDF للتقارير وفواتير البيع والشراء.',
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<PrintSettingsScope>(
          initialValue: scope,
          decoration: const InputDecoration(labelText: 'تخصيص الإعدادات لـ'),
          items: const [
            DropdownMenuItem(
              value: PrintSettingsScope.defaults,
              child: Text('الإعدادات العامة'),
            ),
            DropdownMenuItem(
              value: PrintSettingsScope.reports,
              child: Text('التقارير'),
            ),
            DropdownMenuItem(
              value: PrintSettingsScope.salesInvoices,
              child: Text('فواتير البيع'),
            ),
            DropdownMenuItem(
              value: PrintSettingsScope.purchaseInvoices,
              child: Text('فواتير الشراء'),
            ),
          ],
          onChanged: (value) {
            if (value != null) onScopeChanged(value);
          },
        ),
        if (scope != PrintSettingsScope.defaults) ...[
          const SizedBox(height: 4),
          Text(
            config.overrides.containsKey(scope)
                ? 'توجد قيم خاصة بهذا النوع من المستندات.'
                : 'يرث هذا النوع الإعدادات العامة حتى تغيّر خياراً هنا.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 16),
        Text('الورق والتنسيق', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        _optionDropdown<PrintPaperSize>(
          label: 'حجم الورق',
          value: selected.paperSize,
          options: const {
            PrintPaperSize.a4: 'A4',
            PrintPaperSize.a5: 'A5',
            PrintPaperSize.thermal80: 'حراري 80 مم',
            PrintPaperSize.thermal58: 'حراري 58 مم',
          },
          onChanged: (value) => onChanged(selected.copyWith(paperSize: value)),
        ),
        _optionDropdown<PrintPageOrientation>(
          label: 'اتجاه الصفحة',
          value: selected.orientation,
          enabled: !thermal,
          helperText: thermal ? 'لا ينطبق على الورق الحراري.' : null,
          options: const {
            PrintPageOrientation.portrait: 'عمودي',
            PrintPageOrientation.landscape: 'أفقي',
          },
          onChanged: (value) =>
              onChanged(selected.copyWith(orientation: value)),
        ),
        _optionDropdown<PrintFontSize>(
          label: 'حجم الخط',
          value: selected.fontSize,
          options: const {
            PrintFontSize.small: 'صغير',
            PrintFontSize.medium: 'متوسط',
            PrintFontSize.large: 'كبير',
          },
          onChanged: (value) => onChanged(selected.copyWith(fontSize: value)),
        ),
        _optionDropdown<PrintMarginSize>(
          label: 'الهوامش',
          value: selected.margins,
          options: const {
            PrintMarginSize.narrow: 'ضيقة',
            PrintMarginSize.normal: 'عادية',
            PrintMarginSize.wide: 'واسعة',
          },
          onChanged: (value) => onChanged(selected.copyWith(margins: value)),
        ),
        _optionDropdown<PrintContentDensity>(
          label: 'كثافة المحتوى',
          value: selected.contentDensity,
          options: const {
            PrintContentDensity.compact: 'مضغوط',
            PrintContentDensity.comfortable: 'مريح',
          },
          onChanged: (value) =>
              onChanged(selected.copyWith(contentDensity: value)),
        ),
        const Divider(height: 24),
        Text(
          'المعلومات الظاهرة',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        _toggle(
          title: 'شعار المتجر',
          subtitle: 'غير متاح حتى إضافة شعار إلى ملف المتجر.',
          value: selected.showLogo,
          enabled: false,
          onChanged: (value) => onChanged(selected.copyWith(showLogo: value)),
        ),
        _toggle(
          title: 'اسم المتجر',
          value: selected.showStoreName,
          onChanged: (value) =>
              onChanged(selected.copyWith(showStoreName: value)),
        ),
        _toggle(
          title: 'عنوان المتجر',
          value: selected.showStoreAddress,
          onChanged: (value) =>
              onChanged(selected.copyWith(showStoreAddress: value)),
        ),
        _toggle(
          title: 'هاتف المتجر',
          value: selected.showStorePhone,
          onChanged: (value) =>
              onChanged(selected.copyWith(showStorePhone: value)),
        ),
        _toggle(
          title: 'الملاحظات',
          value: selected.showNotes,
          onChanged: (value) => onChanged(selected.copyWith(showNotes: value)),
        ),
        _toggle(
          title: 'تفاصيل الخصم',
          value: selected.showDiscountDetails,
          onChanged: (value) =>
              onChanged(selected.copyWith(showDiscountDetails: value)),
        ),
        _toggle(
          title: 'بيانات العميل',
          value: selected.showCustomerInformation,
          onChanged: (value) =>
              onChanged(selected.copyWith(showCustomerInformation: value)),
        ),
        _toggle(
          title: 'بيانات المورد',
          value: selected.showSupplierInformation,
          onChanged: (value) =>
              onChanged(selected.copyWith(showSupplierInformation: value)),
        ),
        _toggle(
          title: 'التوقيع',
          subtitle: 'غير مدعوم في قوالب المستندات الحالية.',
          value: selected.showSignature,
          enabled: false,
          onChanged: (value) =>
              onChanged(selected.copyWith(showSignature: value)),
        ),
        const Divider(height: 24),
        Text('إبراز المبالغ', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        _toggle(
          title: 'الإجمالي النهائي',
          value: selected.emphasizeFinalTotal,
          onChanged: (value) =>
              onChanged(selected.copyWith(emphasizeFinalTotal: value)),
        ),
        _toggle(
          title: 'المبلغ المدفوع',
          value: selected.emphasizePaidAmount,
          onChanged: (value) =>
              onChanged(selected.copyWith(emphasizePaidAmount: value)),
        ),
        _toggle(
          title: 'الرصيد المتبقي',
          value: selected.emphasizeRemainingBalance,
          onChanged: (value) =>
              onChanged(selected.copyWith(emphasizeRemainingBalance: value)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: [
            OutlinedButton.icon(
              onPressed: () => onPreview(selected),
              icon: const Icon(Icons.preview_outlined),
              label: const Text('معاينة الإعدادات'),
            ),
            TextButton.icon(
              onPressed: onRestoreDefaults,
              icon: const Icon(Icons.restore_rounded),
              label: const Text('استعادة الافتراضي'),
            ),
          ],
        ),
      ],
    );
  }

  static Widget _optionDropdown<T extends Enum>({
    required String label,
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onChanged,
    bool enabled = true,
    String? helperText,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: DropdownButtonFormField<T>(
      initialValue: value,
      decoration: InputDecoration(labelText: label, helperText: helperText),
      items: [
        for (final entry in options.entries)
          DropdownMenuItem<T>(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) onChanged(value);
            }
          : null,
    ),
  );

  static Widget _toggle({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? subtitle,
    bool enabled = true,
  }) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: value,
    onChanged: enabled ? onChanged : null,
  );
}

class _PrintSettingsPreviewDialog extends StatelessWidget {
  const _PrintSettingsPreviewDialog({
    required this.scope,
    required this.settings,
  });

  final PrintSettingsScope scope;
  final PrintSettings settings;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[
      'النطاق: ${_scopeLabel(scope)}',
      'الورق: ${_paperLabel(settings.paperSize)}',
      'الاتجاه: ${settings.orientation == PrintPageOrientation.portrait ? 'عمودي' : 'أفقي'}',
      'الخط: ${_fontLabel(settings.fontSize)}',
      'الهوامش: ${_marginLabel(settings.margins)}',
      'كثافة المحتوى: ${settings.contentDensity == PrintContentDensity.compact ? 'مضغوط' : 'مريح'}',
      'إظهار الملاحظات: ${settings.showNotes ? 'نعم' : 'لا'}',
      'إظهار تفاصيل الخصم: ${settings.showDiscountDetails ? 'نعم' : 'لا'}',
      'إبراز الإجمالي: ${settings.emphasizeFinalTotal ? 'نعم' : 'لا'}',
      'إبراز المدفوع: ${settings.emphasizePaidAmount ? 'نعم' : 'لا'}',
      'إبراز المتبقي: ${settings.emphasizeRemainingBalance ? 'نعم' : 'لا'}',
    ];
    return AlertDialog(
      title: const Text('معاينة إعدادات الطباعة'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(line),
              ),
            const SizedBox(height: 12),
            const _SettingsNotice(
              icon: Icons.info_outline_rounded,
              text:
                  'هذه معاينة لملخص الخيارات. ملفات PDF للتقارير والفواتير تستخدم هذه التفضيلات عند إنشائها.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }

  static String _scopeLabel(PrintSettingsScope scope) => switch (scope) {
    PrintSettingsScope.defaults => 'الإعدادات العامة',
    PrintSettingsScope.reports => 'التقارير',
    PrintSettingsScope.salesInvoices => 'فواتير البيع',
    PrintSettingsScope.purchaseInvoices => 'فواتير الشراء',
  };

  static String _paperLabel(PrintPaperSize size) => switch (size) {
    PrintPaperSize.a4 => 'A4',
    PrintPaperSize.a5 => 'A5',
    PrintPaperSize.thermal80 => 'حراري 80 مم',
    PrintPaperSize.thermal58 => 'حراري 58 مم',
  };

  static String _fontLabel(PrintFontSize size) => switch (size) {
    PrintFontSize.small => 'صغير',
    PrintFontSize.medium => 'متوسط',
    PrintFontSize.large => 'كبير',
  };

  static String _marginLabel(PrintMarginSize size) => switch (size) {
    PrintMarginSize.narrow => 'ضيقة',
    PrintMarginSize.normal => 'عادية',
    PrintMarginSize.wide => 'واسعة',
  };
}

class _SettingsNotice extends StatelessWidget {
  const _SettingsNotice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.onSecondaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}
