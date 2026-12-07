# Implementation checklist

This checklist separates code present in the workspace from behavior verified by running it.

## Delivered in code

- [x] Independent stores, branches, memberships, role catalog, per-user permission overrides, and branch access.
- [x] Platform owner separated from store roles, with platform audit and server-gated store/settings controls.
- [x] Tenant foreign keys, indexes, RLS policies, checked RPCs, fixed function search paths, and revocation of legacy write RPCs.
- [x] Payments cannot associate a sale or purchase from another branch or a different customer/supplier; composite foreign keys enforce branch consistency.
- [x] Store signup provisioning and local user/store/branch Hive partitions.
- [x] Tenant-tagged offline operations, retry-safe identifiers, and server-side idempotency for stock, sales, purchases, cash adjustments, and sale and supplier returns.
- [x] Branch stock movement records and branch cash ledger, with atomic payment and expense tombstones linked to one opposite-direction reversal; invoice-linked payments cannot be removed after their collection has funded a return.
- [x] Branch-scoped staff, branch, invitation, membership, and permission reads and management checks in RLS and RPCs; store-wide audit rows are hidden from branch-scoped members because they lack a branch key.
- [x] Legacy `products.stock_quantity` retained for compatibility but excluded from authenticated insert/update column grants.
- [x] Existing catalog, sales, purchases, supplier returns, customers, suppliers, payments, expenses, reports, invoice PDFs, and Arabic RTL application flows.
- [x] Staff/branch/invitation management, platform administration UI, branch cash UI, and sale-return UI.
- [x] Local Supabase configuration and 115 pgTAP isolation, branch-scope, audit-scope, stock-ACL, cash-balance, reversal, and post-return payment-deletion assertions.
- [x] Local setup, reset, test, shutdown, secret, and legacy migration guidance.

## Verified by execution

- [x] Flutter static analysis: `flutter analyze --no-pub` passed with no issues.
- [x] Full Flutter test suite: `flutter test --reporter compact --no-pub` passed all 308 tests. The SQL source-contract suite passed all 19 tests.
- [x] Dart formatting completed for changed Dart sources.
- [ ] PostgreSQL migration application and all 115 pgTAP runtime assertions: not run; Supabase CLI, Docker, and PostgreSQL server/client tools are missing. The latest migration and tests have only been reviewed statically.
- [ ] Live local Supabase auth/RLS/RPC integration: not run.
- [ ] Android/web release builds and responsive-device checks: not run.

## Remaining product scope

- [ ] A general double-entry accounting journal/chart of accounts. The cash ledger and existing invoice/payment totals do not provide this.
- [ ] Apply all 14 migrations to a disposable local Supabase database and fix any PostgreSQL runtime failures before considering production deployment.
- [ ] Exercise concurrent duplicate payment/expense tombstones against local PostgreSQL; the trigger row lock and unique reversal link are implemented, but runtime concurrency has not been exercised.
- [ ] Two-user/two-store integration scenarios against local PostgreSQL, including cross-store reads, writes, branch grants, and idempotent retries.
