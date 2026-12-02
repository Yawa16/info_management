# Sprint 2 Tester Results

Issues: [#87 Customer](https://github.com/Yawa16/info_management/issues/87), [#88 Product and Price History](https://github.com/Yawa16/info_management/issues/88), [#89 Soft Delete and Restore](https://github.com/Yawa16/info_management/issues/89), [#90 Permissions](https://github.com/Yawa16/info_management/issues/90), and [#91 Sprint 1 Regression](https://github.com/Yawa16/info_management/issues/91).

## Scope and evidence

- The Customer-only results for Issue #87 are in [`customer-management-test-results.md`](./customer-management-test-results.md). Its nine focused unit tests, typecheck, and lint passed on customer feature commit `9da068cc`.
- Additional Customer, Product, price-history, soft-delete, restore, and permission unit tests were run on commit `7ef06dba` (head of [PR #131](https://github.com/Yawa16/info_management/pull/131)) in an isolated worktree.
- No browser session or database integration test was run for these additional issues. The local database configuration was not used because its target was not confirmed as an approved test environment.

## Automated checks

| Check | Result | Evidence |
|---|---|---|
| Feature unit tests | **FAIL: 44 passed, 7 failed** | `node --test tests/*.test.mjs` on `7ef06dba`. All seven failures are in `tests/customer-actions.test.mjs`; its VM harness throws `Unexpected dependency: @/lib/customers/price-form` before the relevant assertions run. The action module imports this dependency, but the test harness does not mock it. |
| TypeScript | **PASS** | `npm run typecheck` on `7ef06dba`. |
| Lint | **PASS** | `npm run lint` on `7ef06dba`. |
| Browser and live database checks | **NOT RUN** | No approved test account/database was confirmed for this run. |

The seven unit-test failures are a test-harness regression, not evidence that the Customer actions themselves fail at runtime. Add the missing dependency mock and rerun the suite before treating those cases as verified.

## Issue #88 - Product and Price History

| Scenario | Result | Evidence / limitation |
|---|---|---|
| Product list, search, Active/Inactive filtering, and role-specific query fields | **PASS - unit** | Product-list tests passed for manager filters/counts, regular-user Active-only results, invalid status restrictions, and escaped search input. |
| Product create/edit validation and action authorization | **PASS - unit** | Product-form tests passed for valid/invalid values and `PRODUCT_ADD` / `PRODUCT_EDIT` checks. |
| Add/Edit/Delete price permissions and validation | **PASS - unit** | Product-price tests passed for exact `PRODUCT_PRICE_*` rights and invalid inputs; Customer price tests passed for the corresponding exact Customer price rights. |
| Current price and effective-date selection | **PASS - unit** | Tests selected the latest eligible effective date and excluded future/deleted rows. |
| Rendered history, actual price persistence, and effective dates in the application | **NOT RUN** | Requires browser access to the application and an approved test database. |

## Issue #89 - Soft Delete, Restore, and Child Records

| Scenario | Result | Evidence / limitation |
|---|---|---|
| Product soft delete and restore authorization/actions | **PASS - unit** | Product delete and restore tests passed for action-level rights, RPC arguments, list refresh, invalid input, and database-error handling. |
| Preserve Product price history through delete/restore | **PASS - unit** | Tests confirm the actions do not call price-history mutation RPCs. They do not prove live database rows are preserved. |
| Block deletion when active child records exist | **NOT VERIFIED live** | The unit test covers display of the active-sales restriction returned as a database error; the actual referential-integrity rule was not exercised. |
| Customer delete/restore and child-record behavior | **BLOCKED** | The Customer action tests could not reach their assertions because the test harness lacks the `@/lib/customers/price-form` mock. No browser/database test was run. |

## Issue #90 - Customer and Product Permissions

| Scenario | Result | Evidence / limitation |
|---|---|---|
| Product Add/Edit/Delete and manager-only Restore | **PASS - unit** | Product action tests passed for the required rights/roles and refused invalid requests. |
| Product and Customer price Add/Edit/Delete rights | **PASS - unit** | Price-action tests passed for the separate exact right codes. |
| Customer Add/Edit/Delete/Restore rights | **BLOCKED** | The shared Customer action test harness fails at module loading due to the missing price-form mock. |
| Real users with mixed permission combinations; hidden UI controls and direct requests | **NOT RUN** | Requires approved test accounts and browser/database access. Unit mocks do not establish end-to-end authorization. |

## Issue #91 - Sprint 1 Regression

| Scenario | Result | Evidence / limitation |
|---|---|---|
| Static/type and lint checks on the feature branch | **PASS** | Typecheck and lint both passed. |
| Customer/Product unit tests | **PARTIAL** | 44 of 51 passed; seven Customer action tests fail in the harness as detailed above. |
| Login, role-based dashboard, navigation, database connectivity, and existing-data retrieval | **NOT RUN** | No authenticated browser session or approved database target was used. |

## Bug report and fix verification

- The earlier bug-report task, [Issue #11](https://github.com/Yawa16/info_management/issues/11), is already closed as completed.
- New finding from this run: **Customer action unit-test harness is missing a mock for `@/lib/customers/price-form`**. Reproduction: on `7ef06dba`, run `node --test tests/*.test.mjs`. Expected: the Customer action cases execute and the suite passes. Actual: seven Customer action tests fail at harness setup with `Unexpected dependency: @/lib/customers/price-form`; 44 other tests pass.
- This finding needs a developer test-harness fix and a rerun. No fix was available to verify during this run.

## Overall status

Issues #88-#91 are **partially tested**, not complete. Unit-level Product/price checks pass, but Customer action tests have a reproducible test-harness failure, and browser/database acceptance checks remain unverified. Keep the testing work in draft until the harness is fixed and the remaining scenarios are run against an approved development environment.
