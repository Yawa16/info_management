# S4-DBA-03: Report queries

The migration creates normalized, read-only report views. Sales-derived
reports use `public.v_saleline`, which already limits rows to Active detail
lines on Active sales and applies the Active price effective on each sale
date. `public.v_report_sale_totals` calculates each sale from those lines and
returns `NULL` when any eligible line has no price; it never reports a partial
sum.

`public.v_report_product_master_list` includes active products and obtains
current price through `v_product_current_price`, which excludes future prices.
The employee reports distinguish an Active employee record from employment
status: `sep_date` is a separation date, not a soft-delete marker. Active
Employees includes a person through their separation date (`sep_date >=
CURRENT_DATE`); All Employees includes separated people but excludes
soft-deleted employee records. Job History includes Active history rows for
visible Active employee records, including separated employees, ordered by
effective date in the query.

Top Customers ranks active customers by total sale amount, Top Products ranks
active products by quantity, and Top Sales ranks by derived sale total. The
date range is inclusive and must have `start_date <= end_date`; `top_n` must
be positive. Top Customers and Top Sales omit totals that cannot be fully
priced, avoiding partial or misleading rankings. Ties use a stable
code/transaction-number ordering.

## Running the queries

The query resource is `db/reports/s4_dba_03_report_queries.sql`. Run it with
`psql` and bind `emp_no` for Employee Job History plus `start_date`, `end_date`,
and positive `top_n` values for the Top reports. These queries are SELECT-only.
Run them through the existing report authorization checks; the new views are
granted only to `service_role`, and do not add direct-client access or RLS
policies. Every view is `security_invoker`; existing table RLS remains enabled.

## Verification

Run:

```powershell
npm run db:verify-s4-dba-03
```

The runner requires the configured Development database allowlist. It applies
the view migration, executes read-only assertions, and runs all seven report
queries with Development-derived parameters inside a transaction, then rolls
back on success or failure. It refuses Production and does not insert, update,
or delete report data.
