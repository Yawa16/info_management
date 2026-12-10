# S3-DBA-06: HR indexes and backup/restore

## HR index rationale

The employee list filters `employee_management` by status, orders by employee number, and applies substring `ILIKE` search to employee number, last name, first name, and gender. GIN trigram indexes support the text search columns; B-tree indexes cannot efficiently serve a leading-wildcard search. The migration adds `gender_search` as a text-cast view field and indexes that expression so the complete OR search remains indexable even on the legacy `CHAR` gender column. The returned `gender` field and its display behavior are unchanged. Status indexes support the Employee list and the active job/department option lists used by the Employee form. On the legacy schema, those views derive status from `is_deleted`, so expression indexes match the view expressions.

The job-history employee key is already the leading column of the primary key. The migration rebuilds the S3-DBA-02 active unique employee/effective-date index with the effective-date key descending, preserving its uniqueness rule without creating a duplicate. The current-assignment view orders only by effective date; the unique constraint guarantees there are no active ties, so the selected row is unchanged and the index can satisfy the window ordering. It adds job-code and department-code indexes only if no full B-tree index already leads with the respective foreign-key column. The unique `profiles.empno` constraint already supplies the account-to-employee index; the migration requires it and does not create another.

The migration supports both legacy and normalized HR column names. The base migration specifies RLS on every table; Development had drifted on `payment` and `salesdetail`, so this migration restores those intended flags. It adds no policies and leaves all existing policies unchanged.

## Development migration preflight

The migration runner now reports the Development ledger without missing sources or unrecognized checksum mismatches. Applied SQL files recovered from Git were checked against the ledger. CRLF-only checksum differences are handled explicitly; the malformed 63-character Product soft-delete checksum and unrecoverable historical Customer-number/HR-display-code sources are pinned in `migration-history-reconciliation.json`. Forward replacements reassert the affected deployed behavior without editing or deleting ledger rows. The HR display-code replacement was checked against the live function, trigger, RLS, and mapping state and passed a rollback-only transaction test.

Development already has two applied migrations sharing the `20261208001700` prefix. The runner permits only that exact documented pair and rejects other duplicate numbers. Do not reuse the prefix.

The Task 6 index migration (`20261210100000_s3_dba_06_hr_indexes.sql`) and HR display-code replacement (`20261210100100_hr_display_codes_replacement.sql`) were applied to Development through the guarded migration runner. The ledger reports both as applied with no pending files or unrecognized checksum mismatches. Read-only verification confirmed the required indexes, unchanged HR display mappings and allocator triggers, and RLS enabled on all public base tables. Production was not touched.

## Backup and scratch restore

Prerequisites:

- Install PostgreSQL client tools (`pg_dump` and `pg_restore`) at the same major version as, or newer than, the source server and ensure them on `PATH`. Development runs PostgreSQL 17; the verified backup used PostgreSQL 18.6 clients.
- Set `DATABASE_URL` to the intended Development database. Set `DATABASE_SSL=true`, `NODE_ENV=development`, `DEV_DATABASE_NAME` to the exact database name, and `DEV_ALLOWED_HOSTS` to the exact allowed host.
- Backups include the `public` schema and required `pg_trgm` extension, not platform-managed schemas such as Supabase Auth. Hosted database connections use TLS by default (`sslmode=require`); set `DATABASE_SSL_CA_CERT` to a trusted server CA file to enable certificate and hostname verification (`verify-full` for `pg_dump`/`pg_restore`). Plaintext is permitted only for loopback scratch databases. The scripts do not pass the connection URL on the command line or print credentials.

Create a timestamped custom-format dump and a row-count/RLS manifest:

```powershell
npm.cmd run db:backup
```

The dump and manifest are written under `db/backups/`, which is git-ignored. The backup explicitly includes the `pg_trgm` extension required by public-schema trigram indexes; a schema-only dump does not otherwise include that extension definition. Public-object ACLs are retained along with RLS policies so restores preserve server-only function grants and application-role access. The target must provide the project roles referenced by those ACLs.

The Development backup `postgres_20261209T080836409Z.dump` passed `pg_restore --list` and includes the required `pg_trgm` extension. Its restore was verified twice in a separate Development scratch database: all 29 public tables had matching row counts, and RLS remained enabled. Production was not touched.

To restore, use a separate Development database whose name contains `scratch`. Because public foreign keys and policies reference Supabase Auth, the target must also provide `auth.users`, `auth.uid()`, and `auth.role()`, with IDs referenced by the restored public rows. Use a Development scratch clone with those Auth identities, or provision equivalent test-only references without account credentials or profile data. The verification scratch used only referenced IDs and `created_at` timestamps; it did not copy email addresses, passwords, or user metadata.

Set `DATABASE_URL`, `DEV_DATABASE_NAME`, and `SCRATCH_DATABASE_NAME` to that scratch database, allowlist its exact host in `DEV_ALLOWED_HOSTS`, and set `RESTORE_CONFIRM_DATABASE` to its exact name. Keep `NODE_ENV=development` and `DATABASE_SSL=true`. Then run:

```powershell
npm.cmd run db:restore -- db/backups/<timestamped-file>.dump
```

Restore refuses any target that is not explicitly configured as scratch, is not Development-allowlisted, is Production, or matches the source database recorded in the manifest. For an empty scratch database it drops only the empty default `public` schema and skips cleanup; for a previously restored scratch database it cleans the archived objects first. The archive is scoped to the `public` schema plus the required `pg_trgm` extension, so restore uses the archive contents directly in one transaction. After restore it compares every public table name and row count with the manifest and confirms RLS remains enabled.

Run the local guard tests with:

```powershell
npm.cmd run db:test-backup-restore
npm.cmd run db:test-s3-dba-06-migration
```

The migration test requires a Development `DATABASE_URL`; it applies the migration inside a transaction, verifies index coverage and RLS, then rolls back and confirms the schema is unchanged.

Never point the restore command at Production or the source Development database. Do not commit files from `db/backups/`.
