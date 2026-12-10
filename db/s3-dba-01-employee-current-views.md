# S3-DBA-01: Employee current job and department

Migration `20261208001700_s3_dba_01_employee_current_views.sql` adds the
`HR_EMPLOYEE_READ` Human Resources right, HR-table SELECT policies, and two
security-invoker views:

- `v_employee_current_user` shows Users active employees only and omits
  `status`, `stamp`, and salary.
- `v_employee_current_admin` shows Admin/Superadmin employee records with
  `status` and `stamp`; salary is omitted.

Both views preserve employees without an applicable job-history row and use
the latest active row effective on or before `CURRENT_DATE`. Inactive and
future-effective history rows are ignored. Canonical and deployed legacy HR
column names are supported.

The migration also removes anonymous access to the old `employee_active`
view. If the legacy `jobhistory_active` view exists, it is retained for
compatibility but requires `HR_JOB_HISTORY_VIEW`; authenticated base-table
access to the `salary` column is revoked.

Run `db/verification/verify_s3_dba_01.sql` against a disposable development
database to exercise the right, role-specific visibility, effective-date
selection, no-history behavior, salary restriction, and RLS. The script rolls
back its temporary test data and permission changes.
