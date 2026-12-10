# Sprint 2 Bug Reports and Fix Verification

## Scope and evidence

This log records issues actually identified while writing and checking S2-TST-01 through S2-TST-05. Sprint 2 implementation findings refer to PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`; that code is not part of the `main` branch used as the base for these tester PRs.

The functional and database-backed cases could not be executed in an approved test environment. The two Product behavior findings below are source-review discrepancies against the requested test criteria, not claims of a live production incident. The test-suite finding is from an actual local run of the reviewed PR #131 source. No screenshots were captured and no fixes were confirmed or retested.

## Bug reports

### BUG-S2-01 — Product price validation accepts zero

- **Severity:** Medium
- **Status:** Open — source-level discrepancy; runtime/database behavior not independently verified
- **Affected area:** Product price add/edit validation
- **Evidence reference:** PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`; `lib/actions/products.ts` (`addProductPrice`, `editProductPrice`) and `lib/products/list.ts` (`getCurrentProductPrices`)
- **Screenshot/log reference:** No screenshot captured. Source-review evidence is the inclusive `unitPrice < 0` lower-bound check and the `"0"` numeric input accepted by the product price validators. No separate execution log retained.
- **Steps to reproduce:**
  1. In the reviewed Sprint 2 implementation, sign in with a user who has Product Price Add permission.
  2. Open the Product price form for an active product.
  3. Enter `0` (or `0.00`) as the price with a valid effective date and submit.
  4. Repeat with Product Price Edit permission on an existing price.
- **Expected result:** As specified in S2-TST-02, zero and negative prices are rejected with a validation message; no price history row is added or changed.
- **Actual result:** The reviewed client/server validation accepts zero; current-price calculation also treats zero as a valid price. The database path was not exercised.
- **Fix verification:** No fix confirmed. Retest add and edit with `0`, `0.00`, a negative value, and a valid positive value through both UI and server/database paths after a fix.

### BUG-S2-02 — Product page does not display browsable price history

- **Severity:** Medium
- **Status:** Open — missing requested UI behavior, observed by source inspection
- **Affected area:** Product price-history display
- **Evidence reference:** PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`; `lib/products/list.ts` selects price rows but reduces them to one current price per product; `app/(protected)/products/page.tsx` renders a `Current Price` column and price action forms, with no history list or history-view action.
- **Screenshot/log reference:** No screenshot captured; UI component inspection is the available evidence. No browser session or separate execution log is available.
- **Steps to reproduce:**
  1. In the reviewed Sprint 2 implementation, add two or more effective-dated prices for one product.
  2. Open the Product page and inspect that product's row and actions.
  3. Look for a control or view that exposes all historical prices and their dates.
- **Expected result:** The Product UI provides a way to view the product's price-history records and dates, including their ordering and preserved prior prices, as requested in S2-TST-02.
- **Actual result:** The page displays only the computed current price. The source loads price-history rows to calculate it but does not render a browsable history view.
- **Fix verification:** No fix confirmed. Retest with multiple effective-dated rows and verify users can view all required history details, ordering, and dates.

### BUG-S2-03 — Customer action test harness fails to load the price-form dependency

- **Severity:** Medium
- **Status:** Open — reproduced in the local test run on PR #131 source
- **Affected area:** Automated Customer action tests
- **Evidence reference:** PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`; `tests/customer-actions.test.mjs` `actionHarness()` dependency map does not provide `@/lib/customers/price-form`, while `lib/actions/customers.ts` imports it.
- **Screenshot/log reference:** No screenshot captured and no raw console log file retained. Reproduction command: `node --test` from the PR #131 worktree; observed summary: **44 passed, 7 failed**. The seven failures are in Customer action tests and report the missing `@/lib/customers/price-form` dependency.
- **Steps to reproduce:**
  1. Check out the referenced PR #131 source commit with its dependencies installed.
  2. Run `node --test`.
  3. Observe the Customer action test failures while the harness evaluates `lib/actions/customers.ts`.
- **Expected result:** The Customer action harness supplies its required dependencies (or imports are mocked through a reusable test helper), and the complete test run passes.
- **Actual result:** Seven Customer action tests fail during harness module loading because the dependency map throws for the newly imported price-form module; the full run reports 44 passing and 7 failing tests.
- **Fix verification:** No fix confirmed. Add the missing test dependency mock, rerun the focused Customer action test file, then rerun the complete test suite and record the actual counts.

## Fix-verification log

No reported issue has a verified fix at the time this report was prepared. Do not mark any report fixed until the relevant changes are available and the retest steps above pass. Database-backed cases, browser checks, and production behavior were not tested.

| Bug ID | Fix available? | Retest performed? | Result |
|---|---|---|---|
| BUG-S2-01 | Not confirmed | No | Open; retest pending |
| BUG-S2-02 | Not confirmed | No | Open; retest pending |
| BUG-S2-03 | Not confirmed | No | Open; retest pending |

## Tester activity log

- Customer cases (S2-TST-01): authored from reviewed Sprint 2 source; manual/database execution not available.
- Product and price-history cases (S2-TST-02): authored from reviewed Sprint 2 source; identified zero-price acceptance and missing history display; manual/database execution not available.
- Soft-delete/restore cases (S2-TST-03): mocked Product delete and restore suites on PR #131 passed **4/4 each**; database child-blocking behavior not verified. The full test run recorded **44 passed, 7 failed**.
- Permission cases (S2-TST-04): authored from rights helpers, actions, and UI; manual role/account execution not available.
- Sprint 1 regression checklist (S2-TST-05): authored from the Sprint 1 plan and current `main` implementation; functional execution not available.

## Blank report template

| Field | Value |
|---|---|
| Bug ID / title | |
| Severity / priority | |
| Environment / commit | |
| Preconditions | |
| Steps to reproduce | |
| Expected result | |
| Actual result | |
| Screenshot / log reference | |
| Status | |
| Fix commit | |
| Retest steps and result | |
