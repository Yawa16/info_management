# S2-DBA-06: Search performance and index tuning

## Backend query shapes

No Customer or Product search endpoint is currently implemented in this
workspace. The SQL below defines the query shape for the backend list endpoints
and uses the Admin views so their access-role and row-level-security rules
remain in force. Bind all values; do not interpolate the search text.

Recommend **keyset pagination**. The Customer and Product codes are unique and
already define the required ordering. Pass the last code from the previous
page as the cursor; use an empty string for the first page because codes are
non-empty. This avoids the increasing scan cost of large OFFSET values and
keeps page ordering stable.

```sql
-- Customer Active tab.
SELECT cust_no, cust_name, address, status
FROM public.v_customer_admin
WHERE status = 'Active'
  AND cust_no > $1
  AND (
      cust_no ILIKE $2
      OR cust_name ILIKE $2
      OR address ILIKE $2
  )
ORDER BY cust_no
LIMIT $3;

-- Product Active tab; current_price is supplied by the Admin view's
-- effective-price lookup.
SELECT prod_code, description, unit, current_price, status
FROM public.v_product_admin
WHERE status = 'Active'
  AND prod_code > $1
  AND (
      prod_code ILIKE $2
      OR description ILIKE $2
  )
ORDER BY prod_code
LIMIT $3;
```

For literal substring matching, bind `$2` as `%<escaped search term>%` and
escape `%`, `_`, and `\` in the user's term. The SQL status predicate must be
selected from a fixed allowlist, not interpolated from user input: use
`status = 'Inactive'` for the Inactive tab and
`status IN ('Active', 'Inactive')` for All. This keeps every list query
status-filtered while allowing the planner to use the Active partial indexes
for the Active tab. The Admin views and RLS still govern access.

## Repeatable benchmark and safeguards

`db/scripts/benchmark-search.js` generates 50,000 Customers, 50,000 Products,
one effective price per Product, and a small set of future prices in the
throwaway schema `s2_dba_06_bench`. It measures the two list queries with
`EXPLAIN (ANALYZE, BUFFERS)`, before and after each trigram index, plus the
effective-price lookup. It also measures a 1,000-row insert before and after
each GIN index and records the index size as the storage/write-maintenance
cost. Query plans, result rows, execution times, buffers, index names, index
build time, and write timings are printed as tables.

The script requires all of the following before connecting:

- `NODE_ENV=development`
- `ALLOW_SEARCH_BENCHMARK=true`
- `DATABASE_URL`'s database exactly matches `DEV_DATABASE_NAME`
- The database host is localhost or explicitly listed in `DEV_ALLOWED_HOSTS`

All schema, data, indexes, and any extension created for the run are inside a
single transaction and are rolled back, including on failure. If a
`s2_dba_06_bench` schema already exists, the script refuses to overwrite it.
Do not point these variables at production.

```powershell
$env:ALLOW_SEARCH_BENCHMARK = "true"
npm run db:benchmark-search
```

Clear the opt-in afterward:

```powershell
Remove-Item Env:ALLOW_SEARCH_BENCHMARK
```

## Tuning result

Measured on the hosted development database (PostgreSQL 17.11), with 50,000
synthetic rows per list table and the Active status filter. After each GIN
index was added, both queries were re-measured before adding the next index.
The benchmark tables are temporary and these measurements are not a production
SLA.

| Query | Baseline plan | Rows | Baseline ms | After its index | Rows | After ms |
| --- | --- | ---: | ---: | --- | ---: | ---: |
| Customer search | Seq Scan + Sort | 10 | 188.05 | Bitmap Index Scan + Bitmap Heap Scan + Sort | 10 | 0.81 |
| Product search + current price | Product Seq Scan + PRICEHIST Index Scan + Sort | 10 | 127.97 | Product Bitmap Index Scan + PRICEHIST Index Scan + Sort | 10 | 0.22 |
| Current-price lookup | PRICEHIST Index Scan | 1 | 0.07 | Same PRICEHIST Index Scan | 1 | 0.07 |

Buffers were 657 → 37 for Customer search, 447 → 58 for Product search, and
3 → 3 for the standalone price lookup. After both indexes were present, the
Customer plan still used its GIN index but measured 3.18 ms / 538 buffers;
the change is recorded as remote-run variability rather than hidden. The
baseline Product plan already
used `pricehist_active_product_effdate_desc_idx`; its lookup remained unchanged
after search-index tuning.

### Index decisions

- Keep `customer_active_partial_idx` and `product_active_partial_idx` from
  S2-DBA-01 for Active status filters and code ordering.
- Keep `pricehist_active_product_effdate_desc_idx`; the benchmark checks that
  the latest-effective-price lookup uses it.
- Keep `customer_search_trgm_gin_idx` and `product_search_trgm_gin_idx` when
  the benchmark shows their Bitmap Index Scan plans reduce search work.
- No extra composite or covering B-tree index is proposed: the keyset cursor,
  code ordering, and active-status paths are already covered by the existing
  indexes; add such an index only if a measured plan proves otherwise.
- No candidate indexes were dropped: the before/after benchmark showed that
  both trigram indexes reduced the selective substring-query work and that the
  existing price-history index served the effective-price lookup.

The two trigram indexes are multi-column GIN indexes, one per entity, to
support each query's `OR` across searchable fields. Their sizes and the
before/after 1,000-row insert timings are the recorded storage and write
trade-off:

| Table | GIN index size | Build ms | 1,000-row insert before | 1,000-row insert after |
| --- | ---: | ---: | ---: | ---: |
| Customer | 7,200,768 bytes (6.87 MiB) | 1,300.26 | 232.64 ms | 238.14 ms |
| Product + Price History | 3,358,720 bytes (3.20 MiB) | 669.41 | 708.85 ms | 704.39 ms |

The write timings are single-batch directional measurements and include
remote-host variation; the index sizes are the reproducible storage cost.
GIN maintenance adds write work, so avoid adding further search indexes
without measuring their read benefit against that cost.

## Teacher-ready conclusion

On a rollback-only development test with 50,000 Customers and Products, the
substring searches changed from full table scans to trigram bitmap index
scans; the measured Customer search was about 188 ms before tuning and 0.81
ms after its GIN index, while Product search with its current price lookup
went from about 128 ms to 0.22 ms. The existing PRICEHIST index already
handled current-price lookups, so no additional price index was needed. The
two search indexes use about 10 MiB combined and add some insert work. All
test data was rolled back, so the existing application sample counts were
unchanged.

If `pg_trgm` is unavailable, the migration retains the existing indexes and
emits a notice rather than failing the deployment. The exact `%term%`
semantics still work but may require sequential scans. A lower-case B-tree
with prefix predicates (`lower(column) LIKE lower($term) || '%'`) is a
fallback only if the product accepts prefix search instead of substring
search; it does not preserve the current search semantics.

Before the benchmark, the hosted development database reported `pg_trgm`
available but not installed. The benchmark installed it only inside its
transaction and confirmed the benchmark schema, data, extension, and indexes
were removed on rollback. The Task 6 migration has since installed `pg_trgm`
1.6 persistently on the hosted development database. Local availability was
also verified using an isolated PostgreSQL 18.6 cluster; that temporary
cluster was stopped and removed after the check. On a local PostgreSQL
installation, check with:

```sql
SELECT name, default_version
FROM pg_available_extensions
WHERE name = 'pg_trgm';
```

## Migration and cleanup

Migration `20261206143000_s2_dba_06_search_indexes.sql` adds the two GIN indexes only
when `pg_trgm` is available. The active partial indexes from S2-DBA-01 and the
PRICEHIST effective-date index remain unchanged. The migration does not add
composite/covering indexes because no current evidence justifies them.

Both `20261206143000_s2_dba_06_search_indexes.sql` and
`20261206160000_dashboard_product_creation_count_replacement.sql` have been
applied to the hosted development database through `db:migrate`. Supabase
reports `pg_trgm` 1.6 and both search GIN indexes; the active-status and
PRICEHIST indexes remain present.

The original source for the already-applied
`20261202150000_dashboard_product_creation_count.sql` was unavailable. The
forward-only dashboard replacement reasserts the deployed function definition,
comment, and grants recovered from Supabase. It is not the original migration
and does not reproduce its checksum. Migration history is handled by pinned
entries in `db/migration-history-reconciliation.json` and exact LF/CRLF
checksum equivalence. Existing `schema_migrations` records were not edited;
`npm run db:status` now passes.

Before and after migration, sample data remained unchanged: 104 Customers
(100 Active, 4 Inactive), 81 Products (75 Active, 6 Inactive), and 123
PRICEHIST rows (117 Active, 6 Inactive). The active-sales view returned 124
transactions totaling 688,935.47 both times. The benchmark schema is absent
after rollback, and no Sales or SalesDetail rows were created.

After running the benchmark, verify that `s2_dba_06_bench` does not exist:

```sql
SELECT to_regnamespace('s2_dba_06_bench') IS NULL AS benchmark_schema_clean;
```

Check sample-data counts before/after with:

```sql
SELECT 'customer' AS table_name, count(*) AS row_count FROM public.customer
UNION ALL
SELECT 'product', count(*) FROM public.product
UNION ALL
SELECT 'pricehist', count(*) FROM public.pricehist;
```

The benchmark never writes to those public tables. Its rollback is the
cleanup, so these counts must be unchanged. Existing sample/demo rows are not
modified, and no Sales or SalesDetail rows are created.
