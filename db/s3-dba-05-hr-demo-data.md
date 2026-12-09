# S3-DBA-05: HR demo data

## Development preflight

The Development database had 8 departments, 15 jobs, 32 employees, and 54
job-history rows. None of the requested `D-001` through `D-004`, `J-001`
through `J-004`, or `E-001` through `E-004` keys existed, so the fictional
fixtures do not overwrite existing HR rows.

The deployed legacy schema used `department.deptcode VARCHAR(3)`,
`job.jobcode VARCHAR(4)`, and `jobhistory` key columns of `VARCHAR(4)`.
That cannot store the task's required five-character department/job codes.
PostgreSQL views depend on these columns, so the migration captures and
recreates the affected view dependency chain around the type changes. It
preserves each view's definition, owner, options, grants, and comments, and
the rollback-only verifier compares that metadata before and after. The
migration widens only undersized legacy columns to `VARCHAR(5)`; canonical
schema columns already wide enough are left unchanged. No existing records,
foreign keys, or RLS settings are changed.

Before rollout, the read-only preflight found the S3-DBA-04 migration
recorded in Development, but not the S3-DBA-02 or S3-DBA-03 migration records;
`profiles.empno` was also absent. The HR seed itself uses distinct
employee/effective-date pairs, inserts no account links, and does not modify
user accounts, roles, or rights. Prerequisite migrations are applied
separately from the seed.

Development's migration history also contains applied migration filenames
missing from this worktree and two applied checksums that differ from their
local files. Exact sources were found for many entries in other worktrees, but
four applied migration files and the applied version of
`20261123100000_product_soft_delete.sql` could not be recovered from Git
history or active worktrees. The normal migration runner therefore still
refuses to proceed.

On 2026-12-09, a guarded Development-only transaction applied S3-DBA-02,
S3-DBA-03, and S3-DBA-05 using their exact migration sources and recorded
their SHA-256 checksums without changing or deleting historical ledger rows.
The rollback-only DBA-02/03 tests and Task 5 verification passed before the
transaction committed. The four demo departments, four jobs, four employees,
and four job-history rows are now persisted. All seven profiles still have an
empty `empno`; no employee links were guessed, and account roles and rights
were unchanged. The global migration history remains unreconciled, so the
standard `db:migrate` command must not be used until its missing sources and
checksum mismatches are resolved.

## Seed contents

`db/seeds/001_s3_dba_05_hr_demo_data.sql` inserts departments and jobs first,
then employees, then job history. It contains only fictional Hope guide
examples:

- Active departments D-001 Engineering, D-002 Sales, D-003 Human Resources;
  inactive D-004 Finance.
- Active jobs J-001 Software Engineer, J-002 Sales Manager, J-003 HR
  Specialist; inactive J-004 Accountant.
- Employees E-001 through E-004. E-004 has a separation date and a separate
  inactive/soft-delete state.
- Two E-001 history rows (2020-03-01 at 45,000 and 2023-01-01 at 52,000),
  plus one plausible row each for active employees E-002 and E-003.

The seed supports both canonical `status` columns and legacy boolean
`is_deleted` columns. It uses `ON CONFLICT DO NOTHING`, then checks that
existing keys match the expected fictional fixture instead of overwriting
conflicting data. Inactive demo rows are inserted as active and then soft
deleted so the application's existing audit triggers produce accurate
`DELETED` latest-action stamps. It sets the transaction-local audit actor to
`system` for deterministic seed stamps and checks for existing job-history
keys before inserting, so the S3-DBA-02 duplicate guard does not reject a
second idempotent seed run.

## Development-only guard and verification

`npm run db:seed` refuses `NODE_ENV=production`, requires the database name
to match `DEV_DATABASE_NAME`, and requires the host to be localhost or an
exact `DEV_ALLOWED_HOSTS` entry. The required migrations are now installed
in Development. To verify and rerun the idempotent seed, run:

```text
npm run db:verify-s3-dba-05
npm run db:seed
npm run db:seed
```

The verifier applies the code-width migration and seed twice inside a
transaction, checks expected values, RLS, foreign keys, and unique active
employee/effective-date pairs, fingerprints account/role/rights tables to
confirm they are unchanged, then rolls everything back. It also checks that
public view definitions, options, ownership, comments, and grants survive
the migration. The required migrations and fixtures are already persisted in
Development; rerun the verification and seed commands as needed. Do not run
`db:migrate` until the historical migration sources and checksums are
reconciled. Never run these commands against Production.
