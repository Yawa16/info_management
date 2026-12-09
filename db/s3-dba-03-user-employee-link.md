# S3-DBA-03: Link application users to employees

## Account table identification

The application uses `public.profiles` as its account table. Authentication
access checks, account creation, and user-management actions query `profiles`
by the Supabase Auth user ID. `public.app_user` and `public.user_rights` belong
to the parallel user-management schema: `app_user` is the legacy account
mirror, while `user_rights` continues to store application permissions. The
application uses `profiles` as the account/role source and does not query
`app_user` as its current account table.

Development has a nullable `app_user.employee_id` column with an existing
restrictive employee foreign key and uniqueness, but all seven legacy account
rows currently have that link empty. `profiles` has no employee-link column.
The migration therefore adds `profiles.empno` without copying or inferring any
legacy values.

## Development precheck

The precheck was read-only. Development contained seven `profiles` accounts:
one `superadmin`, two `admin`, and four `user`; all seven had no employee link.
All seven `app_user` rows also had an empty `employee_id`, and there were no
unmatched legacy employee IDs. No role, right, or account data was changed.

To list the accounts requiring an employee assignment after the migration:

```sql
SELECT id, role
FROM public.profiles
WHERE empno IS NULL
ORDER BY id;
```

Employee assignments remain NULL until an authorized administrator supplies
the correct employee number; no account-to-employee matches are guessed.

## Migration behavior

`20261209093000_s3_dba_03_user_employee_link.sql` adds nullable
`profiles.empno`, matching either established employee primary-key spelling
(`employee.empno` or `employee.emp_no`). It adds a foreign key with
`ON DELETE RESTRICT` and a unique constraint, allowing multiple unlinked
accounts but preventing one employee from being linked to two accounts. RLS
remains enabled. Authenticated clients receive column-level UPDATE access for
`empno`, gated by the existing manager-only RLS policy; that policy excludes
self-updates, so ordinary Users cannot change their own link.

## Verification

`db/verification/verify_s3_dba_03.sql` runs the migration and tests within a
transaction, then rolls everything back. It checks the foreign key, unique
link, RLS, duplicate and invalid links, manager access, and that an ordinary
User cannot update their own link. It also checks that profile roles and user
rights are unchanged. The migration and verification passed on Development in
a rollback-only transaction. After rollback, `profiles.empno` was absent, RLS
remained enabled, and no role or user-rights data had changed.

The Development migration is not persistently applied by this task branch.
Apply it only after review and approval.
