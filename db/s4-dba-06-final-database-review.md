# S4-DBA-06: Final database review

## Review scope

The final schema review checks the required public tables and RLS flags,
security-invoker sales and report views, key sales indexes and constraints,
and the access contract for the audit and Sales status functions. It does not
change application data. Its single forward migration adds an index for
payment-to-sale lookups only when no valid index already starts with the
payment sale-number column; it does not duplicate the base schema's equivalent
index.

Run the review only after the required migrations from S2-DBA-02 and
S4-DBA-01 through S4-DBA-06 have been integrated and applied to the intended
non-production database:

```powershell
npm.cmd run db:verify-s4-dba-06
npm.cmd run db:test-s4-dba-06-guard
```

The verifier requires the configured Development database allowlist and runs
the catalog assertions in a read-only transaction. It refuses Production,
an unexpected database name, and a host outside the allowlist. The individual
S4 task verifiers remain the source of detailed calculation and filter tests:
payment balances, all seven report queries, audit filters/pagination, and
Sales delete/restore behavior.

## Clean rebuild procedure

Use a new, disposable Development Supabase project or isolated local database
with the Supabase Auth objects required by the migrations. Do not reset a
shared Development database and never use Production for this test.

1. Provision a separate disposable Development database. Its actual database
   name must contain `scratch`; never use Production or the shared Development
   database as the rebuild target.
2. Keep its connection details in an ignored `.env.local` at the Task 6
   worktree root; do not paste or commit credentials. Set `DATABASE_URL` to
   this database; set `NODE_ENV=development`, `DEV_DATABASE_NAME`,
   `SCRATCH_DATABASE_NAME`, and `RESTORE_CONFIRM_DATABASE` to its exact name,
   and `DEV_ALLOWED_HOSTS` to its exact host. Keep `DATABASE_SSL=true` for
   hosted PostgreSQL.
   The database name in the connection URL must contain `scratch`; a project
   label alone is not enough.

   ```dotenv
   NODE_ENV=development
   DATABASE_URL=postgresql://<db-user>:<password>@<host>:5432/hope_erp_scratch
   DATABASE_SSL=true
   DEV_DATABASE_NAME=hope_erp_scratch
   DEV_ALLOWED_HOSTS=<exact-host>
   SCRATCH_DATABASE_NAME=hope_erp_scratch
   RESTORE_CONFIRM_DATABASE=hope_erp_scratch
   ALLOW_FRESH_BOOTSTRAP_REPLACEMENTS=true
   ```

   Replace the placeholders only in the ignored local file. For backup/restore,
   provision a second scratch database and point `DATABASE_URL` to that target
   only when performing the restore.
3. For the first clean migration run only, set
   `ALLOW_FRESH_BOOTSTRAP_REPLACEMENTS=true`. The runner accepts it only when
   the migration ledger is empty, the target name matches both development
   and scratch settings, and its host is allowlisted.
4. Install the locked dependencies and inspect the database migration ledger:

   ```powershell
   npm.cmd ci
   npm.cmd run db:status
   ```

5. Apply the numbered `db/migrations` files with the repository runner, then
   inspect the ledger again:

   ```powershell
   npm.cmd run db:migrate
   npm.cmd run db:status
   ```

   The project also has a separate `supabase/migrations` stream. Apply those
   files in their documented dependency order using the approved Supabase
   workflow described in the root README; `db:migrate` does not apply them.
   In particular, the Task 7 `user_rights` migration requires the DB Admin's
   `rights` catalogue and `audit_log` migration to be present.

6. Run the task-specific verifiers and the final schema check. Do not seed
   sample data into a shared database solely to satisfy a test.

The migration runner applies each file transactionally and records its
checksum. A clean rebuild is successful only when every required migration
source from both streams is present, all files apply in dependency order, and
the final ledger has no pending or checksum-mismatched entries. The exact
two-stream rebuild has not yet been exercised on an isolated scratch project;
the instructions above are not evidence that a clean rebuild has passed.

The exact original SQL files `20261129250000_customer_manual_number.sql` and
`20261208002000_hr_display_codes.sql` could not be recovered. An explicitly
approved `bootstrap_replacement` policy permits a clean build to proceed only
with the pinned forward replacements and the one-time scratch opt-in above.
It does not fabricate the historical files or insert their checksums into the
ledger. Existing databases still require the recorded original checksum or
the exact replacement to be applied. The migration and rebuild tests pass,
but a clean database rebuild remains unverified until the disposable target
is provisioned and the full migration stream is run.

## Backup and restore

Use the repository's guarded `db:backup` and `db:restore` helpers from
S3-DBA-06 after that prerequisite is integrated. They use PostgreSQL custom
format, keep connection details out of command arguments/output, create an
ignored backup manifest with table row counts and RLS flags, and restrict
restore to a separately named and explicitly confirmed Development scratch
database.

```powershell
npm.cmd run db:backup
npm.cmd run db:restore -- db/backups/<timestamped-file>.dump
```

The restore target must be separate from the source database, must be
Development-allowlisted, and must provide the Supabase Auth objects referenced
by public foreign keys. After restore, compare all public table row counts
with the manifest and confirm RLS remains enabled. Never restore to Production
or commit files from `db/backups/`.

## Verification record

The rollback-only Development verifiers for S4-DBA-02, S4-DBA-03,
S4-DBA-04, and S4-DBA-05 passed on 2026-12-10. S4-DBA-03 executed all seven
report queries; S4-DBA-04 verified filters, RLS, ordering, pagination, and
output fields. Each verifier rolled back its migration and test changes.

On 2026-12-10, the S4-DBA-02 through S4-DBA-06 migrations and schema
assertions were also run together in one rollback-only Development
transaction. The payment, report, audit, delete/restore, RLS, view, key,
index, and function-contract checks passed, and the transaction was rolled
back. The existing Development schema lacked an index beginning with the
payment sale-number column; the Task 6 migration supplied it inside that
transaction. This confirms the S4 migration interactions on the existing
Development schema; it is not a clean rebuild.

The separate S3-DBA-06 backup procedure was previously exercised against
Development and a distinct scratch database: the custom-format archive was
readable, two scratch restores matched row counts for all 29 public tables,
and RLS remained enabled. That backup predates the S4 migrations.

The clean rebuild of the fully integrated Sprint 4 migration chain still
requires the prerequisite branches to be integrated and a separate scratch
database connection to be configured locally. No Production database or
data was changed for this review.
