create extension if not exists pgtap with schema extensions;

begin;
set local search_path = public, extensions;
select plan(115);

insert into auth.users(id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
 ('10000000-0000-4000-8000-000000000001','authenticated','authenticated','tenant-a@example.test','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now()),
 ('20000000-0000-4000-8000-000000000002','authenticated','authenticated','tenant-b@example.test','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now()),
 ('30000000-0000-4000-8000-000000000003','authenticated','authenticated','branch-b@example.test','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now()),
 ('40000000-0000-4000-8000-000000000004','authenticated','authenticated','branch-a@example.test','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now()),
 ('50000000-0000-4000-8000-000000000005','authenticated','authenticated','manager-all@example.test','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now()),
 ('60000000-0000-4000-8000-000000000006','authenticated','authenticated','branch-b-auditor@example.test','',pg_catalog.now(),'{}'::jsonb,'{}'::jsonb,pg_catalog.now(),pg_catalog.now());

set local role authenticated;
create temporary table tenant_test_context (
  key text primary key,
  user_id uuid not null,
  store_id uuid,
  branch_id uuid
);
alter table pg_temp.tenant_test_context add column invitation_token text;
alter table pg_temp.tenant_test_context add column other_branch_id uuid;

select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
insert into pg_temp.tenant_test_context(key,user_id,store_id)
values('a','10000000-0000-4000-8000-000000000001',public.create_store('ظ…طھط¬ط± ط§ظ„ط§ط®طھط¨ط§ط± ط£'));
update pg_temp.tenant_test_context c set branch_id=b.id
from public.store_branches b where c.key='a' and b.store_id=c.store_id;
insert into public.products(id,store_id,name,unit_cost,sale_price)
select 'product-a',store_id,'ظ…ظ†طھط¬ ط£',10,15 from pg_temp.tenant_test_context where key='a';
insert into public.customers(id,store_id,name)
select 'customer-a',store_id,'Customer A' from pg_temp.tenant_test_context where key='a';
insert into public.customers(id,store_id,name)
select 'customer-a-other',store_id,'Other Customer' from pg_temp.tenant_test_context where key='a';
insert into public.suppliers(id,store_id,name)
select 'supplier-a',store_id,'Supplier A' from pg_temp.tenant_test_context where key='a';
insert into public.suppliers(id,store_id,name)
select 'supplier-a-other',store_id,'Other Supplier' from pg_temp.tenant_test_context where key='a';
update pg_temp.tenant_test_context c set other_branch_id=public.create_store_branch(c.store_id,'ظپط±ط¹ ط¥ط¶ط§ظپظٹ')
where c.key='a';
insert into pg_temp.tenant_test_context(key,user_id,store_id,branch_id)
select 'manager-limited','20000000-0000-4000-8000-000000000002',store_id,branch_id
  from pg_temp.tenant_test_context where key='a';
insert into pg_temp.tenant_test_context(key,user_id,store_id,branch_id)
select 'branch-b-member','30000000-0000-4000-8000-000000000003',store_id,other_branch_id
  from pg_temp.tenant_test_context where key='a';
insert into pg_temp.tenant_test_context(key,user_id,store_id,branch_id)
select 'branch-a-member','40000000-0000-4000-8000-000000000004',store_id,branch_id
  from pg_temp.tenant_test_context where key='a';
insert into pg_temp.tenant_test_context(key,user_id,store_id,branch_id)
select 'branch-b-auditor','60000000-0000-4000-8000-000000000006',store_id,other_branch_id
  from pg_temp.tenant_test_context where key='a';
insert into pg_temp.tenant_test_context(key,user_id,store_id,branch_id)
select 'manager-all','50000000-0000-4000-8000-000000000005',store_id,branch_id
  from pg_temp.tenant_test_context where key='a';
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'tenant-b@example.test','manager',array[c.branch_id],false)
where c.key='manager-limited';
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'branch-b@example.test','cashier',array[c.branch_id],false)
where c.key='branch-b-member';
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'branch-b-auditor@example.test','accountant',array[c.branch_id],false)
where c.key='branch-b-auditor';
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'branch-a@example.test','cashier',array[c.branch_id],false)
where c.key='branch-a-member';
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'manager-all@example.test','manager','{}'::uuid[],true)
where c.key='manager-all';

select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
insert into pg_temp.tenant_test_context(key,user_id,store_id)
values('b','20000000-0000-4000-8000-000000000002',public.create_store('ظ…طھط¬ط± ط§ظ„ط§ط®طھط¨ط§ط± ط¨'));
update pg_temp.tenant_test_context c set branch_id=b.id
from public.store_branches b where c.key='b' and b.store_id=c.store_id;
insert into public.products(id,store_id,name,unit_cost,sale_price)
select 'product-b',store_id,'ظ…ظ†طھط¬ ط¨',20,25 from pg_temp.tenant_test_context where key='b';

select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select is((select count(*)::integer from public.products),1,'a member sees only products in their store');
select is((select count(*)::integer from public.products where id='product-b'),0,'a direct query cannot see another store product');
select throws_ok(
  $$insert into public.products(id,store_id,name,stock_quantity)
    select 'direct-stock-insert',store_id,'ط؛ظٹط± ظ…ط³ظ…ظˆط­',9
    from pg_temp.tenant_test_context where key='a'$$,
  '42501',null,'column privileges reject direct stock values during product insert'
);
select throws_ok(
  $$update public.products set stock_quantity=stock_quantity+1 where id='product-a'$$,
  '42501',null,'column privileges reject direct writes to legacy product stock'
);
select lives_ok(
  $$update public.products set name='ظ…ظ†طھط¬ ط£ ظ…ط­ط¯ظ‘ط«' where id='product-a'$$,
  'catalog metadata remains writable without changing stock'
);
select lives_ok(
  $$select public.tenant_sync_product(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '{"id":"product-rpc-a","name":"ظ…ظ†طھط¬ RPC"}'::jsonb)$$,
  'the checked product RPC still creates catalog records'
);
select throws_ok(
  $$insert into public.products(id,store_id,name) select 'forged',store_id,'ظ…ط²ظˆظ‘ط±' from pg_temp.tenant_test_context where key='b'$$,
  '42501',null,'RLS rejects a write with another store id');
select throws_ok(
  $$select public.tenant_sync_product((select store_id from pg_temp.tenant_test_context where key='b'),'{"id":"probe","name":"probe"}'::jsonb)$$,
  '42501',null,'RPC validates membership instead of trusting store_id');
select throws_ok(
  $$select public.tenant_stock_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='b'),
    (select branch_id from pg_temp.tenant_test_context where key='b'),
    'cross-store-op','product-b',1)$$,
  '42501',null,'RPC rejects a branch and inventory operation from another store');
select throws_ok(
  $$insert into public.store_memberships(store_id,user_id,role) select store_id,'10000000-0000-4000-8000-000000000001','owner' from pg_temp.tenant_test_context where key='b'$$,
  '42501',null,'members cannot self-assign another store role');
select is(
  (
    select count(*)::integer
    from public.store_branches b
    join pg_temp.tenant_test_context c on c.store_id = b.store_id
    where c.key = 'a'
      and b.id = c.branch_id
  ),
  1,
  'store creation makes one independent default branch'
);

select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'tenant-a@example.test','viewer',array[c.branch_id],false) where c.key='b';
select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select is(
  public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='b')),
  (select store_id from pg_temp.tenant_test_context where key='b'),
  'an invitation only joins the matching account to the invited store'
);

select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select lives_ok(
  $$select public.revoke_store_member(
    (select store_id from pg_temp.tenant_test_context where key='b'),
    '10000000-0000-4000-8000-000000000001')$$,
  'a store owner can revoke a non-owner membership'
);
update pg_temp.tenant_test_context c set invitation_token=public.create_store_invitation(
  c.store_id,'tenant-a@example.test','cashier',array[c.branch_id],false) where c.key='b';
select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select lives_ok(
  $$select public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='b'))$$,
  'a revoked member can rejoin using a fresh invitation'
);
select is(
  (select m.status from public.store_memberships m join pg_temp.tenant_test_context c on c.store_id=m.store_id
   where c.key='b' and m.user_id='10000000-0000-4000-8000-000000000001'),
  'active'::text,
  'rejoining restores only the invited active membership'
);

select lives_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'cash-opening-a',500,'opening float')$$,
  'cash adjustments are accepted for an authorized branch'
);
select lives_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'cash-opening-a',500,'opening float')$$,
  'replaying a cash operation ID is idempotent'
);
select is(
  (select a.balance from public.store_cash_accounts a join pg_temp.tenant_test_context c
    on c.store_id=a.store_id and c.branch_id=a.branch_id where c.key='a'),
  500::bigint,
  'a repeated cash operation changes the branch balance once'
);
select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select is(
  (select count(*)::integer from public.cash_transactions
    where store_id=(select store_id from pg_temp.tenant_test_context where key='a')),
  0,
  'another store cannot read a cash ledger'
);
select throws_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'forged-cash-a',100,'forged')$$,
  '42501',null,'cash RPC checks store membership and permission'
);

select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select lives_ok(
  $$select public.tenant_stock_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'return-stock-seed-a','product-a',1)$$,
  'a return fixture is stocked only at its source branch'
);
select lives_ok(
  $$select public.tenant_sync_sale(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','sale-return-a','invoiceNumber','INV-RETURN-A',
      'customerId','customer-a','status',1,'paid',100,'items',pg_catalog.jsonb_build_array(
        pg_catalog.jsonb_build_object('productId','product-a','productName','Product A',
          'quantity',1,'unitPrice',100,'unitCost',10))))$$,
  'sale fixture records its cash receipt and stock movement atomically'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  600::bigint,
  'a paid sale adds its receipt to the opening cash balance'
);
select throws_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select other_branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','payment-cross-branch','partyType',0,
      'partyId','customer-a','amount',10,'method',0,'saleId','sale-return-a'))$$,
  '42501',null,'a payment cannot attach a sale from another branch'
);
select throws_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','payment-wrong-customer','partyType',0,
      'partyId','customer-a-other','amount',10,'method',0,'saleId','sale-return-a'))$$,
  '42501',null,'a payment cannot attach a sale to a different customer'
);
select lives_ok(
  $$select public.tenant_sync_purchase(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','purchase-payment-a','invoiceNumber','PUR-PAYMENT-A',
      'supplierId','supplier-a','status',1,'paid',0,
      'items',pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'productId','product-a','productName','Product A','quantity',1,'unitCost',100))))$$,
  'a purchase fixture records branch inventory and supplier ownership'
);
select throws_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select other_branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','supplier-payment-cross-branch','partyType',1,
      'partyId','supplier-a','amount',10,'method',0,'purchaseId','purchase-payment-a'))$$,
  '42501',null,'a payment cannot attach a purchase from another branch'
);
select throws_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','supplier-payment-wrong-party','partyType',1,
      'partyId','supplier-a-other','amount',10,'method',0,'purchaseId','purchase-payment-a'))$$,
  '42501',null,'a payment cannot attach a purchase to a different supplier'
);
select lives_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','supplier-payment-a','partyType',1,
      'partyId','supplier-a','amount',100,'method',0,'purchaseId','purchase-payment-a'))$$,
  'a valid supplier payment records the amount available for a cash return'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  500::bigint,
  'a supplier payment reduces the branch cash balance'
);
select throws_ok(
  $$select public.tenant_sync_purchase_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','purchase-return-empty','purchaseId','purchase-payment-a'))$$,
  '22023',null,'supplier return requires a nonempty line array'
);
select lives_ok(
  $$select public.tenant_sync_purchase_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','purchase-return-a-1','purchaseId','purchase-payment-a',
      'notes','test supplier return','items',pg_catalog.jsonb_build_array(
        pg_catalog.jsonb_build_object('purchaseItemId',
          (select pi.id from public.purchase_items pi where pi.purchase_id='purchase-payment-a'),
          'quantity',1))))$$,
  'a supplier return restores cash and removes stock in one transaction'
);
select is(
  (select count(*)::integer from public.stock_movements
    where source_type='purchase_return' and source_id='purchase-return-a-1'
      and product_id='product-a' and quantity_change=-1),
  1,
  'supplier return writes a distinct stock movement'
);
select is(
  (select count(*)::integer from public.cash_transactions
    where source_type='purchase_return' and source_id='purchase-return-a-1'
      and direction=1 and amount=100),
  1,
  'supplier refund is recorded in the branch cash ledger'
);
select is(
  (select pg_catalog.jsonb_build_object('cash',a.balance,'stock',i.quantity)
   from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   join public.branch_inventory i on i.store_id=a.store_id and i.branch_id=a.branch_id
     and i.product_id='product-a'
   where c.key='a'),
   '{"cash":600,"stock":0}'::jsonb,
   'supplier refund and returned inventory match branch balances'
);
select lives_ok(
  $$select public.tenant_sync_purchase_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','purchase-return-a-1','purchaseId','purchase-payment-a',
      'notes','test supplier return','items',pg_catalog.jsonb_build_array(
        pg_catalog.jsonb_build_object('purchaseItemId',
          (select pi.id from public.purchase_items pi where pi.purchase_id='purchase-payment-a'),
          'quantity',1))))$$,
  'replaying a supplier return ID cannot refund the supplier twice'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  600::bigint,
  'replayed supplier return leaves branch cash unchanged'
);
select throws_ok(
  $$select public.tenant_sync_purchase_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','purchase-return-a-2','purchaseId','purchase-payment-a',
      'items',pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'purchaseItemId',(select pi.id from public.purchase_items pi where pi.purchase_id='purchase-payment-a'),
        'quantity',1))))$$,
  '22023',null,'supplier return cannot exceed invoice quantity or branch stock'
);
select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select is(
  (select count(*)::integer from public.purchase_returns
    where store_id=(select store_id from pg_temp.tenant_test_context where key='a')),
  0,
  'another store cannot read purchase returns'
);
select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select lives_ok(
  $$select public.tenant_sync_sale_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','return-a-1','saleId','sale-return-a','notes','test return',
      'items',pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'saleItemId',(select si.id from public.sale_items si where si.sale_id='sale-return-a'),
        'quantity',1))))$$,
  'return restores stock and refunds collected cash in one transaction'
);
select is(
  (select pg_catalog.jsonb_build_object('cash',a.balance,'stock',i.quantity)
   from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   join public.branch_inventory i on i.store_id=a.store_id and i.branch_id=a.branch_id
     and i.product_id='product-a'
   where c.key='a'),
  '{"cash":500,"stock":1}'::jsonb,
  'return restores the original branch balance and item quantity'
);
select lives_ok(
  $$select public.tenant_sync_sale_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','return-a-1','saleId','sale-return-a','notes','test return',
      'items',pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'saleItemId',(select si.id from public.sale_items si where si.sale_id='sale-return-a'),
        'quantity',1))))$$,
  'replaying the same return ID does not restore inventory or refund twice'
);
select is(
  (select a.balance from public.store_cash_accounts a
    join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
    where c.key='a'),
  500::bigint,
  'duplicate return leaves branch cash unchanged'
);
select throws_ok(
  $$select public.tenant_sync_sale_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','return-a-2','saleId','sale-return-a',
      'items',pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'saleItemId',(select si.id from public.sale_items si where si.sale_id='sale-return-a'),
        'quantity',1))))$$,
  '22023',null,'the server rejects returning more units than the invoice sold'
);
select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select is(
  (select count(*)::integer from public.sale_returns
    where store_id=(select store_id from pg_temp.tenant_test_context where key='a')),
  0,
  'another store cannot read sale returns'
);

-- Restore tenant A identity before payment tests.
select pg_catalog.set_config(
  'request.jwt.claim.sub',
  '10000000-0000-4000-8000-000000000001',
  true
);

select lives_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    '{"id":"payment-reversal-a","partyType":0,"partyId":"customer-a","amount":40,"method":0}'::jsonb)$$,
  'a customer payment records an incoming cash movement'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  540::bigint,
  'customer payment increases cash before deletion'
);
select lives_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    '{"id":"payment-reversal-a","partyType":0,"partyId":"customer-a","amount":40,"method":0}'::jsonb)$$,
  'replaying the same payment sync payload is idempotent'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and source_type='payment' and source_id='payment-reversal-a'),
  1,
  'payment sync replay does not add a second original cash entry'
);
select lives_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'cash-spend-before-reversal',-540,'spend the received cash before deleting the payment')$$,
  'cash can be spent before a payment correction is requested'
);
select throws_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'payments','payment-reversal-a')$$,
  '22023',null,'a reversal that would make cash negative is rejected atomically'
);
select is(
  (select p.deleted_at is null from public.payments p where p.id='payment-reversal-a'),
  true,
  'failed reversal leaves the payment active'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where source_type='payment_reversal' and source_id='payment-reversal-a'),
  0,
  'failed reversal leaves no partial cash movement'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  0::bigint,
  'failed reversal leaves the cash account unchanged'
);
select lives_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'cash-replenish-before-reversal',40,'replenish cash before retrying deletion')$$,
  'cash can be replenished before retrying the reversal'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  40::bigint,
  'replenishment funds the retry without changing payment history'
);
select lives_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'payments','payment-reversal-a')$$,
  'soft deleting a payment appends its cash reversal'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  0::bigint,
  'payment reversal restores the cash balance'
);
select is(
  (select count(*)::integer from public.cash_transactions reversal
   join public.cash_transactions original on original.id=reversal.reversal_of_id
   where reversal.store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and reversal.branch_id=(select branch_id from pg_temp.tenant_test_context where key='a')
     and reversal.source_type='payment_reversal'
     and reversal.source_id='payment-reversal-a'
     and reversal.direction=-original.direction and reversal.amount=original.amount),
  1,
  'payment reversal is linked to one opposite entry in the same branch'
);
select lives_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'payments','payment-reversal-a')$$,
  'repeating payment deletion succeeds as an idempotent retry'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where source_type='payment_reversal' and source_id='payment-reversal-a'),
  1,
  'repeated payment deletion does not duplicate the reversal'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  0::bigint,
  'repeated payment deletion leaves cash unchanged'
);
select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select lives_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='b'),
    (select branch_id from pg_temp.tenant_test_context where key='b'),
    'payments','payment-reversal-a')$$,
  'another tenant cannot target the payment row in the original store'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where store_id=(select store_id from pg_temp.tenant_test_context where key='b')
     and source_type='payment_reversal'),
  0,
  'cross-store deletion creates no cash reversal'
);
select pg_catalog.set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select lives_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select other_branch_id from pg_temp.tenant_test_context where key='a'),
    'payments','payment-reversal-a')$$,
  'deleting the same ID under a different branch is a no-op'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where source_type='payment_reversal' and source_id='payment-reversal-a'),
  1,
  'cross-branch deletion creates no extra reversal'
);
select lives_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'cash-reset-before-expense',500,'restore fixture cash for expense reversal')$$,
  'fixture cash is restored before the expense scenario'
);

select lives_ok(
  $$select public.tenant_sync_expense(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    '{"id":"expense-reversal-a","amount":25,"category":6,"description":"test expense"}'::jsonb)$$,
  'an expense records its outgoing cash movement'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  475::bigint,
  'expense reduces the branch cash balance'
);
select lives_ok(
  $$select public.tenant_sync_expense(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    '{"id":"expense-reversal-a","amount":25,"category":6,"description":"test expense"}'::jsonb)$$,
  'replaying the same expense sync payload is idempotent'
);
select lives_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'expenses','expense-reversal-a')$$,
  'soft deleting an expense appends its cash reversal'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  500::bigint,
  'expense reversal restores the branch cash balance'
);
select is(
  (select count(*)::integer from public.cash_transactions reversal
   join public.cash_transactions original on original.id=reversal.reversal_of_id
   where reversal.store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and reversal.branch_id=(select branch_id from pg_temp.tenant_test_context where key='a')
     and reversal.source_type='expense_reversal'
     and reversal.source_id='expense-reversal-a'
     and reversal.direction=-original.direction and reversal.amount=original.amount),
  1,
  'expense reversal is linked to one opposite entry in the same branch'
);
select lives_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'expenses','expense-reversal-a')$$,
  'repeating expense deletion is safe'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where source_type='expense_reversal' and source_id='expense-reversal-a'),
  1,
  'repeated expense deletion does not duplicate the reversal'
);

select throws_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'payments','supplier-payment-a')$$,
  '22023',null,'a supplier payment used by a purchase return cannot be deleted'
);
select is(
  (select p.deleted_at is null from public.payments p where p.id='supplier-payment-a'),
  true,
  'a rejected supplier payment deletion leaves the payment active'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where source_type='payment_reversal' and source_id='supplier-payment-a'),
  0,
  'a rejected supplier payment deletion writes no reversal'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  500::bigint,
  'a rejected supplier payment deletion leaves branch cash unchanged'
);

select lives_ok(
  $$select public.tenant_sync_sale(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','sale-payment-boundary-a','invoiceNumber','INV-PAYMENT-BOUNDARY-A',
      'customerId','customer-a','status',1,'paid',0,'items',pg_catalog.jsonb_build_array(
        pg_catalog.jsonb_build_object('productId','product-a','productName','Product A',
          'quantity',1,'unitPrice',100,'unitCost',10))))$$,
  'a zero-paid sale can be settled by an invoice-linked payment'
);
select lives_ok(
  $$select public.tenant_sync_payment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    '{"id":"payment-used-by-return-a","partyType":0,"partyId":"customer-a","amount":100,"method":0,"saleId":"sale-payment-boundary-a"}'::jsonb)$$,
  'an invoice-linked customer payment is collected'
);
select lives_ok(
  $$select public.tenant_sync_sale_return(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    pg_catalog.jsonb_build_object('id','return-uses-payment-a','saleId','sale-payment-boundary-a',
      'items',pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'saleItemId',(select si.id from public.sale_items si where si.sale_id='sale-payment-boundary-a'),
        'quantity',1))))$$,
  'the collected payment can fund a full sale return'
);
select lives_ok(
  $$select public.tenant_cash_adjustment(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'cash-cover-payment-return-delete',100,'unrelated cash must not authorize deleting refunded collections')$$,
  'unrelated cash is available to distinguish accounting validation from balance validation'
);
select throws_ok(
  $$select public.tenant_soft_delete_record(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select branch_id from pg_temp.tenant_test_context where key='a'),
    'payments','payment-used-by-return-a')$$,
  '22023',null,'a payment used by a sale return cannot be deleted even when branch cash can cover the reversal'
);
select is(
  (select p.deleted_at is null from public.payments p where p.id='payment-used-by-return-a'),
  true,
  'a rejected post-return payment deletion leaves the payment active'
);
select is(
  (select count(*)::integer from public.cash_transactions
   where source_type='payment_reversal' and source_id='payment-used-by-return-a'),
  0,
  'a rejected post-return payment deletion writes no reversal'
);
select is(
  (select a.balance from public.store_cash_accounts a
   join pg_temp.tenant_test_context c on c.store_id=a.store_id and c.branch_id=a.branch_id
   where c.key='a'),
  600::bigint,
  'a rejected post-return payment deletion leaves unrelated cash unchanged'
);

-- A branch-scoped manager can administer only members fully contained in A.
select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select is(
  public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='manager-limited')),
  (select store_id from pg_temp.tenant_test_context where key='a'),
  'the limited manager joins with the invited branch-A scope'
);
select is(
  (select count(*)::integer from public.store_branches b
   where b.store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and b.id=(select other_branch_id from pg_temp.tenant_test_context where key='a')),
  0,
  'branch RLS hides branch B from the branch-A manager'
);
select is(
  (select count(*)::integer from public.store_memberships m
   where m.store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and m.user_id='30000000-0000-4000-8000-000000000003'),
  0,
  'membership RLS hides members assigned to branch B'
);
select is(
  (select count(*)::integer from public.member_branch_access a
   where a.store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and a.user_id='30000000-0000-4000-8000-000000000003'),
  0,
  'branch-grant RLS hides the branch-B assignment'
);
select is(
  (select count(*)::integer from public.store_invitations i
   where i.store_id=(select store_id from pg_temp.tenant_test_context where key='a')
     and i.email='branch-b@example.test'),
  0,
  'invitation RLS hides an invitation scoped to branch B'
);
select pg_catalog.set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000003',true);
select is(
  public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='branch-b-member')),
  (select store_id from pg_temp.tenant_test_context where key='a'),
  'the branch-B employee joins with a branch-B-only grant'
);
select pg_catalog.set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000004',true);
select is(
  public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='branch-a-member')),
  (select store_id from pg_temp.tenant_test_context where key='a'),
  'the branch-A employee joins with a branch-A-only grant'
);
select pg_catalog.set_config('request.jwt.claim.sub','60000000-0000-4000-8000-000000000006',true);
select is(
  public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='branch-b-auditor')),
  (select store_id from pg_temp.tenant_test_context where key='a'),
  'a branch-scoped accountant joins with only branch-B access'
);
select is(
  (select count(*)::integer from public.store_audit_log
   where store_id=(select store_id from pg_temp.tenant_test_context where key='a')),
  0,
  'a branch-scoped accountant cannot read the store-wide audit log'
);
select pg_catalog.set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
select throws_ok(
  $$select public.set_store_member_role(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '30000000-0000-4000-8000-000000000003','viewer')$$,
  '42501',null,'a branch-A manager cannot change a branch-B member role'
);
select throws_ok(
  $$select public.archive_store_branch(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select other_branch_id from pg_temp.tenant_test_context where key='a'))$$,
  '42501',null,'a branch-A manager cannot archive branch B'
);
select throws_ok(
  $$select public.set_member_branches(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '30000000-0000-4000-8000-000000000003',
    array[(select branch_id from pg_temp.tenant_test_context where key='a')],false)$$,
  '42501',null,'a manager cannot remove an out-of-scope branch assignment from a member'
);
select throws_ok(
  $$select public.set_member_branches(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '40000000-0000-4000-8000-000000000004',
    array[(select other_branch_id from pg_temp.tenant_test_context where key='a')],false)$$,
  '42501',null,'a manager cannot expand a branch-A member into branch B'
);
select throws_ok(
  $$select public.set_member_branches(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '40000000-0000-4000-8000-000000000004','{}'::uuid[],true)$$,
  '42501',null,'a manager cannot grant all-branch access'
);
select throws_ok(
  $$select public.create_store_branch(
    (select store_id from pg_temp.tenant_test_context where key='a'),'ظپط±ط¹ ط®ط§ط±ط¬ ط§ظ„ظ†ط·ط§ظ‚')$$,
  '42501',null,'a branch-scoped manager cannot create a store-wide branch'
);
select lives_ok(
  $$select public.set_store_member_role(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '40000000-0000-4000-8000-000000000004','viewer')$$,
  'a branch-A manager can change a member role within branch A'
);
select lives_ok(
  $$select public.set_member_branches(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '40000000-0000-4000-8000-000000000004',
    array[(select branch_id from pg_temp.tenant_test_context where key='a')],false)$$,
  'a branch-A manager can retain an in-scope member branch assignment'
);
select throws_ok(
  $$select public.set_store_member_role(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '40000000-0000-4000-8000-000000000004','admin')$$,
  '42501',null,'a manager cannot delegate the broader admin role'
);
select throws_ok(
  $$select public.set_member_permission_override(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '40000000-0000-4000-8000-000000000004','settings.manage',true)$$,
  '42501',null,'a manager cannot grant a permission they do not possess'
);
select throws_ok(
  $$select public.create_store_invitation(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    'outside-branch@example.test','cashier',
    array[(select other_branch_id from pg_temp.tenant_test_context where key='a')],false)$$,
  '42501',null,'a manager cannot invite an employee into branch B'
);
select throws_ok(
  $$select public.create_store_invitation(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    'all-branches@example.test','cashier','{}'::uuid[],true)$$,
  '42501',null,'a branch-scoped manager cannot issue an all-branch invitation'
);
select lives_ok(
  $$select public.create_store_invitation(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    'inside-branch@example.test','cashier',
    array[(select branch_id from pg_temp.tenant_test_context where key='a')],false)$$,
  'a manager can invite an employee into branch A'
);
select is(
  (select count(*)::integer from public.staff_list_members(
    (select store_id from pg_temp.tenant_test_context where key='a'))
   where user_id='30000000-0000-4000-8000-000000000003'),
  0,
  'the scoped staff directory hides branch-B members'
);
select is(
  (select branch_ids[1] from public.staff_list_members(
    (select store_id from pg_temp.tenant_test_context where key='a'))
   where user_id='40000000-0000-4000-8000-000000000004'),
  (select branch_id from pg_temp.tenant_test_context where key='a'),
  'the staff directory returns the member branch IDs used by Flutter'
);
select pg_catalog.set_config('request.jwt.claim.sub','50000000-0000-4000-8000-000000000005',true);
select is(
  public.accept_store_invitation((select invitation_token from pg_temp.tenant_test_context where key='manager-all')),
  (select store_id from pg_temp.tenant_test_context where key='a'),
  'an unscoped manager can join with all-branch access'
);
select lives_ok(
  $$select public.set_store_member_role(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    '30000000-0000-4000-8000-000000000003','viewer')$$,
  'an unscoped manager can administer a member in branch B'
);
select lives_ok(
  $$select public.create_store_branch(
    (select store_id from pg_temp.tenant_test_context where key='a'),'ظپط±ط¹ ط§ظ„ظ…ط¯ظٹط± ط§ظ„ط¹ط§ظ…')$$,
  'an unscoped manager can still create a branch'
);
select lives_ok(
  $$select public.archive_store_branch(
    (select store_id from pg_temp.tenant_test_context where key='a'),
    (select other_branch_id from pg_temp.tenant_test_context where key='a'))$$,
  'an unscoped manager can archive a branch within the store'
);

select * from finish();
rollback;
