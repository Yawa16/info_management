# S4-DBA-01: Sales totals and line amount queries

The existing `public.v_saleline` view supplies the eligible sales lines. It
includes only Active detail rows belonging to Active sales and derives each
unit price from the latest Active `PRICEHIST` row effective on that sale's
date. Because the lookup uses the sale date, later price changes do not
rewrite historical sale amounts.

No new schema object or migration is needed. The view was introduced by
`migrations/009_s2_dba_02_price_as_of.sql` with `security_invoker = TRUE`,
so the caller's existing table permissions and row-level security policies
remain in effect.

## Line amounts

```sql
SELECT
    trans_no,
    prod_code,
    quantity,
    unit_price,
    line_total,
    cust_no,
    sales_date
FROM public.v_saleline
ORDER BY trans_no, prod_code;
```

`line_total` is derived as `quantity * unit_price`; it is not stored in
`SALESDETAIL`.

## Sale totals and active-sales total

```sql
SELECT
    trans_no,
    CASE
        WHEN COUNT(*) = COUNT(line_total) THEN SUM(line_total)
        ELSE NULL
    END AS sale_total
FROM public.v_saleline
GROUP BY trans_no
ORDER BY trans_no;
```

```sql
SELECT
    CASE
        WHEN COUNT(*) = COUNT(line_total) THEN SUM(line_total)
        ELSE NULL
    END AS active_sales_total
FROM public.v_saleline;
```

The totals aggregate only the eligible lines already exposed by the view.
If any eligible line has no applicable price, its sale total is `NULL` rather
than a partial sum. Transactions without eligible lines, including inactive
sales, do not appear in the grouped result.

## Verification

Run against Development after the sales schema and the existing S2 price-as-of
migration are installed:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s4_dba_01.sql
```

The read-only verification checks line amount calculations, excludes
inactive sales/details, and checks RLS/security-invoker settings. It compares
sale-date prices with `PRICEHIST` and confirms that a historical line remains
priced at its sale-date price when a later Active price with a different
amount exists in the data. If there is no such later-price case, the script
reports that limitation while still checking every available sales line. It
performs no fixture writes.
