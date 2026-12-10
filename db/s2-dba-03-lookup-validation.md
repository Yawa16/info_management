# S2-DBA-03: Lookup tables and validation constraints

Migration `migrations/010_s2_dba_03_validation_constraints.sql` adds the
`pay_terms` and `unit_of_measure` lookup tables and foreign keys from Customer
and Product. Their active values are:

- Payment terms: `Net 15`, `Net 30`, `Net 45`, `COD`, `Prepaid`
- Units: `pcs`, `can`, `pair`, `meter`, `box`, `kg`, `liter`

Apply this migration only to an approved non-production development database.
It normalizes existing values and changes schema constraints; production
deployment is not authorized by this task.

Both tables have RLS enabled. Authenticated users can read active lookup
values; service-role database access is granted `SELECT`. Inactive lookup
values remain referentially valid for existing records, while the read
policies keep them out of active-value selectors.

The migration normalizes the approved legacy values (`30D` to `Net 30`,
`45D` to `Net 45`, and `ea`/`pc` to `pcs`) and trims leading/trailing
whitespace from Product descriptions. It requires nonblank, trimmed customer
names and Product descriptions, a non-null effective date and unit price, and
a positive unit price; zero is rejected. Existing check constraints that
conflict with the lookup foreign keys or positive-price rule are replaced.
Other status/deletion checks are preserved.

Forward-only migration
`20261210093500_s2_dba_03_positive_unit_price.sql` replaces the temporary
nonnegative check after migration 010 has already been applied and sends
`NOTIFY pgrst, 'reload schema';` for PostgREST lookup and view discovery.

Customer IDs such as `C0001` and Product codes such as `AD0001` are retained.
The requested `C-###` and `P-###` format checks are intentionally omitted:
changing legacy primary keys would require a separately reviewed remapping of
related foreign keys and application references. No key or reference is
rewritten by this migration.

## Preflight and verification

Run the read-only preflight before applying migration 010:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s2_dba_03_preflight.sql
```

Proceed only when `blocking_issue_count` is `0`. The report also shows the
approved normalization counts and the number of legacy IDs whose format
checks are omitted. Rows with unfixable blank values, missing prices/dates,
or unrecognized lookup values must be resolved before migration.

After applying the migration, run the rollback-only validation:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s2_dba_03.sql
```

It reports each validation as `PASS` or `FAIL`; all results should pass. The
test updates are enclosed in a transaction and rolled back. It checks lookup
acceptance/rejection, name and description validation, NULL, negative, and zero
price rejection, positive-price acceptance, lookup table RLS, and the expected
active lookup values. Run this rollback-only test on the development database,
not production. Neither the test nor migration rewrites identifiers.
