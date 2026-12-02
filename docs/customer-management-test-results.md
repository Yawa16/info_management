# Customer Management Test Cases and Results

Issue: [#87 — Test Cases for Customer Management Module](https://github.com/Yawa16/info_management/issues/87)

## Scope and environment

- Tested the Customer list and create/edit code from commit `9da068cc` on the Task 2 development branch. This code includes the Customer list work from Task 1.
- Environment: Windows, Node.js `v24.22.1`, isolated local worktrees.
- `npm ci` completed for the isolated test worktree. npm reported 8 dependency audit advisories (7 moderate, 1 critical); dependency remediation was outside this task and was not performed.
- No development database or test accounts were configured or used. PR notes identify the shared database as production, so it was not used for testing.
- The Customer module is not present on `main`; the relevant implementation is still on open development PRs #83 and #103. Browser/database scenarios below are therefore not claimed as executed.
- No screenshots or live application results were produced in this run.

## Automated checks executed

| Check | Command | Result |
|---|---|---|
| Customer unit tests | `node --test tests/customer-actions.test.mjs tests/customer-form.test.mjs tests/customer-list.test.mjs` | **PASS** — 9 tests passed, 0 failed. |
| TypeScript | `npm.cmd run typecheck` | **PASS** — exited successfully. |
| Lint | `npm.cmd run lint` | **PASS** — exited successfully. |
| Customer SQL integration test | `supabase/tests/customer_form.sql` | **NOT RUN** — requires an approved test database with the Customer migration applied. |

## Test cases

`PASS` below means the named automated test passed at unit/query-builder level; it does not mean the UI or a live database flow was verified. End-to-end cases are tracked separately.

| ID | Scenario and steps | Expected result | Actual result / evidence | Status |
|---|---|---|---|---|
| CM-UNIT-01 | Build a regular User customer-list query with `status=All`. | Query still restricts results to Active customers and does not request manager-only Status/Stamp fields. | `tests/customer-list.test.mjs`: query uses `status=eq.Active` and selects only customer number, name, address, and payment terms. | PASS |
| CM-UNIT-02 | Build a manager query for Inactive customers and inspect counts and selected fields. | Inactive filter, status counts, pagination, and manager metadata are included. | `tests/customer-list.test.mjs`: mocked query confirms Inactive status, counts, pagination offset, and Status/Stamp selection. Admin and Superadmin authentication were not separately exercised. | PASS |
| CM-UNIT-03 | Search using ordinary text and search text containing filter syntax and LIKE wildcards. | Search covers customer number, name, address, and payment terms; input cannot alter the query or act as a wildcard. | `tests/customer-list.test.mjs`: expected search fields are included and special characters are escaped. | PASS |
| CM-UNIT-04 | Validate a name with surrounding whitespace and optional address/payment terms. | Name is trimmed and supported optional values are accepted. | `tests/customer-form.test.mjs`: normalized values match the expected output. | PASS |
| CM-UNIT-05 | Submit a missing/blank name, overlong fields, or an unsupported payment term. | Server validation rejects invalid values before saving. | `tests/customer-form.test.mjs`: missing name, name/address length limits, and invalid terms are rejected. The browser's validation display was not tested. | PASS |
| CM-UNIT-06 | Call create/edit actions without the corresponding right, then submit invalid values with a right. | Unauthorized or invalid requests return an error and do not call the database RPC. | `tests/customer-actions.test.mjs`: denied create/edit and invalid submissions do not reach the RPC. | PASS |
| CM-UNIT-07 | Submit valid create/edit values with the right. | Server passes the authenticated actor and validated fields to the save RPC and refreshes the list. | `tests/customer-actions.test.mjs`: mocked RPC receives the expected actor and fields; list revalidation is requested. Database persistence was not tested. | PASS |
| CM-E2E-01 | Sign in separately as Admin and Superadmin; open the customer list and compare visible rows and columns against approved test data. | Each role sees the expected customer records and manager-only fields. | No approved test account/database was available; no browser run. | BLOCKED |
| CM-E2E-02 | As Admin and Superadmin, select Active, Inactive, and All. | Each filter returns the matching records and accurate counts. | Query behavior is unit-tested, but role-specific UI and database results were not exercised. | BLOCKED |
| CM-E2E-03 | Sign in as a regular User; inspect the list and manually request the All filter. | Only Active customers are returned; Status and Stamp remain hidden. | Query restriction is unit-tested; authenticated browser/database behavior was not exercised. | BLOCKED |
| CM-E2E-04 | Search real test records by customer number, name, address, and payment terms. | Matching records appear as the user types; non-matching searches show the empty state. | Query construction is unit-tested; actual rendered results and empty state were not exercised. | BLOCKED |
| CM-E2E-05 | Create a Customer with valid values and inspect its generated number, status, stamp, and refreshed list. | A unique sequential number is generated; the Customer is Active and visible after save. | No browser or database test was run. | BLOCKED |
| CM-E2E-06 | Submit missing/invalid values in the Add Customer form. | Required-field and payment-term errors are clear; no record is created. | Server validation is unit-tested; form feedback and database state were not exercised. | BLOCKED |
| CM-E2E-07 | With an existing generated number in the approved test database, create customers sequentially and concurrently. Customer numbers are server-generated rather than entered in the form. | Each successful create receives a unique number; existing rows are not overwritten. Any rejected create returns a clear error without changing existing data. | SQL integration test was not run; duplicate/concurrent generation behavior remains unverified. | BLOCKED |
| CM-E2E-08 | Edit an existing Active test Customer and refresh the list. | Updated fields and edit stamp persist and display correctly. | The mocked action path is unit-tested; live persistence and UI refresh were not exercised in a browser. | BLOCKED |

## Defects and open verification

- No application defect was confirmed by the unit tests.
- Role-specific UI behavior, actual customer data, form feedback, database persistence, and duplicate-number handling still need verification on a DB Admin-approved development database with approved test accounts.
- The SQL test checks ordinary sequential number generation but was not run here; it does not verify concurrent creates. The issue's duplicate-number acceptance criterion remains open until an appropriate database scenario is executed and its result recorded.

## Summary

The existing customer list, form validation, and server-action unit tests pass, as do typecheck and lint. This is partial verification, not completion of all Issue #87 acceptance criteria. Run the blocked browser and SQL cases in an approved test environment and update their actual results/statuses before marking the task complete.
