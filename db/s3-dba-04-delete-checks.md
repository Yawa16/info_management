# S3-DBA-04: Child-record delete checks

## Development precheck

The precheck was read-only and used only the allowlisted Development database.
It found 32 employees (all referenced by job history; 14 also referenced by
sales), 8 departments (all referenced by job history), and 15 jobs (13
referenced by job history). Development had 54 active and 0 inactive
job-history rows.

The job-history foreign keys to employee, department, and job, and the sales
foreign key to employee, were validated, non-deferrable `NO ACTION`
constraints. None cascades; with these non-deferrable constraints, parent
deletes that have children are refused by PostgreSQL.

Development had hard-delete triggers for employee, department, and job, plus
active-history checks on department/job soft deletes. However, the child
checks were not present in the Task 4 branch migrations, and the department/job
status functions do not check for active history themselves. Employee soft
deletion follows S3-DEV-05: `soft_delete_employee` updates only the employee
row, and job history remains unchanged.

RLS was enabled on employee, department, job, and jobhistory, but disabled on
sales. The base schema migration already enables RLS on sales. The new
migration restores that intended state without changing the existing
`sales_active` view.

## Migration

`20261209094000_s3_dba_04_child_delete_checks.sql` makes the behavior
reproducible in source control:

- Keeps RLS enabled on employee, department, job, jobhistory, and sales.
- Reinstalls database triggers that refuse soft deletion of a department or
  job while active job-history rows reference it. Inactive history does not
  block the transition.
- Installs physical DELETE/TRUNCATE guards on employee, department, and job.
- Leaves the non-deferrable, validated foreign keys in place as the final
  referential-integrity check; no cascading actions are introduced.
- Does not add an employee child-row soft-delete guard. S3-DEV-05's employee
  soft delete intentionally preserves job history.

## Verification

`db/verification/verify_s3_dba_04.sql` includes the migration and runs inside
one transaction ending in `ROLLBACK`. It verifies:

- RLS and all four non-cascading FK relationships.
- Employee soft delete/restore leaves the full job-history rows unchanged.
- Department/job soft deletes with active history fail with a clear database
  error.
- Physical deletion of employee, department, and job rows with children is
  refused by the corresponding FK after temporarily isolating the hard-delete
  guard inside a rollback-only subtransaction.
- Childless fixtures can use the supported soft-delete path; hard deletes
  remain blocked by policy, while the FK itself allows deletion without child
  rows when isolated inside the transaction.
- All fixture rows, audit entries, trigger-state changes, and migration
  changes roll back.

Run it with `psql` against the allowlisted Development database; the script
uses `\ir` to include the migration and enables `ON_ERROR_STOP`. It passed
both before and after the migration was applied to Development.

The migration was applied to Development and its checksum was recorded in
`schema_migrations`. The post-apply verification confirmed that fixture/data
counts were unchanged, RLS is enabled on all five affected tables, and the
migration checksum matches. No production database was changed.
