import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json_parsing.dart';
import '../../auth/application/auth_providers.dart';

/// Platform owner controls contain no direct store business-data views.
class PlatformManagementScreen extends ConsumerStatefulWidget {
  const PlatformManagementScreen({super.key});

  @override
  ConsumerState<PlatformManagementScreen> createState() =>
      _PlatformManagementScreenState();
}

class _PlatformManagementScreenState
    extends ConsumerState<PlatformManagementScreen> {
  List<Map<String, dynamic>> _stores = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _settings = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _audit = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _isOwner = false;
  String? _error;

  dynamic get _client => ref.read(supabaseClientProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = _client;
      final isOwner = await client.rpc<bool>('is_platform_owner');
      if (!isOwner) {
        if (!mounted) return;
        setState(() {
          _isOwner = false;
          _loading = false;
        });
        return;
      }
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        client.rpc<List<dynamic>>('platform_list_stores'),
        client.rpc<List<dynamic>>('platform_get_settings'),
        client
            .from('platform_audit_log')
            .select('action,store_id,details,created_at')
            .order('created_at', ascending: false)
            .limit(50),
      ]);
      if (!mounted) return;
      setState(() {
        _isOwner = true;
        _stores = _rows(results[0], context: 'platform_list_stores');
        _settings = _rows(results[1], context: 'platform_get_settings');
        _audit = _rows(results[2], context: 'platform_audit_log');
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  List<Map<String, dynamic>> _rows(Object? value, {required String context}) =>
      asJsonMapList(value, context: context);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('إدارة المنصة'),
      actions: <Widget>[
        IconButton(
          onPressed: _loading ? null : _load,
          tooltip: 'تحديث',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : !_isOwner
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('هذه الصفحة متاحة لحسابات مالك المنصة المعيّنة فقط.'),
            ),
          )
        : _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Text('تعذر تحميل بيانات المنصة.'),
                  Text(_error!, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: _load,
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          )
        : ListView(
            padding: const EdgeInsets.all(AppTheme.screenPadding),
            children: <Widget>[
              const Card(
                child: ListTile(
                  leading: Icon(Icons.shield_outlined),
                  title: Text('صلاحيات المنصة منفصلة عن عضويات المتاجر.'),
                  subtitle: Text(
                    'هذه الواجهة لا تمنح مالك المنصة وصولًا لبيانات المبيعات أو المخزون.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _section(
                title: 'المتاجر',
                icon: Icons.store_mall_directory_outlined,
                children: <Widget>[
                  if (_stores.isEmpty)
                    const ListTile(title: Text('لا توجد متاجر مسجلة.')),
                  for (final store in _stores) _storeTile(store),
                ],
              ),
              const SizedBox(height: 12),
              _section(
                title: 'إعدادات عامة',
                icon: Icons.tune,
                action: IconButton(
                  tooltip: 'إضافة إعداد',
                  onPressed: _setSetting,
                  icon: const Icon(Icons.add),
                ),
                children: <Widget>[
                  if (_settings.isEmpty)
                    const ListTile(title: Text('لا توجد إعدادات عامة محفوظة.')),
                  for (final setting in _settings)
                    ListTile(
                      title: Text(setting['setting_key']?.toString() ?? ''),
                      subtitle: Text(_jsonPreview(setting['setting_value'])),
                      trailing: Text(_date(setting['updated_at'])),
                      onTap: () => _editSetting(setting),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              _section(
                title: 'سجل عمليات المنصة',
                icon: Icons.history,
                children: <Widget>[
                  if (_audit.isEmpty)
                    const ListTile(title: Text('لا توجد أحداث مسجلة بعد.')),
                  for (final entry in _audit)
                    ListTile(
                      dense: true,
                      title: Text(entry['action']?.toString() ?? ''),
                      subtitle: Text('متجر: ${entry['store_id'] ?? '—'}'),
                      trailing: Text(_date(entry['created_at'])),
                    ),
                ],
              ),
            ],
          ),
  );

  Widget _section({
    required String title,
    required IconData icon,
    required List<Widget> children,
    Widget? action,
  }) => Card(
    child: Column(
      children: <Widget>[
        ListTile(leading: Icon(icon), title: Text(title), trailing: action),
        const Divider(height: 1),
        ...children,
      ],
    ),
  );

  Widget _storeTile(Map<String, dynamic> store) {
    final status = store['status']?.toString() ?? 'active';
    final actions = status == 'active'
        ? const <String>['suspended', 'closed']
        : const <String>['active', 'closed'];
    return ListTile(
      leading: const Icon(Icons.storefront_outlined),
      title: Text(store['store_name']?.toString() ?? ''),
      subtitle: Text(
        'المالك: ${store['owner_email'] ?? '—'} • الحالة: ${_statusName(status)}',
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'تغيير حالة المتجر',
        onSelected: (String next) => _setStoreStatus(store, next),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
          for (final value in actions)
            PopupMenuItem<String>(
              value: value,
              child: Text(_statusName(value)),
            ),
        ],
      ),
    );
  }

  Future<void> _setStoreStatus(
    Map<String, dynamic> store,
    String status,
  ) async {
    if (status != 'active') {
      final approved = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text('تغيير الحالة إلى ${_statusName(status)}'),
          content: const Text(
            'سيؤدي ذلك إلى منع أعضاء المتجر من استخدام عملياته حتى إعادة تفعيله.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      if (approved != true) return;
    }
    await _run(() async {
      await _client.rpc<void>(
        'platform_set_store_status',
        params: <String, dynamic>{
          'p_store_id': store['store_id'],
          'p_status': status,
        },
      );
    });
  }

  Future<void> _setSetting([Map<String, dynamic>? current]) async {
    final draft = await showDialog<_PlatformSettingDraft>(
      context: context,
      builder: (BuildContext context) =>
          _PlatformSettingDialog(current: current),
    );
    if (draft == null) return;
    await _run(() async {
      await _client.rpc<void>(
        'platform_set_setting',
        params: <String, dynamic>{
          'p_key': draft.key,
          'p_value': jsonDecode(draft.value),
        },
      );
    });
  }

  Future<void> _editSetting(Map<String, dynamic> setting) =>
      _setSetting(setting);

  Future<void> _run(Future<void> Function() operation) async {
    try {
      await operation();
      await _load();
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('تعذر تنفيذ العملية: $error')));
    }
  }

  String _statusName(String status) => switch (status) {
    'active' => 'نشط',
    'suspended' => 'موقوف',
    'closed' => 'مغلق',
    _ => status,
  };

  String _date(Object? raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    if (date == null) return '';
    final local = date.toLocal();
    return '${local.year}/${local.month}/${local.day}';
  }

  String _jsonPreview(Object? value) {
    final encoded = jsonEncode(value);
    return encoded.length > 100 ? '${encoded.substring(0, 100)}…' : encoded;
  }
}

class _PlatformSettingDraft {
  const _PlatformSettingDraft({required this.key, required this.value});

  final String key;
  final String value;
}

class _PlatformSettingDialog extends StatefulWidget {
  const _PlatformSettingDialog({this.current});

  final Map<String, dynamic>? current;

  @override
  State<_PlatformSettingDialog> createState() => _PlatformSettingDialogState();
}

class _PlatformSettingDialogState extends State<_PlatformSettingDialog> {
  late final _key = TextEditingController(
    text: widget.current?['setting_key']?.toString() ?? '',
  );
  late final _value = TextEditingController(
    text: widget.current == null
        ? '""'
        : const JsonEncoder.withIndent(
            '  ',
          ).convert(widget.current!['setting_value']),
  );
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.current == null ? 'إضافة إعداد عام' : 'تعديل الإعداد'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: _key,
              enabled: widget.current == null,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'مفتاح الإعداد'),
            ),
            TextField(
              controller: _value,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(labelText: 'القيمة بصيغة JSON'),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () {
          final key = _key.text.trim();
          if (key.isEmpty || key.length > 120) {
            setState(() => _error = 'أدخل مفتاحًا من 1 إلى 120 حرفًا.');
            return;
          }
          try {
            jsonDecode(_value.text);
          } on FormatException {
            setState(() => _error = 'القيمة ليست JSON صالحًا.');
            return;
          }
          Navigator.of(
            context,
          ).pop(_PlatformSettingDraft(key: key, value: _value.text));
        },
        child: const Text('حفظ'),
      ),
    ],
  );
}
