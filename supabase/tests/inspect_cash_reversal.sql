SELECT 'migration_file_objects' AS check_name,
       to_regclass('public.cash_transactions') AS cash_table,
       to_regclass('public.cash_transactions_one_reversal_idx') AS reversal_index,
       (SELECT count(*) FROM pg_trigger
        WHERE tgrelid = 'public.payments'::regclass
          AND tgname = 'payments_cash_reversal'
          AND NOT tgisinternal) AS payment_trigger_count,
       (SELECT count(*) FROM pg_trigger
        WHERE tgrelid = 'public.expenses'::regclass
          AND tgname = 'expenses_cash_reversal'
          AND NOT tgisinternal) AS expense_trigger_count,
       (SELECT count(*) FROM information_schema.columns
        WHERE table_schema='public'
          AND table_name='cash_transactions'
          AND column_name='reversal_of_id') AS reversal_column_count;

SELECT pg_get_functiondef(
  'public.tenant_soft_delete_record(uuid,uuid,text,text)'::regprocedure
);
