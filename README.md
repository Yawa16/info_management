# Hope, Inc. ERP

Next.js App Router app for the Hope, Inc. business management system.

For the cross-platform, no-Docker team database workflow, follow the
[student database setup guide](db/README.md). It covers the Supabase PostgreSQL
connection, migrations and seeds, verification, reset safeguards, and team
migration rules. Apply application migrations only to the team-approved
development project after confirmation from the DB Admin.

## Local setup

1. Install dependencies:

   ```powershell
   npm ci
   ```

2. Copy `.env.local.example` to `.env.local` and fill in the local Supabase
   settings. If Next.js uses a different port, set `NEXT_PUBLIC_SITE_URL` to
   the exact local origin it prints. Vercel Preview deployments use their
   deployment hostname for OAuth callbacks when this variable is unset; set it
   explicitly for Production to the canonical app origin. Keep `.env.local`
   out of Git.

3. Apply `supabase/migrations/20261025100000_health_check.sql` only to the
   approved development project. This migration adds a read-only health-check
   RPC; `/api/health` returns `{"status":"ok","database":"connected"}` when the
   connection works.

4. Start the development server:

   ```powershell
   npm run dev
   ```

   Visit `http://localhost:3000` for the landing page and
   `http://localhost:3000/api/health` to check Supabase connectivity.

Use `npm run typecheck` and `npm run build` to verify the project.

## Department management

The `/human-resources/departments` page uses the Production `public.department`
columns `deptcode` (up to 3 characters), `deptname` (up to 20 characters),
`is_deleted`, and `stamp`. Regular Users need the matching
`HR_DEPARTMENT_ADD`, `HR_DEPARTMENT_EDIT`, or `HR_DEPARTMENT_DELETE` right;
Admins and Superadmins manage departments directly.

For projects using the Production `app_user` and `user_permission` schema,
review and apply these migrations in order:

1. `db/migrations/20261207100000_department_crud.sql`
2. `db/migrations/20261207110000_app_user_compatibility.sql`
3. `db/migrations/20261208001300_department_enable_rls.sql`

The compatibility migration preserves the existing physical `profiles` and
`user_rights` tables, including their foreign keys, policies, grants, and
triggers, and synchronizes them with `app_user` and `user_permission`. It
refuses to proceed when matching account or rights data conflicts; reconcile
those rows explicitly rather than automatically changing roles or grants.
Review the migration against the target schema before applying it.
The Hope ERP Development preflight found a matching account whose profile role
was Admin while its `app_user` role was Superadmin; the data owner reconciled
that mismatch before the compatibility migration was applied.
The Department RLS migration enables RLS without direct-client policies; the
Department page and actions use the server-side service-role client after
authorization checks. Direct `anon` and `authenticated` table access is denied.
After these migrations, run `supabase/tests/department_crud.sql`; it exercises
authorization and create/edit/deactivate/restore behavior in a transaction
that rolls back its changes. Run `supabase/tests/app_user_compatibility.sql` to
verify account and permission synchronization; it also rolls back its changes.
The rollback-only Department and compatibility tests use an active User when
one exists; otherwise they temporarily treat an active Superadmin as the User
test account inside their transaction. That role change is not persisted.
Run the focused application tests with
`npm run test:departments`.
## Customer list

The `/customers` page requires the DB Admin's `public.customer` schema with
`cust_no`, `cust_name`, `address`, `pay_terms`, `status`, and `stamp` columns.
`status` must contain `Active` or `Inactive`. Check the target project with
the DB Admin before applying or changing database migrations. Search and status
filters run in the database; tab counts reflect the current search. The list
is paginated at 50 rows.

For the legacy Customer schema, `db/migrations/20261117233000_customer_status_compatibility.sql`
renames the Customer columns and maintains both `status` and the existing
`is_deleted` flag for legacy triggers. It enables RLS with no direct-client
policies; the page accesses the table through its authorized server. The
manually applied migration is recorded in `public.schema_migrations` on the
shared project. Its `applied_at` is the reconciliation time, not the original
application time. Do not run it there a second time.
`db/migrations/20261118002000_normalize_customer_legacy_stamps.sql` converted
legacy `ADD` stamps while preserving the original actor and time, recording
each formatting change in the audit log; it is also recorded as applied.
The inactive C-004 test customer was added separately and is not part of the
migration.

Run the focused query tests with Node.js 24:

```powershell
node --test tests\customer-list.test.mjs
```

### Customer create and edit

The Add and Edit dialogs validate input and check the corresponding Customer
right on the server. Customer numbers, status, and stamps are generated by the
database. The server-only RPC records the authenticated user's ID in the stamp
and audit log; inactive customers cannot be edited.

The DB Admin must review and apply
`db/migrations/20261118040000_customer_create_edit.sql` to the approved target
before saving customers. It was applied and recorded in migration history on
the shared project. It widens legacy Customer fields and the Sales customer
reference, retains legacy pay terms, and makes the legacy Customer view obey
the caller's RLS policies. Its SQL execution log is in
`supabase/reviews/s2-dev-02-sql-execution-log.sql`. Run
`supabase/tests/customer_form.sql` on an approved test database after applying
the migration; it rolls back its changes. Run focused application tests with
`node --test tests\customer-actions.test.mjs tests\customer-form.test.mjs tests\customer-list.test.mjs`.

### Customer-specific Product prices

The Customer list shows the latest active price effective today or earlier for
each Customer + Product pair. Users with `CUSTOMER_PRICE_ADD` can add a price;
users with `CUSTOMER_PRICE_EDIT` can edit its effective date or amount; users
users with `CUSTOMER_PRICE_DELETE` can soft-delete the current price. Each
server action checks the exact right, and its service-role-only RPC repeats the
check for regular Users. Unit prices must be greater than zero (minimum `0.01`)
in both forms, shared server validation, RPCs, and the database constraint.
Price records are stored in `customer_product_pricehist`, which has RLS
enabled, no direct client access, and audit stamps attributed to the
authenticated actor.

The DB Admin must review and apply these migrations in order to the approved
development project before using Customer price actions:

1. `db/migrations/20261130110000_customer_product_price_add.sql`
2. `db/migrations/20261130120000_customer_product_price_edit.sql`
3. `db/migrations/20261130130000_customer_product_price_delete.sql`
4. `db/migrations/20261206231500_customer_product_price_edit_positive.sql`

The last migration updates an already-deployed Edit RPC to reject zero prices
before the table constraint is reached. Do not apply these migrations to a
shared project without DB Admin approval. Run
`supabase/tests/customer_product_price_rights.sql`,
`supabase/tests/customer_product_price_edit_rights.sql`, and
`supabase/tests/customer_product_price_delete_rights.sql` on an approved test
database after applying the migrations; the tests roll back their changes.
Run focused application tests with
`node --test tests\customer-price.test.mjs`.

### Customer delete and restore

Delete is a confirmed soft delete. The server checks the Delete Customer right;
only Admins and Superadmins may restore. Regular Users see active rows only,
while managers can find shaded inactive rows using the status filters. Existing
database rules prevent deleting customers with active sales and report this
restriction to the user. Database triggers preserve the row, update its status
and stamp, and record the authenticated actor in the audit log.

The DB Admin must review and apply
`db/migrations/20261118050000_customer_delete_restore.sql` to an approved
database before using these actions. It was applied and recorded in migration
history on the shared project. The SQL execution log is in
`supabase/reviews/s2-dev-03-sql-execution-log.sql`. Run
`supabase/tests/customer_delete_restore.sql` on an approved test database after
applying the migration; the test rolls back all changes.

## Product list

The `/products` page follows the Customer list pattern: Prod Code, Description,
Unit, and the latest active, positive price effective today or earlier. Admins
and Superadmins also see Status, Stamp, Active / Inactive / All tabs with counts,
and shaded inactive rows. Users see only Active products, with no Status or
Stamp; this is enforced in the server query, not only in the UI. Search runs in
the database as you type. Add, Edit, and Delete Price actions are available to
users with their respective Product price rights.

The legacy Product table uses `prodcode` and `is_deleted` and has RLS off.
`db/migrations/20261118060000_product_status_compatibility.sql` renames the
column to `prod_code`, adds `status` kept in sync with `is_deleted`, replaces
the Product delete guard and audit trigger, enables RLS with no direct-client
policies, and recreates `product_active` with `security_invoker` so it obeys
RLS. `db/migrations/20261118061000_normalize_product_legacy_stamps.sql`
rewrites legacy `ADD` stamps to `CREATED`, keeping the original actor and time
and auditing each change. Both migrations have been reviewed and recorded on
the shared project as `20261118060000_product_status_compatibility.sql` and
`20261118061000_normalize_product_legacy_stamps.sql`; do not rerun them there.
Run `supabase/tests/product_list.sql` on an approved test database after
applying the Product status compatibility, stamp normalization, and soft-delete
migrations; it rolls back its changes. Run the focused tests with
`npm run test:products`.

## Product prices

Product price actions require `PRODUCT_PRICE_ADD`, `PRODUCT_PRICE_EDIT`, or
`PRODUCT_PRICE_DELETE`. Current prices ignore inactive, deleted, future-dated,
and zero-value records. Future-effective prices can be scheduled in the Prices
history, but they do not become current until their effective date. The Prices
dialog lists Effective Date, Unit Price, Status, Stamp, and Actions, with
Active, Inactive, and All filters. Product codes display as `P-001` and
stamps show the editor's first name instead of a username. The DB Admin must
review and apply the following migrations in timestamp order to an approved
development project before using these actions:

1. `db/migrations/20261129170000_product_price_add.sql`
2. `db/migrations/20261129171000_product_price_add_positive_only.sql`
3. `db/migrations/20261129180000_product_price_edit.sql`
4. `db/migrations/20261129181000_product_price_edit_positive_only.sql`
5. `db/migrations/20261129190000_product_price_delete.sql`
6. `db/migrations/20261129200000_product_current_price.sql`
7. `db/migrations/20261129210000_product_soft_delete_preserves_prices.sql`
8. `db/migrations/20261129220000_product_restore_preserves_prices.sql`
9. `db/migrations/20261129230000_product_price_rights.sql`
10. `db/migrations/20261129240000_product_price_legacy_codes.sql`
11. `db/migrations/20261129241000_product_price_legacy_active_guards.sql`
12. `db/migrations/20261129242000_product_price_legacy_positive_only.sql`
13. `db/migrations/20261130140000_product_price_rights_consistency.sql`
14. `db/migrations/20261207180000_product_current_price_positive_only.sql`
15. `db/migrations/20261208100000_product_future_price_scheduling.sql`

Do not apply these migrations to a shared project without DB Admin approval.
After applying them, run these SQL tests on an approved test database; the
scripts roll back their changes:

- `supabase/tests/product_price_add.sql`
- `supabase/tests/product_price_edit.sql`
- `supabase/tests/product_price_delete.sql`
- `supabase/tests/product_current_price.sql`
- `supabase/tests/product_price_preserve.sql`
- `supabase/tests/product_restore_preserves_price.sql`
- `supabase/tests/product_price_rights.sql`
- `supabase/tests/product_price_legacy_active_guards.sql`
- `supabase/tests/product_future_price.sql`

Run the full application test suite with `node --test tests/*.test.mjs`.

## Product create

Users with `PRODUCT_ADD` can open the Add Product form. Description and Unit
are required; the database assigns the product code. Successful submissions
show visible status feedback, and validation or save failures remain in the
form. The server calls the service-role-only `save_product_form` RPC.

The DB Admin must review and apply
`db/migrations/20261122080000_product_create_form.sql` to an approved database
before enabling product creation. Run focused application checks with
`npm run test:product-create`.

Live verification: a User with `PRODUCT_ADD` created P-005 and P-006 through
the browser form, and the next generated code is P-007. A User without
`PRODUCT_ADD` saw no Add Product button, and a direct call to
`save_product_form` was rejected. Temporary accounts were removed; P-005 and
P-006 remain inactive as verification fixtures so their codes and audit
history are preserved.

## Product edit

Users with `PRODUCT_EDIT` can open the Edit modal for Active products. The Prod
Code remains read-only, and only Description and Unit are editable. The server
re-checks `PRODUCT_EDIT` and calls the service-role-only `edit_product_form`
RPC. Status remains unchanged and the existing stamp/audit triggers record an
`EDITED` stamp.

## Product soft delete

Users with `PRODUCT_DELETE` can soft-delete Active products. The server checks
the right before calling the service-role-only `soft_delete_product` RPC.
Product rows and price history are retained; active sales details still prevent
deletion. Admins and Superadmins can view shaded inactive rows; Users only
receive Active products from the server query. The existing audit trigger writes
the `DELETED` stamp. Product restore is implemented separately; see Product
restore below.

`db/migrations/20261123100000_product_soft_delete.sql` was applied to the
approved Hope ERP Development project on 2026-11-23 after DB Admin approval and
backup confirmation; its checksum is recorded in `public.schema_migrations`.
Do not rerun it there. It removes price history from the existing child guard
while preserving the active-sales safeguard, then adds the protected
soft-delete RPC without changing Product RLS.

The rollback-only `supabase/tests/product_soft_delete.sql` passed on that
project, verifying the permission refusal, `DELETED` stamp, unchanged price
history, and RLS/function privileges. Its fixture changes were rolled back.
Run focused application tests with `npm run test:product-delete`.

## Product restore

Admins and Superadmins can restore inactive products from the shaded rows in
the Product list. The server action and service-role-only `restore_product`
RPC both enforce manager-only access. Restoring changes the status back to
Active, preserves existing price history, and lets the audit trigger write the
`RESTORED` stamp. Regular Users continue to receive only Active products.

`db/migrations/20261123110000_product_restore.sql` adds the protected restore
RPC without changing the existing soft-delete migration. The DB Admin
approved and applied it to Hope ERP Development on 2026-11-23 after backup
confirmation. Its SHA-256 checksum in `public.schema_migrations` is
`4d90bd4a1ad5949c0be26463964fb8c6d0b6b1af5be1897783543499a5bc4787`; do not
edit or rerun this migration there.

The live rollback-only `supabase/tests/product_restore.sql` passed on the
approved development project. It verified User refusal, manager restore, the
`RESTORED` stamp, retained price history, repeated-restore refusal, function
privileges, and Product RLS. Its fixture changes were rolled back; a follow-up
query confirmed no test products remain. Run `npm run test:product-restore`
for the focused server-action tests.

## Employee list

The `/human-resources/employees` page requires the `HR_EMPLOYEE_READ` right.
Search covers employee number, name, and gender; results are paginated and show
birth, hire, and separation dates as distinct fields. Regular Users are always
restricted to Active records and do not receive record Status or Stamp fields.
Admins and Superadmins can filter Active / Inactive / All records and see the
latest-action stamp.

The live legacy Employee schema stores record state in `is_deleted` and the
separation date in `sepdate`; the checked-in normalized schema uses `status`
and `sep_date`. The migration
`db/migrations/20261208001600_employee_list.sql` enables Employee RLS and
creates a normalized, service-role-only read view for either schema. It adds
no direct-client policies. It was applied to the Hope ERP Development project
on its `main` branch (labeled Production) on 2026-12-08; checksum
`4b216e2e47964871cf87180770615cb520d0332d2dce2a8e19c02bbb093a67d2` is recorded
in `public.schema_migrations`. Do not rerun it there. The
`supabase/tests/employee_list_access.sql` check passed, verifying Employee RLS,
no direct-access policies, the active Employee Read right, and restricted view
grants. Run the focused application tests with `npm run test:employees`.

## Job list and CRUD

The `/human-resources/jobs` page searches Job Code and Job Description. Users
need the `HR_JOB_READ` right to view active jobs; Job Add, Edit, and Delete are
checked by the server actions and their service-role-only database functions.
Only Admins and Superadmins can view inactive jobs, status, and the latest
stamp or restore a job. Delete changes status to Inactive and preserves the
record. Job RLS remains enabled with no direct-client access policies; trusted
server operations use the service-role client after authorization.

The additive migrations seed the missing Job Read right and add the create/edit
and status RPCs. `20261208001500_job_legacy_compatibility.sql` also exposes a
service-role-only normalized read view and supports both the legacy Job columns
(`jobcode`, `jobdesc`, `is_deleted`) and the normalized columns. For the live
legacy schema, Job Code is limited to 4 characters and Job Description to 20.
This preserves existing foreign keys and legacy clients while keeping RLS enabled
on `job`.
Run `supabase/tests/job_crud.sql` on an approved test database; it rolls back all
Job and rights changes. Run the focused application tests with `npm run test:jobs`.
## Employee create and edit

Users with `HR_EMPLOYEE_ADD` can create employees with personal and employment
date details; users with `HR_EMPLOYEE_EDIT` can edit those details for active
employees. Job, Department, effective date, and Salary are managed separately
through Employee Job History. Employee number, names, gender, hire date, birth
date, and separation date are validated; separation cannot predate hire.
Employee record status and latest-action stamps are generated by the database,
not submitted from the form.

The migration
`db/migrations/20261208001700_employee_form.sql` enables Employee and
JobHistory RLS, creates service-role-only form option views, and adds a
service-role-only RPC that repeats the Employee Add/Edit right checks, validates
active references, and writes the employee and assignment atomically. Review
and apply it only to an approved target database after confirming the
Department, Job, and Employee schemas. Run
`supabase/tests/employee_form.sql` on an approved test database after applying
the Employee form and Employee record form migrations; it rolls back all
fixture and permission changes. The migration was applied to Hope ERP
Development/main on 2026-12-08; checksum
`d4815594a9815e512b24f363c33ff66d5b394be181c4ae7ca29cc308f63a4292` is recorded
in `public.schema_migrations`. The rollback-only test passed there; do not
rerun the migration on that project.

The migration `db/migrations/20261208002100_employee_record_form.sql` adds the
service-role-only `save_employee_record` RPC for Employee-only create/edit,
keeping Job History unchanged. Apply it only to an approved target after
confirmation. The Job History workflow separately requires
`db/migrations/20261208001900_employee_job_history.sql`.

### Employee soft delete and restore

Users with `HR_EMPLOYEE_DELETE` can soft-delete an active employee. Deletion
marks the employee record inactive without physically deleting it or changing
its separation date, related records, or JobHistory. Admins and Superadmins
can restore inactive employees. Both operations are checked in the server
action and in service-role-only RPCs; the database audit triggers write the
latest-action stamp. Separation dates remain editable independently through
the Employee form and must be on or after the hire date.
The migration removes the Employee-only active-child soft-delete guard so
related records remain attached; the hard-delete blocker remains in place.

The migration
`db/migrations/20261208001800_employee_delete_restore.sql` was applied to
Hope ERP Development/main on 2026-12-08; checksum
`1d3828449b4a13faec925ab2d6eb1f658f0768dbbbd6a35e53186b6c0156122f` is recorded
in `public.schema_migrations`. The rollback-only test passed there and the
employee RPCs, RLS, and hard-delete blocker were verified. Do not rerun this
migration on that project. For another approved test database, confirm the
Employee schema and existing `HR_EMPLOYEE_DELETE` right before applying it;
`supabase/tests/employee_delete_restore.sql` rolls back its fixture and
permission changes. Run the focused application tests with
`npm run test:employees`.

### Employee Job History

The employee History action shows effective date, Job, Department, Salary,
Status, and the first-name audit stamp. Users need `HR_JOB_HISTORY_VIEW` to
open it; Add, Edit, and Delete are independently controlled by the matching
`HR_JOB_HISTORY_ADD`, `HR_JOB_HISTORY_EDIT`, and `HR_JOB_HISTORY_DELETE`
rights. Deleting a history row marks it inactive and preserves its audit trail.

The migration
`db/migrations/20261208001900_employee_job_history.sql` adds the
service-role-only history view and permission-checked save/soft-delete RPCs for
both legacy and normalized schemas. Review and apply it only to an approved
target database; it has not been applied to Hope ERP Development. Run the
focused application tests with `npm run test:employees`.

### HR display codes

The migration `db/migrations/20261208002000_hr_display_codes.sql` assigns stable
display identifiers (`E-001`, `J-001`, and `D-001`) to existing and future
Employee, Job, and Department rows without changing their stored primary keys
or JobHistory references. Existing rows are numbered by their current code;
new rows receive the next number. The migration was applied to Hope ERP
Development on 2026-12-08; checksum
`2f1bcbf740c639ff2ed330c68dc1833090e42504acd8ff8b7ef73deb91e6b8ab` is recorded
in `public.schema_migrations`. Do not rerun it there.

## Supabase scaffold

The reusable Supabase clients are in `lib/supabase/client.ts` for browser
components and `lib/supabase/server.ts` for server components, actions, and
route handlers. Both use the project URL and anon key; the service-role client
is separate and server-only.

The health-check migration does not create application tables or verify their
schema. Keep `.env.local` private; never put a service-role key in a
`NEXT_PUBLIC_` variable.

## Registration setup

Copy `.env.local.example` to `.env.local` and set the Supabase project URL,
anon key, local site URL, and server-only service-role key. Set the site URL to
the exact local origin printed by `npm run dev`, including its port. Never
expose or commit the service-role key; it bypasses RLS and is used only by
server-side registration and profile approval checks.

The migration `supabase/migrations/20261028170000_create_profiles_table.sql`
defines `public.profiles` with the following schema:

| Column | Expected type / behavior |
| --- | --- |
| `id` | `uuid`, primary key and foreign key to `auth.users.id` |
| `first_name` | `text`, required, 1–80 trimmed characters |
| `last_name` | `text`, required, 1–80 trimmed characters |
| `email` | `text`, required and unique |
| `role` | `text`, one of `superadmin`, `admin`, or `user`; defaults to `user` |
| `approval_status` | `text`, `pending` or `approved`; defaults to `pending` |
| `created_at` | `timestamptz`, defaults to the current time |

The migration enables RLS, permits authenticated users to read only their own
profile, and grants no client-side insert, update, or delete access. Server
actions use the server-only service-role key and must perform their own
authorization checks. The registration action always assigns
`role = 'user'` and `approval_status = 'pending'` on the server; it ignores any
role or approval values supplied by a browser.

The `/api/health` endpoint calls the Supabase RPC `public.health_check()`. A
successful response is `{"status":"ok","database":"connected"}`. This checks
connectivity to the project configured in `.env.local`; it does not verify the
profiles schema.

Before applying the migration, have the DB Admin confirm the intended schema
and target project. The project shown in the earlier screenshots is marked
Production and already contains an `app_user` table, so do not apply this
migration there or create duplicate user data without explicit approval.

Registration asks only for first name, last name, and email. The server creates
a cryptographically random initial Supabase Auth password, which is never
shown or stored by the application, and creates a pending regular User profile
with `must_change_password = true`. If email confirmation is enabled, the user
must follow the confirmation link first. The authenticated user then remains on
`/approval-pending`, which checks approval status. After a Superadmin approves
the account, the app emails the user a secure password setup link. After setting
a password, the user is signed out and must sign in with their email and new
password.

Authentication and email-confirmation links return through `/auth/callback`.
In the development Supabase project's Authentication → URL Configuration, set
the Site URL to the local origin and allow the callback URLs, for example
`http://localhost:3000/auth/callback`,
`http://localhost:3000/auth/callback?flow=email-registration`,
`http://localhost:3000/auth/callback?flow=managed-registration`,
`http://localhost:3000/auth/callback?flow=registration`, and
`http://localhost:3000/auth/callback?flow=recovery&next=/reset-password/update`.
Password reset links return to `/reset-password/update`; after a successful
password change, the user is signed out and must sign in again. Expired or
invalid recovery links return to `/reset-password`, where the user can request
a new link. Do not change production Supabase settings for local testing.

Password reset email delivery uses Supabase Auth's Reset Password email
template and configured SMTP provider. Keep `{{ .ConfirmationURL }}` in the
template so Supabase validates the one-time token before redirecting to the
app callback. Configure SMTP under Authentication → SMTP Settings in the
development project; Supabase's default email service is rate-limited and
restricted to authorized project-team addresses. Use an authorized sender
domain for messages to other addresses, and never put SMTP credentials in the
app or commit them.

The registration and sign-in pages also support Google OAuth. Configure Google as an
enabled provider under the development project's Authentication → Providers
settings, including the Google OAuth client ID and secret. Copy the Supabase
provider callback URL into the Google OAuth client's authorized redirect URIs,
and allow the development app's `/auth/callback` URL in Supabase's redirect
URL settings. First-time Google sign-ups create regular User profiles with
pending approval; they do not grant access until a Superadmin approves the
account.

The login flow checks the profile on the server and rejects users whose
approval status is pending. Superadmins can open `/users` to approve or reject
pending regular User accounts; approval sends a secure password setup link.
The server verifies the approver's authenticated profile and only updates a
target row whose role is `user` and status is `pending`; Admins cannot view or
modify Superadmin accounts. Protected pages must be placed under
`app/(protected)/` so its server layout checks the current Supabase user and
approval status on every request. Server actions and route handlers that
access protected data must also check approval status before doing work; the
layout is not a substitute for authorization in data operations.

The registration action always sets `role = 'user'` and
`approval_status = 'pending'` on the server and never accepts those values
from the browser. Confirm with the DB Admin that the status used after
approval is exactly `active`; existing `approved` profiles remain accepted for
compatibility.

## Login and first-time password setup

The migration `supabase/migrations/20261101100000_add_login_access_flags.sql`
adds `must_change_password` and `is_blocked` boolean columns to
`public.profiles`. Both default to `false`. Apply it to the approved Supabase
project before deploying the Task 3 login code. The Task 5 migration keeps
profiles RLS enabled and adds role-scoped policies for User Management.

Login uses Supabase Auth, which stores password hashes; the application never
hashes or stores passwords itself. After authentication, the server checks the
profile. Pending, rejected, and blocked accounts are signed out and shown an appropriate
message. Active non-Superadmin accounts with `must_change_password = true` are
signed out and shown instructions to use the secure password setup email link.
After the password is changed, the server clears that profile flag.
Superadmin sign-in is not blocked by this regular-user setup flag. Forgot
Password remains an email-reset flow.
Admin-created temporary accounts must have this flag set to `true` by the
trusted server-side account creation flow. The `/users` page provides an
Admin/Superadmin-only form to create regular User accounts with temporary
passwords; it creates the Auth user and approved profile server-side and requires
secure password setup before protected pages are available.

Middleware refreshes Supabase cookies so sessions survive navigation and
refreshes. Protected pages verify the session and profile server-side on every
request. Repeated failed sign-in attempts rely on Supabase Auth's configured
rate limits; review the Auth rate-limit settings in the Supabase project.

## Task 5: User Management

The `/users` page is available only to approved, unblocked Admins and
Superadmins. Admins see regular User and Admin accounts, but can manage only
regular Users; Superadmin accounts are omitted. Superadmins can manage other
accounts of every role. Neither role can manage its own account. The Rights
control is intentionally disabled as a placeholder for a later task.

The page supports creating a regular, approved User with a cryptographically
random temporary password, editing account name/email, and blocking or
unblocking accounts. The generated password is shown after successful
creation so it can be shared privately. New managed accounts set
`must_change_password = true`; users must follow the secure password setup link
or request one with Forgot Password before reaching protected pages. Blocking
is confirmed in the browser; the server also validates the caller and target
on every action. Existing login and protected page checks reject blocked
accounts.

Apply `supabase/migrations/20261104133000_user_management.sql` only to the
approved development Supabase project after confirmation from the DB Admin.
The migration keeps RLS enabled, adds manager-scoped profile read/update
policies, and limits authenticated profile updates to the name, email, and
block-status columns. The server actions independently enforce the same role
and self-management rules. Auth account creation and email changes use the
server-only service-role client; passwords remain managed by Supabase Auth.

The SQL migration is committed but has not been applied to any Supabase
project. Verify against the approved development project before deployment;
do not apply it to production without explicit approval.

## Task 6: Superadmin controls and last-Superadmin protection

The Superadmin-only Pending approvals section on `/users` lists pending
regular User registrations with Approve and Reject actions. Admins and regular
Users do not see the section and cannot invoke its actions.
Approve sets `approval_status = 'active'`, requires first-time password setup,
and sends the user a secure setup link. Reject sets
`approval_status = 'rejected'`; it keeps the Auth/profile records for
auditability, but rejected profiles cannot sign in to protected ERP pages.
The Superadmin can also promote an active User to Admin or demote an active
Admin to User in User Management. Every action re-reads the authenticated
caller and target on the server; Admins cannot invoke these actions.

Before blocking an active Superadmin, the server checks that another active,
unblocked Superadmin remains. The Task 6 database migration adds a
`BEFORE UPDATE OF role, approval_status, is_blocked OR DELETE` trigger that
repeats this invariant inside the database, serializes competing
demotion/block/delete attempts with a
transaction-scoped advisory lock, and raises a clear error if an action would
remove the last active Superadmin. This also protects deletes through the
`auth.users` foreign-key cascade. RLS stays enabled; the existing manager
update policy limits role updates to Superadmins and regular User targets for
Admins, and authenticated clients are not granted direct updates to
`approval_status`.

The DB Admin should apply
`supabase/migrations/20261104210000_task6_superadmin_controls.sql` only to
the approved development project after reviewing it. Confirm whether the DB
Admin has already applied this exact version. The migration extends
the status constraint for `active` and `rejected`, refreshes the Task 5 RLS
authorization functions to accept active Superadmins/Admins, and installs the
last-Superadmin trigger.



**Credits**
> Errin Gabriel A. Bote - Developer
> Lance C. Abad - Tester
> Aaron T. Rabina - UI/UX
> Khenneth P. Salud - DBADMIN
> Paula Senrijas - Scrum Master
