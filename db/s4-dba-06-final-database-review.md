# S4-DBA-06: Final database review

## Review scope

The final schema review checks required public tables and RLS flags,
security-invoker sales and report views, key sales indexes and constraints,
and the access contract for audit and Sales status functions. The Task 6
migration adds a payment-to-sale lookup index only when no valid index already
starts with the payment sale-number column.

Run the final catalog check and its environment guards on an allowlisted
non-production Development database:

```powershell
npm.cmd run db:verify-s4-dba-06
npm.cmd run db:test-s4-dba-06-guard
```

The verifier uses a read-only transaction and refuses Production, an
unexpected database name, and a host outside the Development allowlist. The
task verifiers provide detailed calculation and filter checks for payment
balances, all seven report queries, audit filters/pagination, and Sales
delete/restore behavior.

## Clean scratch rebuild

[`db/baselines/hope_erp_development_schema_snapshot.sql`](./baselines/hope_erp_development_schema_snapshot.sql)
is a schema-and-ACL-only snapshot exported from the configured Development
project. It contains no table rows or migration ledger, excludes Supabase's
managed `auth` schema, and explicitly creates the `pg_trgm` extension.
`db:bootstrap-scratch` imports it only into an empty, explicitly allowlisted
Development scratch database, records its checksum and migration cutoff, and
then applies the numbered migrations after that cutoff. This is a
snapshot-based recovery path, not a replay of every historical SQL file. Do
not apply it to shared Development or Production.

1. Provision a disposable Development database whose actual database name
   contains `scratch`. It must have the Supabase roles `anon`, `authenticated`,
   `service_role`, and `supabase_admin`, plus `auth.users`, `auth.uid()`, and
   `auth.role()`. A local PostgreSQL test cluster must provide equivalent
   scratch-only roles and Auth objects before bootstrap. Do not copy real Auth
   users or production data.
2. Keep credentials in an ignored `.env.local` file. Set the exact scratch
   database name in both `DEV_DATABASE_NAME` and `SCRATCH_DATABASE_NAME`,
   and allowlist its exact host in `DEV_ALLOWED_HOSTS`. Use TLS for hosted
   PostgreSQL. Plaintext is accepted only for loopback scratch databases.
   Never commit connection details.

   ```dotenv
   NODE_ENV=development
   DATABASE_URL=postgresql://<db-user>:<password>@<host>:5432/hope_erp_scratch
   DATABASE_SSL=true
   DEV_DATABASE_NAME=hope_erp_scratch
   DEV_ALLOWED_HOSTS=<exact-host>
   SCRATCH_DATABASE_NAME=hope_erp_scratch
   ```

3. Install locked dependencies and run the one-time, scratch-only bootstrap.
   It refuses a non-scratch name, non-allowlisted host, populated public
   schema, non-empty migration ledger, missing Supabase roles/Auth objects,
   or remote PostgreSQL without TLS.

   ```powershell
   npm.cmd ci
   $env:ALLOW_CLEAN_BASELINE_BOOTSTRAP = "true"
   npm.cmd run db:bootstrap-scratch
   Remove-Item Env:\ALLOW_CLEAN_BASELINE_BOOTSTRAP
   npm.cmd run db:status
   ```

   The baseline marker covers migration files through
   `20261210100100_hr_display_codes_replacement.sql`. The runner then applies
   and records all later numbered migrations transactionally. `db:status`
   must show the exact baseline checksum, the expected cutoff, and no pending
   or checksum-mismatched migrations. Do not use `db:reset` for this procedure.
4. Run the S4 task verifiers and final schema check. The audit verifier needs
   local fixtures for an active Superadmin, another user, and audit events;
   create test fixtures only in the disposable scratch database.

The original historical chain cannot be replayed as-is: some legacy Customer
and Product migrations expect columns that differ from the normalized base
schema, and the original Customer manual-number and HR display-code migration
sources are unavailable. The checked-in schema-and-ACL snapshot is the
reproducible, data-free bootstrap for this recovery path; it does not invent
the missing source files or claim that each historical migration was
re-executed. The separate `supabase/migrations` stream is not applied by
`db:bootstrap-scratch`; apply and verify it through the approved Supabase
workflow when a target requires that stream. In particular, Task 7's
`user_rights` migration depends on the DB Admin `rights` catalogue and
`audit_log` migration.

## Backup and restore

The guarded `db:backup` and `db:restore` helpers use PostgreSQL custom format,
keep connection details out of command arguments and output, create an ignored
manifest with table row counts and RLS flags, preserve public-object ACLs, and
restrict restore to a separately named and explicitly confirmed Development
scratch database.

```powershell
npm.cmd run db:backup
npm.cmd run db:restore -- db/backups/<timestamped-file>.dump
```

The restore target must be separate from the source database and
Development-allowlisted, with `SCRATCH_DATABASE_NAME` and
`RESTORE_CONFIRM_DATABASE` set to its exact name. It must provide
`auth.users`, `auth.uid()`, `auth.role()`, and only the Auth identities
referenced by test rows; the archive excludes the managed `auth` schema.
Restore compares every public table name and row count with the manifest and
confirms RLS remains enabled. Never restore to Production or commit files
from `db/backups/`.

For hosted databases, use TLS; the scripts default to `sslmode=require` and
support CA verification through `DATABASE_SSL_CA_CERT`. Plaintext is allowed
only for loopback scratch databases. Install PostgreSQL client tools
(`pg_dump` and `pg_restore`) and ensure they are on `PATH`.

## Verification record

On 2026-12-10, the clean bootstrap completed on an isolated PostgreSQL 18
loopback scratch database. The schema-and-ACL snapshot imported
transactionally; the baseline marker covered the configured historical
cutoff; S4-DBA-02 through S4-DBA-06 migrations were applied and recorded.
`db:status` showed no pending or checksum-mismatched numbered migrations.

All five S4 verifiers passed against that scratch database. The report
verifier executed all seven report queries; the audit verifier checked RLS,
filters, ordering, pagination, and output fields; the Task 6 verifier passed
its final catalog and server-only function access contract. Migration
reconciliation (20 tests), S4-DBA-04/05/06 guards, backup/restore tests (12),
and seed safety tests passed.

A custom-format backup from the rebuilt scratch database was restored to a
separate loopback scratch database after adding only the required test Auth
identities. The restore helper verified all 29 public table names and row
counts and confirmed RLS remained enabled; the post-restore Task 6 verifier
also passed. PostgreSQL client tools were version 18. No shared Development
or Production database or data was changed.

This verifies the checked-in snapshot-based bootstrap, the numbered
post-cutoff migrations, the S4 schema/query contracts, and scratch
backup/restore. It does not claim that unavailable legacy SQL sources or the
separate `supabase/migrations` stream were replayed.
