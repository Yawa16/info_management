# S4-DBA-02: Payment balance view

The `public.v_sale_balance` view reports one row per sale with eligible active
detail lines:

- `trans_no`
- `sale_total`
- `payments_received`
- `outstanding_balance`

Sale totals are aggregated from `public.v_saleline` before payments are joined.
Payments are independently summed by sale and only `Active` payments count.
This avoids multiplying line totals when a sale has multiple lines and multiple
payments. A sale with no Active payments remains in the view with
`payments_received = 0` and its full total outstanding. Inactive sales and
detail lines are already excluded by `v_saleline`; Inactive payment rows are
excluded in the payment aggregate.

If an eligible line has no applicable price, `sale_total` and
`outstanding_balance` remain `NULL` rather than reporting a partial total.
Sales with no eligible detail lines do not appear, matching the S4-DBA-01
sales-total query.

The view uses `security_invoker` and `security_barrier`, so it does not bypass
the caller's existing RLS policies. The migration does not alter table
policies or disable RLS.

Apply the migration through the repository's migration process once the
prerequisite migration history is installed. To verify the view and cover
the existing active sales, payment totals, multi-line/multi-payment cases,
RLS, and the zero-payment fallback, run:

```powershell
npm run db:verify-s4-dba-02
```

The verification runner requires the configured Development database allowlist.
It applies the view inside a transaction, reads the existing Development data,
and rolls the view back on success or failure. It refuses to connect in
Production and does not insert or alter payment records. The standard sample
seed has no payment rows, so the view remains valid with no receipts; the
verification also checks the zero-payment `LEFT JOIN`/`COALESCE` behavior.
