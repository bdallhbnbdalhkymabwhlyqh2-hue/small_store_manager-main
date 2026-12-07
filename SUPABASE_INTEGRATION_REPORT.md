# Supabase and tenant implementation report

## Implemented

- Added an ordered local migration chain in `supabase/migrations/`. The first migration preserves the former single-store baseline. Later migrations add stores, branches, memberships, branch grants, role and individual permissions, tenant scoped business rows, composite tenant foreign keys, branch inventory, stock movements, and store audit records. Invoice payments are constrained to the same branch and customer or supplier as their invoice.
- Added platform-owner-only controls for store status and platform settings. Platform privileges are held in a separate table and are not inherited by store memberships. Store and staff administration, invitations, permission overrides, branch scoping, and server-side delegation boundaries are implemented through checked RPCs.
- Enabled RLS on tenant and management tables. Client-facing write RPCs use a fixed empty `search_path`, validate the authenticated member, permission, and branch on the server, and keep multi-row business updates transactional. The former unscoped write RPCs are revoked. Legacy nonempty business data causes the tenant migration to fail closed pending an explicit owner mapping.
- Store signup provisions one store, its main branch, and the creator's owner membership. A user's local Hive data and pending queue are partitioned by user, store, and branch. Pending operations retain their original scope; unbound legacy work is never replayed into a selected tenant.
- Product, stock adjustment, sale, purchase, payment, expense, and soft-delete synchronization uses the tenant API. Sale and purchase stock changes and cash entries are made in the same database transaction as their source records.
- Added a per-branch cash account and append-only cash movement ledger, with idempotent offline deposits/withdrawals, insufficient-balance rejection, and cash history UI.
- Added `20261013000100_review_fixes.sql`: payment and expense soft deletion now appends one opposite-direction ledger row in the same transaction, linked to the original entry and constrained to the same cash account. A failed reversal that would make cash negative rolls back the tombstone; a deterministic operation ID, source-row locking, and a unique reversal link make retries idempotent. Invoice-linked payments also cannot be deleted when doing so would make an existing sale or supplier refund exceed collections that remain; invoice locks serialize this check with returns. Sales, purchases, and returns remain non-deletable through the soft-delete RPC.
- Restricted delegated staff administration to members whose entire branch grant is inside the acting manager's scope. Branch archive checks the target branch and serializes competing archives; branch creation requires store-wide branch scope. Branch, membership, grant, override, invitation, and audit RLS reads now follow the appropriate branch or full-store boundary. Because audit rows have no branch key, branch-scoped members cannot read the store-wide audit log. The staff directory returns branch IDs used by the Flutter editor.
- Restricted authenticated product insert/update grants to catalog metadata columns, so the legacy `products.stock_quantity` column remains readable but cannot be directly written. Inventory RPCs continue to update `branch_inventory` and stock movements.
- Added offline sale returns. The server checks invoice ownership, returned quantities, invoice and line discounts, collected amount, branch stock, cash refund, and idempotency before committing stock, cash, and audit updates together.
- Added offline supplier returns. The server checks received purchase ownership, returned quantities, purchase and line discounts, supplier payments, branch stock, cash availability, and idempotency before committing the refund, stock reversal, cash ledger entry, and audit record together. Return rows are protected by branch-scoped RLS; the purchase return RPC requires `purchases.return`.
- Added Flutter screens for tenant/branch selection, staff and branch management, invitations, platform administration, cash history and adjustment, and sale returns. Existing sales, purchases, inventory, customers, suppliers, payments, expenses, reports, Arabic RTL, and invoice/report PDF flows remain in the app.
- Added 115 pgTAP assertions in `supabase/tests/tenant_isolation.test.sql`, including payment/expense reversal, failed reversal atomicity, post-return payment-deletion rejection, branch-scoped audit reads, manager branch boundaries, direct-read RLS, and legacy stock-column ACL checks. Flutter source-contract tests cover the migration and sync boundaries. Replaced the deployable `supabase/schema.sql` with a deprecation notice so the migration chain is the source of truth.

## Verification completed in this workspace

- Flutter: 3.41.9; Dart: 3.11.5.
- `flutter analyze --no-pub`: completed successfully, no issues found.
- `flutter test test/supabase_schema_test.dart --reporter expanded --no-pub`: passed all 19 source-contract tests.
- `flutter test --reporter compact --no-pub`: passed all 308 tests. These Flutter tests inspect SQL text and application code; they do not execute SQL.
- A Dart formatting pass was run over the changed Dart files.
- Supabase CLI, Docker CLI/Engine, and `psql`: absent. No software was installed and no system setting was changed.
- PostgreSQL migrations and all 115 pgTAP tests were not executed. Supabase CLI, Docker, and PostgreSQL server/client tools are absent. There is no runtime evidence yet that migration 14 applies successfully, that PostgreSQL accepts its SQL, or that the RLS, transaction, and concurrency behavior works at runtime.
- No remote Supabase project was linked, contacted, or modified.

## Remaining verification and operational setup

- Start the local Docker-backed Supabase stack, apply the 14 ordered migrations, and run `supabase test db` when Supabase CLI and Docker are available. Migration 14 is a local, unapplied correction migration.
- Exercise auth signup, invitation acceptance, membership revocation/reactivation, and RLS/RPC behavior against the local stack with two test users and two stores.
- Configure the first platform owner through a trusted local database administrator as described in `README.md`; there is intentionally no client-side self-promotion flow.
- Run the Flutter application against the local Supabase URL and public anon key, then verify the full online and offline sync flow on target phone and desktop layouts.
- Sale and supplier return workflows are implemented. A general double-entry chart of accounts remains out of scope; the cash ledger and existing customer/supplier payment balances do not claim to replace one.
- No backfill is included for payments or expenses already soft-deleted without reversals. This workspace is being prepared before first deployment; if any database has already run the old soft-delete behavior, reconcile its cash ledger separately before applying the correction migration.
- These files are ready for disposable local PostgreSQL runtime testing, not declared production-safe. No migration was applied to a local or remote database during this work.

## Repeatable local database commands

No system PostgreSQL installation is needed when Supabase runs in Docker. From the project root:

```powershell
supabase start
supabase status
supabase test db
```

Stop the local stack and preserve local data:

```powershell
supabase stop
```

Recreate the local database, apply every migration, and rerun the SQL tests (this deletes local database contents):

```powershell
supabase db reset
supabase test db
```

Use only the local URL and anon/publishable key printed by `supabase status` in Flutter. Never put a service-role key or production secret in the app or repository. Do not run `supabase link`, `supabase db push`, or otherwise target a remote project as part of this local workflow.

## Migration boundary

The migration sequence targets a fresh local database. If the former shared schema contains business records, the tenant migration aborts rather than guessing which store owns them. Plan and review an explicit owner mapping before migrating such data. `supabase/schema.sql` is deprecated and must not be applied.
