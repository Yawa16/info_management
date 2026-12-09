# S3-DBA-02: Job history validation

Migration `20261209092000_s3_dba_02_job_history_validation.sql` adds a partial
unique index so an employee can have at most one active job-history row for an
effective date. Inactive/soft-deleted rows are excluded, so they do not prevent
a replacement row; restoring an inactive row that conflicts with an active
row is rejected.

The migration supports the deployed legacy columns (`empno`, `jobcode`,
`effdate`, `deptcode`, `is_deleted`) and the normalized names in the base
schema. It checks for duplicate active employee/effective-date pairs before
creating the index and raises an exception listing any conflicts. It does not
delete or rewrite existing rows. It also verifies or adds the effective-date
`NOT NULL`, nonnegative salary check, and employee/job/department foreign keys.
Missing constraints are validated against existing data; any violations stop
the migration. Row Level Security must already be enabled and is not disabled
or replaced.

A `BEFORE INSERT OR UPDATE` trigger returns the clear database validation
message `An active job-history entry already exists for this employee and
effective date.` for duplicate submissions and conflicting restores. A
transaction-scoped advisory lock serializes checks for the same employee/date;
the unique index remains the final integrity guard.

## Development precheck

The approved Development database was queried read-only before preparing this
migration. At that time, there were **0 active duplicate employee/effective-date
pairs**. The deployed table uses `empno`, `effdate`, and `is_deleted`;
`effdate` is `NOT NULL`, the salary check rejects negative values, all three
foreign keys exist, and RLS is enabled. The deployed `salary` column is nullable;
the task requires nonnegative values but does not require salary to be present.
Repeat the duplicate query immediately before applying the migration.

For the currently deployed Development column names, the read-only precheck is:

```sql
SELECT empno, effdate, COUNT(*) AS active_rows
FROM public.jobhistory
WHERE is_deleted IS FALSE
GROUP BY empno, effdate
HAVING COUNT(*) > 1
ORDER BY empno, effdate;
```

## Verification

`db/verification/verify_s3_dba_02.sql` runs in a transaction and rolls back its
temporary test rows. It verifies duplicate-active rejection and the exact clear
database message, allowing a new active row when an older row is soft-deleted,
refusal to restore a conflicting row, required effective date, nonnegative
salary, all three foreign keys, and RLS. The migration and verification script
passed together in a rollback-only transaction on the approved Development
database; the index and test rows were rolled back and no persistent database
changes were made.

Application UI rendering remains outside the DB Admin task. Keep this branch
Draft until PR #180 is merged; then retarget this PR to `main` and request review.
