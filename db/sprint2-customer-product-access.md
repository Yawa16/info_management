# Sprint 2: Customers, Products, and Price History

The repository uses PostgreSQL. Supabase is only a hosted PostgreSQL
development option; this migration does not use Supabase-specific database
features. The guide sections 3.3 and 3.4 were not present in the repository,
so this implementation follows the Sprint 2 requirements in the task and the
existing schema and guide-based seed data.

## Assumptions

- The trusted backend starts each request transaction by setting
  `app.current_user` to the authenticated user's email, as documented for
  Task 6. Do not accept that identity from browser input.
- Application roles and grants are resolved through `app_user`,
  `v_user_effective_rights`, and the existing permission codes. Superadmin
  retains its existing implicit rights; Admin and User require explicit
  grants for writes.
- A current price is the newest Active `PRICEHIST` entry with `eff_date` on
  or before `CURRENT_DATE`. Future-dated and Inactive history is not current.

## Database behavior

Migration `007_customer_product_access.sql` adds the customer/product access
policies, action-right checks, role-filtered read views, and guards against
physical `DELETE` and `TRUNCATE`. It supports both the canonical migration
columns and the legacy development names (`prodcode`, `effdate`, `unitprice`,
and `is_deleted`) without renaming columns used by existing foreign keys,
views, or audit triggers. Where legacy Product or PRICEHIST tables lack
`status`, it adds the column and backfills it from `is_deleted`; future changes
keep those fields synchronized. Existing audit triggers continue to record
changes and write the `stamp` value.

The read views intentionally have separate projections:

| View | Rows | Columns |
| --- | --- | --- |
| `v_customer_admin` | All rows for Admin/Superadmin | Customer fields, `status`, `stamp` |
| `v_customer_user` | Active rows for User | Customer fields only |
| `v_product_admin` | All rows for Admin/Superadmin | Product fields, derived `current_price`, `status`, `stamp` |
| `v_product_user` | Active rows for User | Product fields and derived `current_price` |
| `v_pricehist_admin` | All rows for Admin/Superadmin | Price history, `status`, `stamp` |
| `v_pricehist_user` | Active rows for User | Price history only |

The base tables also have RLS policies, so User row filtering is enforced in
PostgreSQL rather than by a page. an existing `hope_app` or Supabase `authenticated` role receives only the
customer/product/price-history columns without `status` or `stamp`, the
specific insert/update columns required for soft-delete operations, and the
six views. The migration does not create database roles; provision the
application login separately and keep its credentials server-only.

## S2-DBA-01 view mapping

| View | Who uses it | Columns shown |
| --- | --- | --- |
| `v_customer_active` | User | `cust_no`, `cust_name`, `address`, `pay_terms` |
| `v_customer_admin` | Admin / Superadmin | `cust_no`, `cust_name`, `address`, `pay_terms`, `status`, `stamp` |
| `v_product_active` | User | `prod_code`, `description`, `unit`, derived `current_price` |
| `v_product_admin` | Admin / Superadmin | `prod_code`, `description`, `unit`, derived `current_price`, `status`, `stamp` |
| `v_customer_status_counts` | Admin / Superadmin | `status_filter`, `row_count` |
| `v_product_status_counts` | Admin / Superadmin | `status_filter`, `row_count` |

Do not grant end users direct database credentials. A PostgreSQL custom
setting is trusted only because the private backend sets it after
authentication. Never let a browser choose the view role or transaction
identity.

## S2-DBA-04 delete and restore rules

The approved rules are enforced by migration
`20261204000000_s2_dba_04_child_delete_checks.sql`. They apply to direct SQL status
updates as well as backend RPCs, so hiding a Delete/Restore button is not a
security control.

| Rule | Decision | Database behavior |
| --- | --- | --- |
| R1: Customer has Active SALES | Block delete | Raises SQLSTATE `P0401`; the message includes the active-sale count. |
| R2: Customer has only Inactive SALES or no SALES | Allow delete | The Customer status changes only; linked history remains. |
| R3: Product has Active SALESDETAIL lines | Block delete | Raises SQLSTATE `P0402`; the message includes the active-line count. |
| R4: Product has only PRICEHIST rows | Allow delete | Price rows and their statuses are unchanged. Restoring the Product changes only Product status; it does not restore or cascade to prices. |
| R5: Child restore has an inactive parent | Block restore | SALES requires an Active Customer; SALESDETAIL requires an Active SALES row and Product; PRICEHIST requires an Active Product; PAYMENT requires an Active SALES row. Restoring a parent never restores children automatically. |
| R6: Physical DELETE or TRUNCATE | Block | Customer, Product, PRICEHIST, SALES, SALESDETAIL, and PAYMENT are protected by database triggers. |

`count_customer_children(p_cust_no)` returns the number of Active SALES that
block a Customer delete. `count_product_children(p_prod_code)` returns one row
with `active_salesdetail_lines` (blocking) and `active_price_rows`
(non-blocking, preserved history). Both helpers are read-only, require the
matching delete right, and are intended for the backend/UI confirmation flow;
the status-transition triggers remain authoritative.

The backend should map `P0401` and `P0402` to friendly delete messages and
`P0403` to a restore message. The helper counts are advisory: the database
checks the same rules again during the write to cover changes between the
confirmation dialog and the request. The triggers use the existing
transaction-local `app.current_user` audit context; successful transitions
continue to write `DELETED`/`RESTORED` stamps and audit-log rows.

### Verification

After the migration is applied to a development database, run:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s2_dba_04.sql
```

The script prints PASS/FAIL for the C-004 delete/restore, C-001 and P-001
blocking checks, the price-only Product rule, all four child-restore
relationships, physical DELETE/TRUNCATE protection, helper counts, audit
identity, and unchanged sale totals. It runs in one transaction, rolls back
all fixtures and audit entries, and exits non-zero if any assertion fails.
Expected guide totals are T-001 `234.50`, T-002 `140.00`, T-003 `510.00`,
and Active-sales total `884.50`.

### Guide gap and server responsibility

The guide’s User views may show Delete buttons, but the server must refuse a
delete when R1 or R3 applies and must refuse any restore disallowed by R5.
The UI helper counts may improve the confirmation message but cannot
authorize or guarantee the write. Physical deletes must not be exposed as an
application operation.

### Migration-history prerequisite

This feature branch is based on the audited DB-Admin line. It carries the
exact S2-DBA-02 and S2-DBA-03 migration files (`009` and `010`) from their
separate feature line because both filenames are already recorded in the
shared development database. The files are included unchanged so the
migration runner can verify the existing ledger; do not bypass checksum or
missing-file checks, and do not manually alter `schema_migrations`.

Fifteen additional applied migration sources were restored with hashes
verified against the database ledger, including
`20261129241000_product_price_legacy_active_guards.sql`.

The latest read-only `db:status` preflight against Hope ERP Development still
fails safely: the applied source for
`20261123100000_product_soft_delete.sql` has a checksum mismatch, and the
applied file `20261129250000_customer_manual_number.sql` is missing locally.
The exact historical source files could not be recovered from the available
repository refs or the database. Supabase's `pg_stat_statements` retained the
`create_customer_form` and `save_customer_form` function statements, which
provide their SQL definitions but not the original migration's comments,
formatting, or exact file bytes. A separate forward-only migration,
`20261203235900_customer_manual_number_replacement.sql`, reasserts the live
customer form functions and their deployed validation behavior. It does not
replace the missing historical file in the ledger, and is also unapplied.
The recorded checksum for
`20261123100000_product_soft_delete.sql` is 63 characters, rather than a
valid 64-character SHA-256 checksum; the matching Git source is available but
the checksum mismatch remains unresolved. Migrations `007_customer_product_access.sql` and
`008_customer_product_active_views.sql` are pending in that database.
The forward-only Product replacement
`20261204010000_product_soft_delete_replacement.sql` reasserts the live
`soft_delete_product` and `restore_product` RPC behavior without modifying
the mismatched historical ledger checksum. It is also unapplied.
The runner remains blocked; do not run `db:migrate` or execute either new
migration through the SQL Editor until the historical mismatch/missing-source
issue is reconciled and the pending migrations are reviewed.

The customer-number replacement verifier is rollback-only and should be run
with `psql -v ON_ERROR_STOP=1` after its migration is approved and applied:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_customer_manual_number_replacement.sql
```

### Task 4 files and commands

Added:

- `db/migrations/009_s2_dba_02_price_as_of.sql` (restored unchanged)
- `db/migrations/010_s2_dba_03_validation_constraints.sql` (restored unchanged)
- `db/migrations/20261129241000_product_price_legacy_active_guards.sql` (restored unchanged)
- `db/migrations/20261203235900_customer_manual_number_replacement.sql`
- `db/migrations/20261204000000_s2_dba_04_child_delete_checks.sql`
- `db/migrations/20261204010000_product_soft_delete_replacement.sql`
- `db/verification/verify_customer_manual_number_replacement.sql`
- `db/verification/verify_s2_dba_04.sql`

Updated:

- `db/sprint2-customer-product-access.md`
- `db/README.md`

After the migration-history preflight is resolved and `db:status` succeeds,
apply and verify only against the approved development database:

```powershell
npm.cmd run db:status
npm.cmd run db:migrate
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s2_dba_04.sql
```

Do not run these commands against the current shared development database
until the prerequisite above is resolved.

Migration changes are forward-only. For a disposable development database,
use the guarded `db:reset` workflow and rerun all migrations; never run reset
or manually reverse this migration on the shared database. The verification
script explicitly rolls back its changes.

Suggested commit:

```text
feat(db): enforce customer and product child delete rules
```

## Files and commands

Files created/changed:

- `db/migrations/007_customer_product_access.sql`
- `db/scripts/verify-customer-product-access.js`
- `db/verification/verify_customer_product_access.sql`
- `db/sprint2-customer-product-access.md`
- `db/README.md`
- `.env.example`
- `package.json`

From the repository root, using the private development `DATABASE_URL`:

```powershell
npm.cmd run db:status
npm.cmd run db:migrate
$env:ALLOW_SPRINT2_TEST = 'true'
npm.cmd run db:verify-sprint2
Remove-Item Env:\ALLOW_SPRINT2_TEST
```

Apply migrations only to the approved development database, never production.
The verification requires an active, approved, unblocked Superadmin and User
application identity, created through the normal development onboarding flow.
It prints one `PASS:` line for each case and rolls back the migration if
pending, plus all temporary test rows. A failed assertion exits non-zero.
The runner checks `DEV_DATABASE_NAME`, the development host allowlist, and the
explicit `ALLOW_SPRINT2_TEST=true` opt-in.

The SQL file can also be run directly with psql after migration 007 is
applied:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_customer_product_access.sql
```

Expected verification results on a development database with the guide sample
seed and active approved test identities:

```text
PASS: active approved Superadmin and User test identities exist
PASS: User-facing views omit Status and Stamp columns
PASS: Admin-facing views include Status and Stamp columns
PASS: RLS is enabled and customer/product/price-history policies are installed
PASS: hope_app cannot select Status or Stamp from base tables
PASS: Admin view returns all five guide customers including inactive C-004
PASS: Admin view returns all five guide products including inactive P-004
PASS: User views return only Active guide customers
PASS: User views return only Active guide products
PASS: P-003 current price is derived as 28.00 and P-004 has no current price
PASS: T-001, T-002, and T-003 totals remain 234.50, 140.00, and 510.00
PASS: sum of Active sales remains 884.50
PASS: active CUSTOMER_ADD right exists for the blocked-user guard test
PASS: blocked users cannot retain customer/product write authorization
PASS: soft delete sets Inactive and records DELETED audit action
PASS: physical DELETE is rejected
PASS: TRUNCATE is rejected
PASS: Sprint 2 verification completed; 007_customer_product_access.sql and all test writes were rolled back.
```

Migration 007 does not change product codes, prices, sales, or totals. Legacy
status backfill only maps `is_deleted` to its equivalent `status`. For a concise independent
read-only count/total report, also run:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_hope_sample_data.sql
```

Expected sample totals are T-001 `234.50`, T-002 `140.00`, T-003 `510.00`,
and Active-sales total `884.50`; P-003 current price is `28.00`, and P-004
has no current price.

## Rollback in development

Migrations are forward-only; never edit an applied migration or run a down
migration on a shared database. For a disposable development database only,
the existing guarded `db:reset` workflow recreates the schema and reapplies
the checked-in migrations. Review its target and confirmation prompts
carefully. Do not reset a shared team database. The verification SQL itself
ends with `ROLLBACK` and leaves no fixtures.

## Current environment validation status

A read-only `db:status` check confirms migrations `009` and `010` and the
restored historical sources match the Hope ERP Development ledger, but the
two unresolved files and pending migrations described above still block the
migration runner. The S2-DBA-04 migration has not been applied, and its
rollback-only verification has not been run. Do not edit or bypass an applied
checksum or missing-file check.

Suggested commit message:

```text
feat(db): add customer and product access policies
```
