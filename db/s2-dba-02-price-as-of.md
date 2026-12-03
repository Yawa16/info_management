# S2-DBA-02: Product price as of a date

Migration `migrations/009_s2_dba_02_price_as_of.sql` adds the following
effective-date price queries:

- `get_price_as_of(prod_code, as_of)` returns the latest active price effective
  on or before the requested date, or `NULL` when none exists. It is marked
  `STABLE` because it reads database tables.
- `v_product_current_price` exposes each product's price as of `CURRENT_DATE`.
- `get_prices_as_of(as_of)` returns every product, including products without
  a qualifying price, for the Product Master List report.
- `v_saleline` prices each sales detail row on its sale date and includes only
  active detail rows on active sales.

Inactive price-history rows are ignored because they represent withdrawn or
soft-deleted prices, not prices valid for a sale. This also prevents an
inactive row from incorrectly winning as the latest effective price.

Run the rollback-only verification after applying the base-table schema,
sample seed, and migration:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s2_dba_02.sql
```

The verification uses isolated `VFY-` fixture IDs, checks before-first,
effective-date boundary, inactive-price, future-price, and sales-line cases,
then rolls back all fixture writes. It reports the guide's expected prices
(P-001 `13.75`, P-002 `48.50`, P-003 `28.00`, P-005 `2.35`, P-004 `null`)
and sales totals (T-001 `234.50`, T-002 `140.00`, T-003 `510.00`, combined
active total `884.50`).
