import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final foundation = File(
    'supabase/migrations/20261012000100_multi_tenant_foundation.sql',
  ).readAsStringSync();
  final rpcs = File(
    'supabase/migrations/20261012000200_tenant_rpcs.sql',
  ).readAsStringSync();
  final sqlIsolationTests = File(
    'supabase/tests/tenant_isolation.test.sql',
  ).readAsStringSync();
  final management = File(
    'supabase/migrations/20261012000300_store_management.sql',
  ).readAsStringSync();
  final invitationRepair = File(
    'supabase/migrations/20261012000400_invitation_reactivation.sql',
  ).readAsStringSync();
  final managementHelpers = File(
    'supabase/migrations/20261012000500_management_helpers.sql',
  ).readAsStringSync();
  final staffDirectory = File(
    'supabase/migrations/20261012000600_staff_directory.sql',
  ).readAsStringSync();
  final managerDelegation = File(
    'supabase/migrations/20261012000700_manager_delegation.sql',
  ).readAsStringSync();
  final delegatedBoundaries = File(
    'supabase/migrations/20261012000800_delegated_member_boundaries.sql',
  ).readAsStringSync();
  final cashLedger = File(
    'supabase/migrations/20261012000900_cash_ledger.sql',
  ).readAsStringSync();
  final saleReturns = File(
    'supabase/migrations/20261012001000_sales_returns.sql',
  ).readAsStringSync();
  final paymentIntegrity = File(
    'supabase/migrations/20261012001100_payment_branch_integrity.sql',
  ).readAsStringSync();
  final purchaseReturns = File(
    'supabase/migrations/20261013000000_purchase_returns.sql',
  ).readAsStringSync();
  final reviewFixes = File(
    'supabase/migrations/20261013000100_review_fixes.sql',
  ).readAsStringSync();
  final baseline = File(
    'supabase/migrations/20261012000000_legacy_single_store_baseline.sql',
  ).readAsStringSync();
  final authService = File(
    'lib/features/auth/application/auth_service.dart',
  ).readAsStringSync();
  final signupProvisioningSql = File(
    'supabase/tests/auth_signup_provisioning.test.sql',
  );

  String functionDefinition(String source, String name) {
    final start = source.indexOf('create or replace function public.$name');
    expect(start, isNonNegative, reason: '$name must be defined');
    final end = source.indexOf(r'$function$;', start);
    expect(end, isNonNegative, reason: '$name must have a closed body');
    return source.substring(start, end);
  }

  test(
    'deployment source is ordered migrations, not the retired schema file',
    () {
      expect(
        File(
          'supabase/migrations/20261012000000_legacy_single_store_baseline.sql',
        ).existsSync(),
        isTrue,
      );
      expect(foundation, contains('store_id uuid not null'));
      expect(
        File('supabase/schema.sql').readAsStringSync(),
        contains('DEPRECATED'),
      );
    },
  );

  test(
    'tenant schema separates platform owners, stores, memberships and branches',
    () {
      for (final fragment in <String>[
        'create table public.platform_owners',
        'create table public.stores',
        'create table public.store_branches',
        'create table public.store_memberships',
        'create table public.member_branch_access',
        "role in ('owner','admin','manager','cashier','accountant','inventory_manager','viewer')",
        'store_memberships_one_owner',
      ]) {
        expect(foundation, contains(fragment));
      }
    },
  );

  test(
    'tenant business records use non-null store IDs and same-store foreign keys',
    () {
      for (final table in <String>[
        'categories',
        'products',
        'customers',
        'suppliers',
        'sales',
        'sale_items',
        'purchases',
        'purchase_items',
        'payments',
        'expenses',
      ]) {
        expect(
          foundation,
          contains(
            'alter table public.$table add column store_id uuid not null',
          ),
        );
      }
      for (final constraint in <String>[
        'products_category_same_store_fk',
        'sales_customer_same_store_fk',
        'sale_items_sale_same_store_fk',
        'sale_items_product_same_store_fk',
        'purchases_supplier_same_store_fk',
        'purchase_items_purchase_same_store_fk',
        'purchase_items_product_same_store_fk',
        'payments_sale_same_store_fk',
      ]) {
        expect(foundation, contains(constraint));
      }
      expect(foundation, contains('sales_store_invoice_number_key'));
      expect(foundation, contains('products_store_sku_unique'));
    },
  );

  test(
    'tenant helpers and table policies enforce membership, permission and branch scope',
    () {
      expect(
        foundation,
        contains('create or replace function public.has_store_permission'),
      );
      expect(
        foundation,
        contains('create or replace function public.has_branch_access'),
      );
      expect(foundation, contains('create policy sales_branch_read'));
      expect(foundation, contains('create policy branch_inventory_read'));
      expect(foundation, contains('create policy products_write'));
      expect(foundation, contains("if v_role='owner' then return true"));
      expect(foundation, contains('v_allowed'));
      expect(foundation, contains('create policy categories_read'));
      expect(foundation, isNot(contains('create policy categories_shared')));
      expect(foundation, isNot(contains('create policy sales_shared_read')));
    },
  );

  test(
    'all client tenant RPCs use a fixed search path and server-side permission checks',
    () {
      for (final name in <String>[
        'tenant_sync_product(p_store_id uuid,p_product jsonb)',
        'tenant_stock_adjustment(',
        'tenant_sync_sale(',
        'tenant_sync_purchase(',
        'tenant_sync_payment(',
        'tenant_sync_expense(',
        'tenant_soft_delete_record(',
      ]) {
        final definition = functionDefinition(rpcs, name);
        expect(definition, contains('security definer'), reason: name);
        expect(definition, contains("set search_path = ''"), reason: name);
        expect(
          definition,
          contains('public.assert_store_access'),
          reason: name,
        );
      }
      expect(rpcs, contains('to authenticated'));
      expect(rpcs, contains('from public,anon,authenticated'));
    },
  );

  test(
    'stock, sale and purchase writes are branch-scoped and transactional',
    () {
      final stock = functionDefinition(rpcs, 'tenant_stock_adjustment(');
      final sale = functionDefinition(rpcs, 'tenant_sync_sale(');
      final purchase = functionDefinition(rpcs, 'tenant_sync_purchase(');
      expect(stock, contains('sync_operation_receipts'));
      expect(stock, contains('payload_hash'));
      expect(stock, contains('branch_inventory'));
      expect(stock, contains('stock_movements'));
      expect(sale, contains('branch_inventory'));
      expect(sale, contains('Insufficient stock at this branch'));
      expect(sale, contains('sale_items'));
      expect(purchase, contains('branch_inventory'));
      expect(purchase, contains('purchase_items'));
      expect(purchase, contains('stock_movements'));
    },
  );

  test(
    'legacy RPCs are revoked and tenant RPCs are the exposed entry points',
    () {
      for (final legacy in <String>[
        'sync_product(jsonb)',
        'sync_sale(jsonb)',
        'sync_purchase(jsonb)',
        'sync_payment(jsonb)',
        'sync_expense(jsonb)',
        'soft_delete_record(text,text)',
      ]) {
        expect(rpcs, contains('public.$legacy'));
      }
      expect(rpcs, contains('tenant_sync_sale(uuid,uuid,jsonb)'));
      expect(rpcs, contains('tenant_sync_purchase(uuid,uuid,jsonb)'));
    },
  );

  test(
    'SQL isolation tests cover cross-tenant direct reads and writes and RPCs',
    () {
      expect(sqlIsolationTests, contains('plan(115)'));
      expect(
        sqlIsolationTests,
        contains('direct query cannot see another store product'),
      );
      expect(
        sqlIsolationTests,
        contains('RLS rejects a write with another store id'),
      );
      expect(
        sqlIsolationTests,
        contains('RPC validates membership instead of trusting store_id'),
      );
      expect(sqlIsolationTests, contains('another store role'));
      expect(
        sqlIsolationTests,
        contains('a revoked member can rejoin using a fresh invitation'),
      );
    },
  );

  test(
    'store management RPCs validate staff and branch capabilities on the server',
    () {
      for (final name in <String>[
        'platform_list_stores()',
        'platform_set_store_status(p_store_id uuid,p_status text)',
        'platform_set_setting(p_key text,p_value jsonb)',
        'create_store_branch(p_store_id uuid,p_name text)',
        'create_store_invitation(',
        'accept_store_invitation(p_token text)',
        'set_store_member_role(p_store_id uuid,p_user_id uuid,p_role text)',
        'set_member_permission_override(',
        'revoke_store_member(p_store_id uuid,p_user_id uuid)',
        'set_member_branches(',
        'archive_store_branch(p_store_id uuid,p_branch_id uuid)',
      ]) {
        final definition = functionDefinition(management, name);
        expect(definition, contains('security definer'), reason: name);
        expect(definition, contains("set search_path = ''"), reason: name);
      }
      expect(management, contains('public._can_delegate_role'));
      expect(management, contains('Cannot grant a permission you do not have'));
      expect(management, contains('Cannot grant access to every branch'));
      expect(management, contains('Platform permission denied'));
    },
  );

  test(
    'invitation reuse clears revoked access before reactivating membership',
    () {
      expect(invitationRepair, contains("v_membership_status='revoked'"));
      expect(
        invitationRepair,
        contains('delete from public.member_permission_overrides'),
      );
      expect(invitationRepair, contains("status='active'"));
      expect(managementHelpers, contains('clear_member_permission_override'));
      expect(managementHelpers, contains('platform_get_settings'));
      expect(staffDirectory, contains("'staff.read'"));
      expect(staffDirectory, contains('join auth.users'));
    },
  );

  test(
    'managers cannot administer members with broader effective permissions',
    () {
      expect(managerDelegation, contains("('manager','staff.manage')"));
      expect(managerDelegation, contains("('manager','branches.manage')"));
      expect(delegatedBoundaries, contains('public._can_manage_member'));
      expect(
        delegatedBoundaries,
        contains(
          'not public.has_store_permission(p_store_id,o.permission_key)',
        ),
      );
      expect(
        functionDefinition(
          delegatedBoundaries,
          'set_store_member_role(p_store_id uuid,p_user_id uuid,p_role text)',
        ),
        contains('Member permissions exceed your management scope'),
      );
      expect(managerDelegation, contains('on conflict do nothing'));
    },
  );

  test('cash tombstones append one linked reversal in the source branch', () {
    expect(reviewFixes, contains('cash_transactions_one_reversal_idx'));
    expect(reviewFixes, contains('cash_transactions_reversal_same_account_fk'));
    expect(
      reviewFixes,
      contains('cash_transactions_one_payment_or_expense_source_idx'),
    );
    expect(
      reviewFixes,
      contains('after update of deleted_at on public.payments'),
    );
    expect(
      reviewFixes,
      contains('after update of deleted_at on public.expenses'),
    );
    expect(
      reviewFixes,
      contains('old.deleted_at is not null or new.deleted_at is null'),
    );
    expect(reviewFixes, contains("(-v_original.direction)::smallint"));
    expect(
      reviewFixes,
      contains('Cannot remove a payment already used by a sale return'),
    );
    expect(
      reviewFixes,
      contains('Cannot remove a payment already used by a supplier return'),
    );
    expect(reviewFixes, contains('for update'));
    expect(
      reviewFixes,
      isNot(contains('after update of deleted_at on public.sales')),
    );
    expect(
      reviewFixes,
      isNot(contains('after update of deleted_at on public.purchases')),
    );
  });

  test('branch scope gates management RPCs and direct directory reads', () {
    expect(reviewFixes, contains('member_scope_within_actor'));
    expect(
      reviewFixes,
      contains('public.member_scope_within_actor(p_store_id,target.user_id)'),
    );
    expect(
      delegatedBoundaries,
      contains('public._can_manage_member(p_store_id,p_user_id)'),
    );
    expect(
      reviewFixes,
      contains(
        'public.assert_store_access(p_store_id,p_branch_id,\'branches.manage\')',
      ),
    );
    expect(reviewFixes, contains('create policy memberships_scoped_read'));
    expect(reviewFixes, contains('create policy branch_access_scoped_read'));
    expect(reviewFixes, contains('create policy invitations_staff_read'));
    expect(reviewFixes, contains('create policy store_audit_read'));
    expect(reviewFixes, contains('and m.status=\'active\' and m.all_branches'));
    expect(
      reviewFixes,
      contains('create policy invitation_branches_staff_read'),
    );
    expect(reviewFixes, contains('branch_ids uuid[]'));
    expect(
      sqlIsolationTests,
      contains('branch-A manager cannot change a branch-B member role'),
    );
    expect(
      sqlIsolationTests,
      contains('branch-A manager cannot archive branch B'),
    );
    expect(
      sqlIsolationTests,
      contains('an unscoped manager can still create a branch'),
    );
  });

  test('clients cannot write the legacy global product stock column', () {
    expect(reviewFixes, contains('revoke insert,update on public.products'));
    expect(reviewFixes, contains('grant insert ('));
    expect(reviewFixes, contains('grant update ('));
    expect(reviewFixes, isNot(contains('stock_quantity')));
    expect(
      sqlIsolationTests,
      contains('column privileges reject direct stock values'),
    );
    expect(
      sqlIsolationTests,
      contains(
        'column privileges reject direct writes to legacy product stock',
      ),
    );
    expect(
      sqlIsolationTests,
      contains('the checked product RPC still creates catalog records'),
    );
    expect(
      sqlIsolationTests,
      contains(
        'a reversal that would make cash negative is rejected atomically',
      ),
    );
    expect(
      sqlIsolationTests,
      contains('failed reversal leaves the payment active'),
    );
  });

  test(
    'branch cash ledger is permission-scoped and business writes are atomic',
    () {
      expect(cashLedger, contains('create table public.store_cash_accounts'));
      expect(cashLedger, contains('create table public.cash_transactions'));
      expect(
        cashLedger,
        contains('sales_cash_ledger after insert on public.sales'),
      );
      expect(
        cashLedger,
        contains('purchases_cash_ledger after insert on public.purchases'),
      );
      expect(
        cashLedger,
        contains('payments_cash_ledger after insert on public.payments'),
      );
      expect(
        cashLedger,
        contains('expenses_cash_ledger after insert on public.expenses'),
      );
      final adjustment = functionDefinition(
        cashLedger,
        'tenant_cash_adjustment(',
      );
      expect(adjustment, contains('security definer'));
      expect(adjustment, contains("set search_path = ''"));
      expect(adjustment, contains("'cash.manage'"));
      expect(adjustment, contains('sync_operation_receipts'));
      expect(adjustment, contains('public._apply_cash_entry'));
      final entry = functionDefinition(cashLedger, '_apply_cash_entry(');
      expect(entry, contains('for update'));
      expect(entry, contains('Insufficient cash balance at this branch'));
      expect(cashLedger, contains('has_branch_access(store_id,branch_id)'));
    },
  );

  test(
    'sale returns enforce sold quantity, refund math, stock, and cash atomically',
    () {
      expect(saleReturns, contains('create table public.sale_returns'));
      expect(saleReturns, contains('create table public.sale_return_items'));
      expect(saleReturns, contains('sales.return'));
      expect(
        saleReturns,
        contains('Returned quantity exceeds the sold quantity'),
      );
      expect(saleReturns, contains('v_collected-v_refunded'));
      expect(saleReturns, contains('public._apply_cash_entry'));
      expect(saleReturns, contains("'return',v_id"));
      expect(saleReturns, contains('sale_returns_branch_read'));
      expect(saleReturns, contains('sale_return_items_branch_read'));
      final rpc = functionDefinition(saleReturns, 'tenant_sync_sale_return(');
      expect(rpc, contains('security definer'));
      expect(rpc, contains("set search_path = ''"));
      expect(rpc, contains('for update'));
      expect(rpc, contains('sync_hash'));
      expect(rpc, contains('remaining invoice balance must be collected'));
      expect(
        sqlIsolationTests,
        contains('another store cannot read sale returns'),
      );
      expect(
        sqlIsolationTests,
        contains(
          'the server rejects returning more units than the invoice sold',
        ),
      );
    },
  );

  test('invoice payments remain bound to the invoice customer and branch', () {
    expect(paymentIntegrity, contains('payments_sale_same_branch_fk'));
    expect(paymentIntegrity, contains('payments_purchase_same_branch_fk'));
    expect(paymentIntegrity, contains("s.branch_id=p_branch_id"));
    expect(paymentIntegrity, contains('s.customer_id=v_party'));
    expect(paymentIntegrity, contains('p.supplier_id=v_party'));
    final rpc = functionDefinition(paymentIntegrity, 'tenant_sync_payment(');
    expect(rpc, contains('security definer'));
    expect(rpc, contains("set search_path = ''"));
    expect(
      sqlIsolationTests,
      contains('a payment cannot attach a sale from another branch'),
    );
    expect(
      sqlIsolationTests,
      contains('a payment cannot attach a sale to a different customer'),
    );
    expect(
      sqlIsolationTests,
      contains('a payment cannot attach a purchase from another branch'),
    );
    expect(
      sqlIsolationTests,
      contains('a payment cannot attach a purchase to a different supplier'),
    );
  });

  test(
    'supplier returns reverse branch stock and refund only collected cash',
    () {
      expect(purchaseReturns, contains('create table public.purchase_returns'));
      expect(
        purchaseReturns,
        contains('create table public.purchase_return_items'),
      );
      expect(purchaseReturns, contains("'purchases.return'"));
      expect(
        purchaseReturns,
        contains('Returned quantity exceeds the purchased quantity'),
      );
      expect(
        purchaseReturns,
        contains('Insufficient branch stock to return these goods'),
      );
      expect(
        purchaseReturns,
        contains('Supplier refund exceeds the cash paid'),
      );
      expect(purchaseReturns, contains("'purchase_return',v_id"));
      expect(purchaseReturns, contains('public._apply_cash_entry'));
      expect(purchaseReturns, contains("'purchase_return')"));
      expect(purchaseReturns, contains("stock_movements_source_type_check"));
      expect(purchaseReturns, contains('purchase_returns_branch_read'));
      final rpc = functionDefinition(
        purchaseReturns,
        'tenant_sync_purchase_return(',
      );
      expect(rpc, contains('security definer'));
      expect(rpc, contains("set search_path = ''"));
      expect(rpc, contains('for update'));
      expect(rpc, contains('sync_hash'));
      expect(
        sqlIsolationTests,
        contains('a supplier return restores cash and removes stock'),
      );
      expect(
        sqlIsolationTests,
        contains('supplier return requires a nonempty line array'),
      );
      expect(
        sqlIsolationTests,
        contains('supplier refund is recorded in the branch cash ledger'),
      );
      expect(
        sqlIsolationTests,
        contains('another store cannot read purchase returns'),
      );
    },
  );

  test(
    'legacy migration fails closed when shared business data already exists',
    () {
      expect(
        foundation,
        contains('legacy business rows need an explicit store-owner mapping'),
      );
    },
  );

  test(
    'signup store provisioning is retry-safe and matches Flutter metadata',
    () {
      expect(authService, contains("'store_name': storeName.trim()"));
      expect(foundation, contains('pg_catalog.pg_advisory_xact_lock'));
      expect(foundation, contains('where s.created_by=new.id'));
      expect(
        foundation,
        contains('Existing signup store provisioning is incomplete'),
      );
      expect(foundation, contains("values(v_store,'الفرع الرئيسي')"));
      expect(
        foundation,
        contains("values(v_store,new.id,'owner',true,new.id)"),
      );
      expect(baseline, contains('create trigger on_auth_user_created'));
      expect(
        signupProvisioningSql.existsSync(),
        isTrue,
        reason: 'PostgreSQL-level registration retry coverage is required',
      );
      final signupTests = signupProvisioningSql.readAsStringSync();
      expect(signupTests, contains('select plan(13)'));
      expect(
        signupTests,
        contains('unrelated authenticated user cannot read the signup store'),
      );
      expect(
        signupTests,
        contains('failed signup leaves no partial owner membership'),
      );
    },
  );

  test('tenant foundation refuses to discard unrecognized legacy policies', () {
    expect(
      foundation,
      contains('a legacy-table RLS policy differs from the expected baseline'),
    );
    expect(
      foundation,
      contains('with expected(tablename,policyname,cmd,qual,with_check)'),
    );
    expect(
      foundation,
      contains('actual.roles<>array[\'authenticated\'::name]'),
    );
    expect(foundation, contains('actual.with_check'));
  });
}
