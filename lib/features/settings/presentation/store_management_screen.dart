import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tenant/tenant_scope.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json_parsing.dart';
import '../../../features/auth/application/auth_providers.dart';

/// Online store staff, branch, and audit management. Database permissions are
/// checked by each RPC; the capability flags here only shape the interface.
class StoreManagementScreen extends ConsumerStatefulWidget {
  const StoreManagementScreen({super.key});

  @override
  ConsumerState<StoreManagementScreen> createState() =>
      _StoreManagementScreenState();
}

class _StoreManagementScreenState extends ConsumerState<StoreManagementScreen> {
  static const Map<String, String> _roleNames = <String, String>{
    'owner': 'مالك المتجر',
    'admin': 'مدير',
    'manager': 'مشرف',
    'cashier': 'أمين صندوق',
    'accountant': 'محاسب',
    'inventory_manager': 'مسؤول المخزون',
    'viewer': 'قارئ فقط',
  };

  TenantScope? _scope;
  List<Map<String, dynamic>> _branches = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _members = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _invitations = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _permissions = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _audit = <Map<String, dynamic>>[];
  Map<String, Map<String, bool>> _overrides = <String, Map<String, bool>>{};
  bool _canReadStaff = false;
  bool _canManageStaff = false;
  bool _canManageBranches = false;
  bool _canReadAudit = false;
  bool _loading = true;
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
      final scope = await TenantScopeRepository(client: _client).currentScope();
      if (scope == null) throw StateError('اختر متجرًا وفرعًا أولًا.');
      final storeId = scope.storeId;
      final client = _client;
      final results = await Future.wait<bool>(<Future<bool>>[
        client.rpc<bool>(
          'has_store_permission',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_permission': 'staff.read',
          },
        ),
        client.rpc<bool>(
          'has_store_permission',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_permission': 'staff.manage',
          },
        ),
        client.rpc<bool>(
          'has_store_permission',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_permission': 'branches.manage',
          },
        ),
        client.rpc<bool>(
          'has_store_permission',
          params: <String, dynamic>{
            'p_store_id': storeId,
            'p_permission': 'audit.read',
          },
        ),
      ]);
      final canReadStaff = results[0];
      final canManageStaff = results[1];
      final canManageBranches = results[2];
      final canReadAudit = results[3];
      final branchResponse = await client
          .from('store_branches')
          .select('id,name,is_active')
          .eq('store_id', storeId)
          .order('created_at');
      final memberResponse = canReadStaff
          ? await client.rpc<List<dynamic>>(
              'staff_list_members',
              params: <String, dynamic>{'p_store_id': storeId},
            )
          : <dynamic>[];
      final invitationResponse = canReadStaff
          ? await client
                .from('store_invitations')
                .select('id,email,role,expires_at,used_at')
                .eq('store_id', storeId)
                .order('created_at', ascending: false)
                .limit(30)
          : <dynamic>[];
      final permissionResponse = canReadStaff
          ? await client
                .from('permission_catalog')
                .select('permission_key,domain,action,description')
                .order('domain')
          : <dynamic>[];
      final overrideResponse = canReadStaff
          ? await client
                .from('member_permission_overrides')
                .select('user_id,permission_key,allowed')
                .eq('store_id', storeId)
          : <dynamic>[];
      final auditResponse = canReadAudit
          ? await client
                .from('store_audit_log')
                .select('action,entity_type,entity_id,created_at')
                .eq('store_id', storeId)
                .order('created_at', ascending: false)
                .limit(30)
          : <dynamic>[];
      final branches = asJsonMapList(branchResponse, context: 'store_branches');
      final memberRowsFromServer = canReadStaff
          ? asJsonMapList(memberResponse, context: 'staff_list_members')
          : <Map<String, dynamic>>[];
      final invitations = canReadStaff
          ? asJsonMapList(invitationResponse, context: 'store_invitations')
          : <Map<String, dynamic>>[];
      final permissions = canReadStaff
          ? asJsonMapList(permissionResponse, context: 'permission_catalog')
          : <Map<String, dynamic>>[];
      final overrideRows = canReadStaff
          ? asJsonMapList(
              overrideResponse,
              context: 'member_permission_overrides',
            )
          : <Map<String, dynamic>>[];
      final audit = canReadAudit
          ? asJsonMapList(auditResponse, context: 'store_audit_log')
          : <Map<String, dynamic>>[];
      final overrides = <String, Map<String, bool>>{};
      for (final row in overrideRows) {
        overrides.putIfAbsent(
          row['user_id'].toString(),
          () => <String, bool>{},
        )[row['permission_key'].toString()] = row['allowed'] == true;
      }
      final memberRows = <Map<String, dynamic>>[];
      for (final row in memberRowsFromServer) {
        memberRows.add(<String, dynamic>{
          ...row,
          'branch_ids': asJsonStringList(
            row['branch_ids'],
            context: 'staff_list_members.branch_ids',
          ),
        });
      }
      if (!mounted) return;
      setState(() {
        _scope = scope;
        _branches = branches;
        _members = memberRows;
        _invitations = invitations;
        _permissions = permissions;
        _audit = audit;
        _overrides = overrides;
        _canReadStaff = canReadStaff;
        _canManageStaff = canManageStaff;
        _canManageBranches = canManageBranches;
        _canReadAudit = canReadAudit;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة المتجر'),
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
          : _error != null
          ? _ErrorPanel(message: _error!, onRetry: _load)
          : ListView(
              padding: const EdgeInsets.all(AppTheme.screenPadding),
              children: <Widget>[
                ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: Text(_scope?.storeName ?? 'المتجر'),
                  subtitle: Text(
                    '${_scope?.branchName ?? ''} • ${_roleNames[_scope?.role] ?? _scope?.role ?? ''}',
                  ),
                ),
                const SizedBox(height: 12),
                _section(
                  title: 'الفروع',
                  icon: Icons.account_tree_outlined,
                  action: _canManageBranches
                      ? IconButton(
                          tooltip: 'إضافة فرع',
                          onPressed: _createBranch,
                          icon: const Icon(Icons.add),
                        )
                      : null,
                  children: <Widget>[
                    if (_branches.isEmpty)
                      const ListTile(
                        title: Text('لا توجد فروع متاحة لهذا الحساب.'),
                      ),
                    for (final branch in _branches)
                      ListTile(
                        leading: Icon(
                          branch['is_active'] == true
                              ? Icons.store_mall_directory_outlined
                              : Icons.archive_outlined,
                        ),
                        title: Text(branch['name']?.toString() ?? ''),
                        subtitle: Text(
                          branch['is_active'] == true ? 'نشط' : 'مؤرشف',
                        ),
                        trailing:
                            _canManageBranches && branch['is_active'] == true
                            ? IconButton(
                                tooltip: 'أرشفة الفرع',
                                onPressed: () => _archiveBranch(branch),
                                icon: const Icon(Icons.archive_outlined),
                              )
                            : null,
                      ),
                  ],
                ),
                if (_canReadStaff) ...<Widget>[
                  const SizedBox(height: 12),
                  _section(
                    title: 'الموظفون',
                    icon: Icons.people_outline,
                    action: _canManageStaff
                        ? IconButton(
                            tooltip: 'دعوة موظف',
                            onPressed: _createInvitation,
                            icon: const Icon(Icons.person_add_alt_1),
                          )
                        : null,
                    children: <Widget>[
                      for (final member in _members) _memberTile(member),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _section(
                    title: 'الدعوات',
                    icon: Icons.mark_email_unread_outlined,
                    children: <Widget>[
                      if (_invitations.isEmpty)
                        const ListTile(title: Text('لا توجد دعوات سابقة.')),
                      for (final invitation in _invitations)
                        ListTile(
                          leading: const Icon(Icons.mail_outline),
                          title: Text(invitation['email']?.toString() ?? ''),
                          subtitle: Text(
                            '${_roleNames[invitation['role']] ?? invitation['role']} • ${_invitationStatus(invitation)}',
                          ),
                        ),
                    ],
                  ),
                ] else
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.lock_outline),
                      title: Text('لا تملك صلاحية عرض الموظفين.'),
                    ),
                  ),
                if (_canReadAudit) ...<Widget>[
                  const SizedBox(height: 12),
                  _section(
                    title: 'سجل تدقيق المتجر',
                    icon: Icons.history,
                    children: <Widget>[
                      if (_audit.isEmpty)
                        const ListTile(title: Text('لا توجد أحداث مسجلة بعد.')),
                      for (final entry in _audit)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: Text(entry['action']?.toString() ?? ''),
                          subtitle: Text(
                            '${entry['entity_type']} ${entry['entity_id'] ?? ''}',
                          ),
                          trailing: Text(_date(entry['created_at'])),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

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

  Widget _memberTile(Map<String, dynamic> member) {
    final userId = member['user_id'].toString();
    final role = member['role']?.toString() ?? 'viewer';
    final branchIds = asJsonStringList(
      member['branch_ids'],
      context: 'staff_list_members.branch_ids',
    );
    final isAllBranches = member['all_branches'] == true;
    final branches = isAllBranches
        ? 'كل الفروع'
        : _branches
              .where((Map<String, dynamic> b) => branchIds.contains(b['id']))
              .map((Map<String, dynamic> b) => b['name'].toString())
              .join('، ');
    return ListTile(
      leading: CircleAvatar(child: Text(role == 'owner' ? 'م' : 'ع')),
      title: Text(member['email']?.toString() ?? userId),
      subtitle: Text(
        '${_roleNames[role] ?? role} • ${member['status']} • ${branches.isEmpty ? 'دون فروع' : branches}',
      ),
      trailing: _canManageStaff && role != 'owner'
          ? PopupMenuButton<String>(
              onSelected: (String action) => _memberAction(action, member),
              itemBuilder: (BuildContext context) =>
                  const <PopupMenuEntry<String>>[
                    PopupMenuItem(value: 'role', child: Text('تغيير الدور')),
                    PopupMenuItem(
                      value: 'branches',
                      child: Text('نطاق الفروع'),
                    ),
                    PopupMenuItem(
                      value: 'permissions',
                      child: Text('الصلاحيات التفصيلية'),
                    ),
                    PopupMenuItem(
                      value: 'revoke',
                      child: Text('إلغاء العضوية'),
                    ),
                  ],
            )
          : null,
    );
  }

  Future<void> _createBranch() async {
    final name = await _textDialog(
      title: 'إضافة فرع',
      label: 'اسم الفرع',
      submitLabel: 'إضافة',
    );
    if (name == null || name.trim().isEmpty) return;
    await _runRpc('create_store_branch', <String, dynamic>{
      'p_store_id': _scope!.storeId,
      'p_name': name.trim(),
    });
  }

  Future<void> _archiveBranch(Map<String, dynamic> branch) async {
    final confirmed = await _confirm(
      'أرشفة الفرع',
      'سيُمنع استخدام هذا الفرع في العمليات الجديدة. تبقى سجلاته التاريخية محفوظة.',
    );
    if (!confirmed) return;
    await _runRpc('archive_store_branch', <String, dynamic>{
      'p_store_id': _scope!.storeId,
      'p_branch_id': branch['id'],
    });
  }

  Future<void> _createInvitation() async {
    final draft = await showDialog<_InvitationDraft>(
      context: context,
      builder: (BuildContext context) => _InvitationDialog(
        branches: _branches
            .where((Map<String, dynamic> row) => row['is_active'] == true)
            .toList(),
        roles: _roleNames.keys.where((String role) => role != 'owner').toList(),
        roleNames: _roleNames,
      ),
    );
    if (draft == null) return;
    try {
      final token = await _client.rpc<String>(
        'create_store_invitation',
        params: <String, dynamic>{
          'p_store_id': _scope!.storeId,
          'p_email': draft.email,
          'p_role': draft.role,
          'p_branch_ids': draft.branchIds,
          'p_all_branches': draft.allBranches,
        },
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('رمز الدعوة جاهز'),
          content: SelectableText(
            'أرسل هذا الرمز للموظف عبر قناة موثوقة. يظهر الرمز مرة واحدة، وصلاحيته سبعة أيام.\n\n$token',
          ),
          actions: <Widget>[
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: token));
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(Icons.copy),
              label: const Text('نسخ الرمز'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      await _load();
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<void> _memberAction(String action, Map<String, dynamic> member) async {
    switch (action) {
      case 'role':
        await _changeRole(member);
      case 'branches':
        await _changeBranchScope(member);
      case 'permissions':
        await _editOverrides(member);
      case 'revoke':
        await _revoke(member);
    }
  }

  Future<void> _changeRole(Map<String, dynamic> member) async {
    if (member['status'] != 'active') return;
    final userId = member['user_id'].toString();
    final current = member['role'].toString();
    final role = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => _RoleDialog(
        initialRole: current,
        roles: _roleNames.keys.where((String role) => role != 'owner').toList(),
        roleNames: _roleNames,
      ),
    );
    if (role == null || role == current) return;
    await _runRpc('set_store_member_role', <String, dynamic>{
      'p_store_id': _scope!.storeId,
      'p_user_id': userId,
      'p_role': role,
    });
  }

  Future<void> _changeBranchScope(Map<String, dynamic> member) async {
    if (member['status'] != 'active') return;
    final userId = member['user_id'].toString();
    final initialBranchIds = asJsonStringList(
      member['branch_ids'],
      context: 'staff_list_members.branch_ids',
    );
    final result = await showDialog<_BranchScopeDraft>(
      context: context,
      builder: (BuildContext context) => _BranchScopeDialog(
        branches: _branches
            .where((Map<String, dynamic> row) => row['is_active'] == true)
            .toList(),
        initialAllBranches: member['all_branches'] == true,
        initialBranchIds: initialBranchIds,
      ),
    );
    if (result == null) return;
    await _runRpc('set_member_branches', <String, dynamic>{
      'p_store_id': _scope!.storeId,
      'p_user_id': userId,
      'p_branch_ids': result.branchIds,
      'p_all_branches': result.allBranches,
    });
  }

  Future<void> _editOverrides(Map<String, dynamic> member) async {
    if (member['status'] != 'active') return;
    final userId = member['user_id'].toString();
    final before = _overrides[userId] ?? <String, bool>{};
    final after = await showDialog<Map<String, bool?>>(
      context: context,
      builder: (BuildContext context) =>
          _PermissionDialog(permissions: _permissions, initialValues: before),
    );
    if (after == null) return;
    try {
      for (final entry in after.entries) {
        if (entry.value == null && !before.containsKey(entry.key)) continue;
        if (before.containsKey(entry.key) && entry.value == before[entry.key]) {
          continue;
        }
        if (entry.value == null) {
          await _client.rpc<void>(
            'clear_member_permission_override',
            params: <String, dynamic>{
              'p_store_id': _scope!.storeId,
              'p_user_id': userId,
              'p_permission_key': entry.key,
            },
          );
        } else {
          await _client.rpc<void>(
            'set_member_permission_override',
            params: <String, dynamic>{
              'p_store_id': _scope!.storeId,
              'p_user_id': userId,
              'p_permission_key': entry.key,
              'p_allowed': entry.value,
            },
          );
        }
      }
      await _load();
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<void> _revoke(Map<String, dynamic> member) async {
    final confirmed = await _confirm(
      'إلغاء عضوية الموظف',
      'سيفقد هذا الحساب الوصول إلى المتجر. لا تُحذف سجلاته السابقة.',
    );
    if (!confirmed) return;
    await _runRpc('revoke_store_member', <String, dynamic>{
      'p_store_id': _scope!.storeId,
      'p_user_id': member['user_id'],
    });
  }

  Future<void> _runRpc(String name, Map<String, dynamic> params) async {
    try {
      await _client.rpc<void>(name, params: params);
      await _load();
    } on Object catch (error) {
      _showError(error);
    }
  }

  Future<String?> _textDialog({
    required String title,
    required String label,
    required String submitLabel,
  }) async => showDialog<String>(
    context: context,
    builder: (BuildContext context) =>
        _TextEntryDialog(title: title, label: label, submitLabel: submitLabel),
  );

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text(title),
          content: Text(message),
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
      ) ??
      false;

  String _invitationStatus(Map<String, dynamic> invitation) {
    if (invitation['used_at'] != null) return 'مستخدمة';
    final expiry = DateTime.tryParse(
      invitation['expires_at']?.toString() ?? '',
    );
    if (expiry != null && expiry.isBefore(DateTime.now())) return 'منتهية';
    return 'بانتظار القبول';
  }

  String _date(Object? raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    if (date == null) return '';
    final local = date.toLocal();
    return '${local.year}/${local.month}/${local.day}';
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('تعذر تنفيذ العملية: $error')));
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.cloud_off_outlined, size: 40),
          const SizedBox(height: 12),
          const Text('تعذّر تحميل الإدارة. يلزم الاتصال بالخادم.'),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('إعادة المحاولة'),
          ),
        ],
      ),
    ),
  );
}

class _InvitationDraft {
  const _InvitationDraft({
    required this.email,
    required this.role,
    required this.allBranches,
    required this.branchIds,
  });

  final String email;
  final String role;
  final bool allBranches;
  final List<String> branchIds;
}

class _InvitationDialog extends StatefulWidget {
  const _InvitationDialog({
    required this.branches,
    required this.roles,
    required this.roleNames,
  });

  final List<Map<String, dynamic>> branches;
  final List<String> roles;
  final Map<String, String> roleNames;

  @override
  State<_InvitationDialog> createState() => _InvitationDialogState();
}

class _InvitationDialogState extends State<_InvitationDialog> {
  final _email = TextEditingController();
  late String _role = widget.roles.contains('cashier')
      ? 'cashier'
      : widget.roles.first;
  late final Set<String> _branchIds = <String>{
    if (widget.branches.isNotEmpty) widget.branches.first['id'].toString(),
  };
  bool _allBranches = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('دعوة موظف'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: _email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'الدور'),
              items: <DropdownMenuItem<String>>[
                for (final role in widget.roles)
                  DropdownMenuItem(
                    value: role,
                    child: Text(widget.roleNames[role]!),
                  ),
              ],
              onChanged: (String? value) {
                if (value != null) setState(() => _role = value);
              },
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _allBranches,
              title: const Text('السماح بكل الفروع'),
              onChanged: (bool? value) =>
                  setState(() => _allBranches = value == true),
            ),
            if (!_allBranches)
              for (final branch in widget.branches)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _branchIds.contains(branch['id'].toString()),
                  title: Text(branch['name'].toString()),
                  onChanged: (bool? value) => setState(() {
                    final id = branch['id'].toString();
                    if (value == true) {
                      _branchIds.add(id);
                    } else {
                      _branchIds.remove(id);
                    }
                  }),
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
          final email = _email.text.trim().toLowerCase();
          if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
            setState(() => _error = 'أدخل بريدًا إلكترونيًا صحيحًا.');
            return;
          }
          if (!_allBranches && _branchIds.isEmpty) {
            setState(() => _error = 'اختر فرعًا واحدًا على الأقل.');
            return;
          }
          Navigator.of(context).pop(
            _InvitationDraft(
              email: email,
              role: _role,
              allBranches: _allBranches,
              branchIds: _branchIds.toList(),
            ),
          );
        },
        child: const Text('إنشاء الدعوة'),
      ),
    ],
  );
}

class _RoleDialog extends StatefulWidget {
  const _RoleDialog({
    required this.initialRole,
    required this.roles,
    required this.roleNames,
  });

  final String initialRole;
  final List<String> roles;
  final Map<String, String> roleNames;

  @override
  State<_RoleDialog> createState() => _RoleDialogState();
}

class _RoleDialogState extends State<_RoleDialog> {
  late String _role = widget.initialRole;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تغيير دور الموظف'),
    content: DropdownButtonFormField<String>(
      initialValue: _role,
      items: <DropdownMenuItem<String>>[
        for (final role in widget.roles)
          DropdownMenuItem(value: role, child: Text(widget.roleNames[role]!)),
      ],
      onChanged: (String? value) {
        if (value != null) setState(() => _role = value);
      },
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_role),
        child: const Text('حفظ'),
      ),
    ],
  );
}

class _BranchScopeDraft {
  const _BranchScopeDraft({required this.allBranches, required this.branchIds});

  final bool allBranches;
  final List<String> branchIds;
}

class _BranchScopeDialog extends StatefulWidget {
  const _BranchScopeDialog({
    required this.branches,
    required this.initialAllBranches,
    required this.initialBranchIds,
  });

  final List<Map<String, dynamic>> branches;
  final bool initialAllBranches;
  final List<String> initialBranchIds;

  @override
  State<_BranchScopeDialog> createState() => _BranchScopeDialogState();
}

class _BranchScopeDialogState extends State<_BranchScopeDialog> {
  late bool _all = widget.initialAllBranches;
  late final Set<String> _ids = widget.initialBranchIds.toSet();
  String? _error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('نطاق الفروع'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CheckboxListTile(
              value: _all,
              title: const Text('كل الفروع'),
              onChanged: (bool? value) => setState(() => _all = value == true),
            ),
            if (!_all)
              for (final branch in widget.branches)
                CheckboxListTile(
                  value: _ids.contains(branch['id'].toString()),
                  title: Text(branch['name'].toString()),
                  onChanged: (bool? value) => setState(() {
                    final id = branch['id'].toString();
                    if (value == true) {
                      _ids.add(id);
                    } else {
                      _ids.remove(id);
                    }
                  }),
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
          if (!_all && _ids.isEmpty) {
            setState(() => _error = 'اختر فرعًا واحدًا على الأقل.');
            return;
          }
          Navigator.of(
            context,
          ).pop(_BranchScopeDraft(allBranches: _all, branchIds: _ids.toList()));
        },
        child: const Text('حفظ'),
      ),
    ],
  );
}

class _PermissionDialog extends StatefulWidget {
  const _PermissionDialog({
    required this.permissions,
    required this.initialValues,
  });

  final List<Map<String, dynamic>> permissions;
  final Map<String, bool> initialValues;

  @override
  State<_PermissionDialog> createState() => _PermissionDialogState();
}

class _PermissionDialogState extends State<_PermissionDialog> {
  late final Map<String, int> _choices = <String, int>{
    for (final row in widget.permissions)
      row['permission_key']
          .toString(): !widget.initialValues.containsKey(row['permission_key'])
          ? 0
          : widget.initialValues[row['permission_key']] == true
          ? 1
          : 2,
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تجاوزات الصلاحيات'),
    content: SizedBox(
      width: 520,
      height: 480,
      child: ListView(
        children: <Widget>[
          const Text('اختر وراثة الدور أو السماح أو المنع لكل صلاحية.'),
          for (final row in widget.permissions)
            ListTile(
              dense: true,
              title: Text(
                row['description']?.toString() ??
                    row['permission_key'].toString(),
              ),
              subtitle: Text(row['permission_key'].toString()),
              trailing: DropdownButton<int>(
                value: _choices[row['permission_key'].toString()],
                items: const <DropdownMenuItem<int>>[
                  DropdownMenuItem(value: 0, child: Text('وراثة')),
                  DropdownMenuItem(value: 1, child: Text('سماح')),
                  DropdownMenuItem(value: 2, child: Text('منع')),
                ],
                onChanged: (int? value) => setState(
                  () => _choices[row['permission_key'].toString()] = value ?? 0,
                ),
              ),
            ),
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(<String, bool?>{
          for (final entry in _choices.entries)
            entry.key: entry.value == 0 ? null : entry.value == 1,
        }),
        child: const Text('حفظ'),
      ),
    ],
  );
}

class _TextEntryDialog extends StatefulWidget {
  const _TextEntryDialog({
    required this.title,
    required this.label,
    required this.submitLabel,
  });

  final String title;
  final String label;
  final String submitLabel;

  @override
  State<_TextEntryDialog> createState() => _TextEntryDialogState();
}

class _TextEntryDialogState extends State<_TextEntryDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 120,
      decoration: InputDecoration(labelText: widget.label),
      onSubmitted: (String value) => Navigator.of(context).pop(value),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: Text(widget.submitLabel),
      ),
    ],
  );
}
