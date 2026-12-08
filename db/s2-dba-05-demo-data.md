# S2-DBA-05 Customer, Product, and Price demo data

## Development-only seed

Configure the private development environment:

```dotenv
NODE_ENV=development
ALLOW_DEMO_SEED=true
DEV_DATABASE_NAME=postgres
DEV_ALLOWED_HOSTS=aws-0-eu-west-1.pooler.supabase.com
```

Run the seed twice to verify idempotency:

```powershell
npm.cmd run db:seed-demo
npm.cmd run db:seed-demo
```

The seed refuses production mode, a database-name mismatch, a host outside
`DEV_ALLOWED_HOSTS`, or a missing `ALLOW_DEMO_SEED=true` flag. It does not run
through generic `npm run db:seed`; the guide seed and user catalogue remain
separate.

The seed creates:

- Customers `C-006` through `C-025`: 20 total, 18 Active and 2 Inactive.
- Products `P-008` through `P-027`: 20 total, 18 Active and 2 Inactive.
- Two dated prices for most demo products, a future `P-024` price, an inactive
  deleted `P-023` price, and no price for `P-027`.
- Philippine-style company names and addresses, mixed payment terms, varied
  units, and named demo `CREATED`, `EDITED`, and `DELETED` stamps.

No demo Customer or Product is referenced by Sales or SalesDetail.

## Demo reset

The reset soft-deletes only registered demo rows, additionally constrained to:

- customers `C-006` through `C-025`;
- products `P-008` through `P-027`;
- price-history rows whose exact product/effective-date key is registered for
  those demo products.

The reset aborts before changing data if an active Sale references a registered
demo Customer or an active SalesDetail row references a registered demo
Product (including when its parent Sale is inactive). It holds locks on the
affected catalogue and sales tables during the check and reset. Database
triggers remain enabled, and registry entries are preserved so that a later
idempotent seed can safely restore the demo data.

Before running the reset, set `DEMO_RESET_ACTOR` in the private development
environment to the email of an active, approved application user whose effective
rights include `CUSTOMER_DELETE`, `PRODUCT_DELETE`, and
`PRODUCT_PRICE_DELETE`. The script sets this identity transaction-locally and
checks all three rights before changing rows; a Development Superadmin normally
has the required permissions.

Run:

```powershell
npm.cmd run db:reset-demo
```

The command refuses production/non-development targets and requires an
interactive exact confirmation:

```text
RESET-DEMO postgres
```

It is a soft reset: demo rows remain in history with `Inactive` status and are
not physically deleted. Existing guide or legacy rows outside the registered
demo ranges are untouched.

Run the reset safety checks locally with:

```powershell
node --test db/scripts/reset-demo.test.js
```

## Verification

After seeding, run:

```powershell
psql "$env:DATABASE_URL" -v ON_ERROR_STOP=1 -f db/verification/verify_s2_dba_05.sql
```

On an approved development database, run `npm.cmd run db:seed-demo` twice and
then the verification command above. Confirm the second run remains
idempotent and that the verifier reports all checks as `PASS`. Do not run these
commands against Production.

### Development verification run

On 2026-12-06, the guarded demo seed was run twice against the approved
development database; both runs completed successfully. The verification
script's checks passed and its transaction rolled back:

- 20 demo customers (18 Active, 2 Inactive) and 20 demo products (18 Active,
  2 Inactive).
- 39 demo price-history rows, including one inactive price; P-024's future
  price was excluded from today's price, and P-027 has no price history.
- 17 active demo products have a current price today.
- No demo Sales or SalesDetail rows were added.
- The active-sales total matched the pre-seed snapshot.

The verifier reported that T-001, T-002, and T-003 are absent from this legacy
development database, so their guide totals could not be asserted in this run.

The verifier expects:

| Check | Expected |
| --- | --- |
| Demo customer count/status | 20 total; 18 Active; 2 Inactive |
| Demo product count/status | 20 total; 18 Active; 2 Inactive |
| Demo price rows | 39 including P-024 future price |
| Inactive deleted price | P-023/2026-06-01 |
| P-023 current price | Older P-023/2025-01-01 remains active |
| Future price behavior | P-024/2027-01-01 is not current today |
| P-027 current price | NULL |
| Active demo products with current price | 17 |
| Demo sales/sales-detail references | 0 |
| Sales totals | Snapshot unchanged; guide totals remain 234.50, 140.00, 510.00, 884.50 if guide fixtures exist |

The seed stores the pre-seed database-wide Active-sales total in
`public.s2_dba05_demo_state`. The verifier compares it with the post-seed
total, proving that the demo rows did not affect sales totals. This shared
legacy database may not contain T-001 through T-003; when guide fixtures are
absent, the verifier reports that gap instead of manufacturing guide data.

## Screenshot checklist

Customer screen:

```sql
SELECT cust_no, cust_name, address, pay_terms, status
FROM public.customer
WHERE cust_no BETWEEN 'C-006' AND 'C-025'
ORDER BY cust_no;
```

Capture:

- Active Customers count/tab with C-006 through C-023 visible.
- Inactive Customers count/tab showing C-024 and C-025.
- All Customers count/tab showing C-006 through C-025.

Product screen:

```sql
SELECT prod_code, description, unit, status,
       current_price
FROM public.v_product_admin
WHERE prod_code BETWEEN 'P-008' AND 'P-027'
ORDER BY prod_code;
```

Capture:

- Active Products count/tab showing P-008 through P-024 and P-027.
- Inactive Products count/tab showing P-025 and P-026.
- All Products count/tab showing P-008 through P-027.
- P-027 as NULL/no current price.
- P-024 future price ignored today.

Price history screen for P-024:

```sql
SELECT eff_date, unit_price, status
FROM public.v_pricehist_admin
WHERE prod_code = 'P-024'
ORDER BY eff_date;
```

Price history screen for P-023:

```sql
SELECT eff_date, unit_price, status
FROM public.v_pricehist_admin
WHERE prod_code = 'P-023'
ORDER BY eff_date;
```
