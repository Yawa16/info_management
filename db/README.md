# Hope, Inc. ERP database setup

The source `HopeDB_audit.sql` uses PostgreSQL-specific syntax, so the project database engine is PostgreSQL. The recommended team database is a **non-production Supabase project**, which hosts PostgreSQL for you. Students do not need to install or run a local database server, and Docker is not used. The migration and seed runner uses Node.js 20+ and works on Windows, macOS, and Linux.

## Repository layout

```text
.
├── .env.example
├── .gitignore
├── package.json
├── package-lock.json
├── README.md
└── db/
    ├── README.md
    ├── migrations/       # numbered/timestamped, forward-only PostgreSQL SQL files
    ├── seeds/            # repeatable, idempotent SQL seed files
    └── scripts/
        ├── lib.js
        ├── migrate.js
        └── seed.js
```

The runner records applied migrations in `public.schema_migrations`.
`001_create_hope_base_tables.sql` creates the ten guide tables, and
`002_seed_hope_sample_data.sql` inserts the guide-based sample records.
`003_create_user_management_schema.sql` adds roles, users, modules, rights,
and permissions; `004_create_password_reset_token.sql` adds single-use,
expiring password setup/reset tokens; `005_create_audit_log.sql` adds
transaction-local application-user audit logging; and
`006_audit_legacy_soft_delete_tables.sql` adds equivalent logging for existing
`is_deleted`/stamp tables. `007_customer_product_access.sql` adds
server-enforced Customer/Product/PRICEHIST access rules, User-safe read views,
derived current prices, and physical-delete guards. It supports canonical
column names and the existing legacy Product/PRICEHIST names without renaming
columns used by their foreign keys or audit triggers.
`db/seeds/001_seed_hope_sample_data.sql` provides the same sample records for
the repeatable seed command; it uses `ON CONFLICT DO NOTHING`.
`008_customer_product_active_views.sql` adds the S2-DBA-01 compatibility views
`v_customer_active`, `v_customer_admin`, `v_product_active`, and
`v_product_admin`, plus Customer and Product status-count views. The views use
`security_invoker` so table RLS remains authoritative. Current Product prices
are still derived from the latest active `PRICEHIST` effective date at query
time; no price column is stored. The migration also adds partial active-status
indexes and the active Price History lookup index.
`20261204000000_s2_dba_04_child_delete_checks.sql` adds catchable customer/product
soft-delete guards, child-parent restore checks, read-only child-count helpers,
and physical DELETE/TRUNCATE protection for Customer, Product, PRICEHIST,
SALES, SALESDETAIL, and PAYMENT. It preserves PRICEHIST rows when a Product is
soft-deleted and keeps the existing `audit_user()` stamp/audit triggers.
`20261204020000_app_user_identity_compatibility.sql` lets the existing
UUID-based server RPCs and email-based request context resolve to the same
approved `app_user`, including the matching audit email.
`20261203235900_customer_manual_number_replacement.sql` is a separate,
forward-only replacement for the unavailable historical Customer-number
source. It reasserts the deployed form functions and validates customer numbers
on create while preserving the deployed edit validation. Supabase retained
the function statements in `pg_stat_statements`, but not the original
migration's exact file bytes; this replacement does not rewrite or stand in
for the old ledger entry.
`20261204010000_product_soft_delete_replacement.sql` is a separate,
forward-only replacement for the mismatched Product soft-delete source.
It reasserts the live Product delete/restore RPC behavior and does not change
or rewrite the old migration ledger checksum.

`003_seed_customer_product_demo.sql` provides the optional S2-DBA-05 Customer,
Product, and Price History demo rows. It is excluded from generic
`npm run db:seed` and runs only through `npm run db:seed-demo` with the
development guard. `npm run db:reset-demo` soft-deletes only registered demo
keys in the reserved ranges, aborts if active sales reference demo customers or
active sales-detail rows reference demo products, and requires exact
interactive confirmation. It leaves database triggers enabled and preserves
the registry for safe reseeding. Verification and screenshot queries are
documented in `db/s2-dba-05-demo-data.md`.

`20261206143000_s2_dba_06_search_indexes.sql` adds the Customer and Product
`pg_trgm` GIN indexes when the extension is available. The development-only
`npm run db:benchmark-search` command measures the search queries with
rollback-only synthetic data; query shapes, pagination, measured plans,
index trade-offs, and cleanup are documented in
`db/s2-dba-06-search-performance.md`. The forward-only
`20261206160000_dashboard_product_creation_count_replacement.sql` restores
the deployed dashboard count function because its original applied migration
source is unavailable. Migration history uses pinned, explicit reconciliation
entries and stable LF checksums; existing `schema_migrations` records are not
rewritten.

The Task 4 feature branch carries the exact S2-DBA-02 and S2-DBA-03 migration
files (`009` and `010`) from their separate feature line because both
filenames are already recorded in the shared development database. They are
included unchanged so the migration runner can verify the existing ledger;
do not bypass missing-file or checksum checks. Fifteen other applied
migration sources were restored with hashes verified against the database
ledger, including `20261129241000_product_price_legacy_active_guards.sql`.

The Hope ERP Development ledger has two explicitly approved historical
exceptions, recorded in `db/migration-history-reconciliation.json`: the
recorded Product soft-delete checksum is malformed (63 characters), and the
applied Customer manual-number source is unavailable. The migration runner
accepts only these pinned records when their designated forward replacements
match their pinned source checksums; it does not rewrite `schema_migrations`
or suppress any other mismatch. The Customer and Product replacement
migrations, `007`, `008`, the S2-DBA-04 migration, and its identity
compatibility follow-up have been applied to the development database. Confirm
the current ledger with `npm.cmd run db:status` before applying later
migrations.

## Team database approach

| Approach | Advantages | Tradeoffs |
| --- | --- | --- |
| (a) Each student installs PostgreSQL locally | Private database; can work offline | Everyone installs and maintains a database server |
| (b) One shared hosted Supabase development project | No local database server; simple onboarding; shared integration target | Needs internet and team coordination; data is shared |
| (c) Local PostgreSQL for daily work plus shared Supabase integration | Isolated local work and common integration target | Requires local PostgreSQL as well as a shared project |

**Recommendation: (b), a free-tier, non-production Supabase project.** Supabase provides the PostgreSQL engine; there is no separate engine installation for this default. Keep production in a separate project. Every environment uses the same numbered migration files and runner, so migrations produce the same schema wherever they are applied. Do not run destructive reset commands on a shared or production project.

The DB admin should privately give migration access only to teammates responsible for applying reviewed migrations. Never put a database password, connection URL, Supabase service-role key, or other credential in Git, a pull request, browser code, or chat. Supabase Auth's public client key is not a database password.

## Student setup (Windows, macOS, and Linux)

### 1. Provision the PostgreSQL database

Create a free-tier Supabase project for development or ask the team admin for access to the team's non-production project. Supabase provisions PostgreSQL and a database (normally named `postgres`); students do not issue `CREATE DATABASE` on the hosted service.

In the project dashboard:

1. In **Project Settings → API**, copy the project URL and public anon/publishable key.
2. In **Connect**, copy the PostgreSQL connection URI and note its host, port, and database name.
3. Keep the existing project database owner password private. The DB admin should distribute a dedicated migration connection privately to approved maintainers rather than sharing the project owner's credentials.

The HOPE tables have row-level security enabled. Migration 007 adds reviewed
policies for Customer, Product, and PRICEHIST; other modules still need their
own least-privilege policies before exposing them through an application.
Never use the migration credential from application code. For a local-only
alternative, an administrator creates a `hope_erp_dev` database owned by a
dedicated migration role and creates a separate `hope_app` login with only
`CONNECT` and schema `USAGE`; reviewed migrations grant required access only.
Never use a PostgreSQL superuser as the application login.

Expected result: the team admin can connect to the non-production PostgreSQL database using the private migration URL. No local PostgreSQL server installation is needed for the recommended hosted workflow. Optional local PostgreSQL server packages are available from the official [PostgreSQL downloads](https://www.postgresql.org/download/); use PostgreSQL 15 or newer if choosing the local alternative.

For local development only, after installing PostgreSQL, connect as the local administrator and create separate migration and application logins and a disposable database:

```text
psql -U postgres -h localhost -d postgres
```

At the `psql` prompt, set passwords interactively with `\password` (they are not echoed):

```sql
CREATE ROLE hope_migrator LOGIN CREATEDB;
\password hope_migrator
CREATE ROLE hope_app LOGIN;
\password hope_app
CREATE DATABASE hope_erp_dev OWNER hope_migrator;
GRANT CONNECT ON DATABASE hope_erp_dev TO hope_app;
\connect hope_erp_dev
GRANT USAGE ON SCHEMA public TO hope_app;
\q
```

Expected output includes `CREATE ROLE`, `CREATE DATABASE`, and `GRANT`; password prompts do not echo secrets. Use `hope_migrator` only for `DATABASE_URL` and local migrations. `hope_app` has only database-connect and schema-usage permissions until reviewed migrations create tables and explicitly grant the minimal required table privileges.

### 2. Install Node.js

Install Node.js 20 LTS or newer from the official [Node.js downloads](https://nodejs.org/en/download).

```text
node --version
npm --version
```

Expected output resembles `v20.x.x` (or newer) and an npm version number.

### 3. Clone the repository

Clone the team's Git repository using Git or your IDE, then open a terminal at the repository root.

```text
git status --short --branch
```

Expected output shows the current branch and no unexpected changes.

### 4. Create your private `.env`

Copy the committed template without overwriting an existing file:

```text
node -e "require('node:fs').copyFileSync('.env.example','.env',{flag:'wx'})"
```

If `.env` already exists, keep it and edit the needed values locally; do not overwrite or share it. Set `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` from Step 1, and set `DATABASE_URL` to the private PostgreSQL migration connection URL provided by the DB admin. URL-encode special characters in the password. Example placeholders only:

```dotenv
NEXT_PUBLIC_SUPABASE_URL=https://your-project-ref.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=your-public-anon-or-publishable-key
DATABASE_URL=postgresql://hope_migrator:encoded-password@your-db-host:5432/postgres
DATABASE_SSL=true
ALLOW_DATABASE_RESET=false
DEV_DATABASE_NAME=hope_erp_dev
DEV_ALLOWED_HOSTS=
DATABASE_ADMIN_URL=
NODE_ENV=development
```

The runner reads `.env.local` first, then `.env`; if a legacy `.env.local` exists, it takes precedence. The shell's existing environment variables take precedence over both files. Both `.env` and `.env.local` are Git-ignored. Check without revealing their contents:

```text
git status --short
```

Expected output does not list either environment file.

### 5. Install dependencies

Run in the repository root:

```text
npm ci
```

Expected output completes successfully and installs locked dependencies into `node_modules/`.

On Windows PowerShell, if `npm` is blocked because the PowerShell execution policy prevents running `npm.ps1`, use the Windows command shim instead:

```powershell
npm.cmd ci
```

This avoids changing the machine's execution policy. The same applies to the npm commands in the next steps: use `npm.cmd` in PowerShell, or use `npm` in Command Prompt, macOS Terminal, or Linux shells.

### 6. Check and apply migrations

Run:

```text
npm run db:status
npm run db:migrate
npm run db:status
```

Expected first status output lists the pending migration files:

```text
Database: postgres (your-db-host)
Migrations:
  [pending] 001_create_hope_base_tables.sql
  [pending] 002_seed_hope_sample_data.sql
  [pending] 003_create_user_management_schema.sql
  [pending] 004_create_password_reset_token.sql
  [pending] 005_create_audit_log.sql
  [pending] 006_audit_legacy_soft_delete_tables.sql
  [pending] 007_customer_product_access.sql
```

Expected migrate output:

```text
Applying: 001_create_hope_base_tables.sql
Applied: 001_create_hope_base_tables.sql
Applying: 002_seed_hope_sample_data.sql
Applied: 002_seed_hope_sample_data.sql
Applying: 003_create_user_management_schema.sql
Applied: 003_create_user_management_schema.sql
Applying: 004_create_password_reset_token.sql
Applied: 004_create_password_reset_token.sql
Applying: 005_create_audit_log.sql
Applied: 005_create_audit_log.sql
Applying: 006_audit_legacy_soft_delete_tables.sql
Applied: 006_audit_legacy_soft_delete_tables.sql
Applying: 007_customer_product_access.sql
Applied: 007_customer_product_access.sql
```

Expected final status shows all seven files as applied. The runner creates
`public.schema_migrations` if missing. It applies numbered SQL files in
filename order, each in a transaction, and records the filename and SHA-256
checksum in the same transaction. It fails if an applied migration's file is
changed or missing.

### 7. Run seeds

```text
npm run db:seed
```

Expected output:

```text
Running seed: 001_seed_hope_sample_data.sql
Seed complete: 001_seed_hope_sample_data.sql
Running seed: 002_seed_user_management_catalogue.sql
Seed complete: 002_seed_user_management_catalogue.sql
```

The sample and user-management catalogue seeds are safe to run repeatedly.
The seed runner executes each SQL seed file in its own transaction. To add
team Superadmin accounts, issue setup links, configure the optional dev-only
accounts, and verify exact catalogue counts, follow
[Task 5 seeding](./task5-seeding.md).

### 8. Verify the database

In the Supabase dashboard, open **SQL Editor** and run
`db/verification/verify_hope_sample_data.sql` from the repository. You can
also run it with `psql` connected to the same development database:

```text
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_hope_sample_data.sql
```

In PowerShell, use:

```text
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_hope_sample_data.sql
```

Every `passed` value should be `true`; P-004 should have no current price and
all foreign-key orphan counts should be zero. Expected row counts are
employee 4, job 4, department 4, jobhistory 2, customer 5, product 5,
pricehist 4, sales 4, salesdetail 8, and payment 0. Expected sale totals are
T-001 234.50, T-002 140.00, T-003 510.00, with active sales totaling 884.50.

The guide specifies T-001's detail rows, but not T-002/T-003 line composition;
those lines were chosen to match the required totals using the sample prices.
The guide also does not provide payment rows, so PAYMENT is empty. Audit
objects (`audit_log`, `audit_user()`, triggers/functions, and active views)
are deferred to Task 6.

## Source SQL and guide differences

- The source SQL uses legacy key formats such as `C0001`, `AD0001`, and
  `TR000001`; sample rows use the guide's `C-001`, `E-001`, and `T-001`
  formats. The schema key widths are widened to fit those IDs.
- Source table/column names and some widths differ from the guide; the
  migrations use clear snake_case names and widths that fit the guide's
  displayed values, including `jobhistory.dept_code`.
- The source uses a boolean `is_deleted`; the guide requires a constrained
  `status` of `Active` or `Inactive`. Employee `sep_date` remains separate
  from soft-delete status.
- Source payment-term and product-unit vocabularies differ from the guide;
  the checks and sample values use the guide's payment terms and units.
- The task's required checks are applied for separation date, positive sales
  quantity, nonnegative unit price, and positive payment amount. Derived
  sales totals and current prices remain unstored.
- The source's audit tables/functions/triggers and active views are not
  copied into the base migrations; migrations 005-006 add audit logging
  against the final status/stamp design and retain compatibility with existing
  `is_deleted`/stamp tables. Active views are implemented in migration 003.

The schema and seed migrations are forward-only. For a disposable development
database, rollback by recreating the database with the guarded reset command,
then rerun migrations. Never reset a shared or production database.

For Task 6 audit identity setup, verification, and the required backend
transaction context, see [Task 6 audit logging](./task6-audit-user.md).

To confirm migration tracking, run:

```sql
SELECT current_database();
SELECT filename, checksum, applied_at
FROM public.schema_migrations
ORDER BY filename;
```

Expected: `current_database()` returns `postgres` (or the configured project
database name); after migrations 001-004, the tracking query returns four
filenames and 64-character SHA-256 checksums.

## Commands

| Command | Effect |
| --- | --- |
| `npm run db:status` | Shows applied and pending migration files; fails if applied checksums differ or files are missing |
| `npm run db:migrate` | Creates the tracking table and applies pending migrations in filename order |
| `npm run db:seed` | Runs each idempotent seed SQL file in its own transaction |
| `npm run db:seed-team` | Creates missing Supabase Auth and Superadmin profiles from ignored `db/seeds/team.csv` |
| `npm run db:issue-setup-links` | Rotates and prints one-time setup links for eligible accounts |
| `npm run db:seed-dev` | Adds fake Admin/User accounts only after strict development-target checks |
| `npm run db:seed-demo` | Adds idempotent S2-DBA-05 demo Customer, Product, and Price History rows only after development-target checks |
| `npm run db:reset-demo` | Soft-deletes only S2-DBA-05 demo rows after exact interactive confirmation |
| `npm run db:check-sql-secrets` | Checks staged SQL for encoded password hashes or password assignments |
| `npm run db:reset` | Drops and recreates a development database only after safety checks and interactive confirmation |

### Reset a local development database

Reset permanently deletes all data. It requires `ALLOW_DATABASE_RESET=true`, an exact `DEV_DATABASE_NAME` match, a target host of localhost or an exact hostname in `DEV_ALLOWED_HOSTS`, a separate maintenance `DATABASE_ADMIN_URL` on the same host and port, and an interactive terminal. The runner refuses production mode and non-interactive use.

**Never enable reset for a shared Supabase or production database.** The default `.env.example` disables reset and leaves the allowlist empty. For a local disposable database only, set the reset variables in `.env`, run `npm run db:reset`, and type the exact `RESET hope_erp_dev` confirmation. Apply migrations and seeds again afterward, then set `ALLOW_DATABASE_RESET=false`. For a disposable hosted Supabase test database, create a fresh project through the dashboard instead.

Rollback for this setup is by recreating a disposable development database/project. Migrations are forward-only; never manually delete migration history from a shared database.

## Team migration rules

- Never edit an applied migration; add a new numbered migration instead.
- Keep each pull request focused on one task. When schema and sample-data
  migrations are a single task, keep the related numbered files together.
- Pull the latest branch before choosing a migration number.
- Use zero-padded increasing numbers and snake_case, such as `001_create_customer.sql`.
  When extending an existing timestamp-named migration sequence, use
  `YYYYMMDDHHMMSS_description.sql` so the new file sorts after its prerequisites.
- If two people choose the same number, the author whose migration is still unapplied pulls the latest branch, renames their file to the next unused number, and updates their pull request. Never rename an applied migration.
- Do not add `BEGIN` or `COMMIT`; the runner wraps each migration and its tracking insert in one transaction.
- Keep seeds idempotent. Seeds are not recorded in `schema_migrations`, so the runner may execute them again.
- Never commit `.env`, `.env.local`, passwords, connection strings, or service-role keys.

## Troubleshooting

| Problem | What to check |
| --- | --- |
| Port in use | For hosted Supabase, use the exact host and port from **Connect**. For local PostgreSQL, check whether another service uses port `5432`; update the connection URL if needed. |
| Authentication failed | Check username, password, database, and port in the private connection URL. URL-encode reserved characters in the password. Ask the DB admin to verify the migration login; do not switch to a production credential. |
| Permission denied | Ask the DB admin to check the migration login's `CONNECT`, schema `USAGE, CREATE`, and required Supabase Auth grants. Do not use the public client key as a database password. |
| Migration checksum mismatch | Never edit or delete the applied file. Restore it from Git history and put changes in a new migration. |
| Wrong engine version | Supabase hosts PostgreSQL. The local alternative requires PostgreSQL 15 or newer; this runner is not configured for MySQL or SQLite. |
| PowerShell blocks `npm` | Run `npm.cmd` in PowerShell or switch the VS Code terminal to Command Prompt. Do not change the execution policy just for this project. |
| Hosted SSL connection fails | Use the Supabase-provided connection URI and keep `DATABASE_SSL=true`; verify the network permits the selected connection endpoint. |
