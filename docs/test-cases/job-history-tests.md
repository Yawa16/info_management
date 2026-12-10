# S3-TST-03 — Job History Test Cases

## Scope and evidence

- **Repository base:** `main` (`Yawa16/info_management`).
- The base schema defines `jobhistory` effective-dated records with `emp_no`, `job_code`, `dept_code`, `eff_date`, `salary`, `status`, and `stamp` in `db/migrations/001_create_hope_base_tables.sql`.
- **Job History rights:** `HR_JOB_HISTORY_VIEW`, `HR_JOB_HISTORY_ADD`, `HR_JOB_HISTORY_EDIT`, and `HR_JOB_HISTORY_DELETE` are seeded in `db/migrations/003_create_user_management_schema.sql`.
- **Implementation references:** Employee Job History PR #190, employee profile/timeline PR #279, and Job History view authorization PR #281. These features may not be fully integrated on the clean `main` base; execute against an approved build containing the implementation and migrations.
- Manual, browser, database-backed, and API cases below were **not executed**. Source-level evidence was reviewed only; no live data or migration application is claimed.

## Test data and preconditions

Use an approved development/test database and disposable employees. Prepare one employee with a hire date before each test date, at least two active Jobs and Departments, and existing history records for past, current, and future effective dates. Do not use Production. Prepare Superadmin, Admin, and regular Users with and without each Job History right.

| ID | Description | Preconditions | Steps | Expected Result | Actual Result | Status |
|---|---|---|---|---|---|---|
| JH-01 | Create history for a Job change | Employee and active Job/Department fixtures exist; user has Add or Edit right as required. | Change the Employee's Job through the supported Employee edit flow and assign a valid effective date. | A new effective-dated history row is created for the changed Job; the old row remains unchanged and is not overwritten. | Not yet executed | Not yet executed |
| JH-02 | Create history for a salary change | Employee has an existing salary/history row; user has Edit or Add right. | Change only the salary and save with a valid effective date after the previous row. | A new history row stores the new salary and effective date; earlier salary records remain preserved. | Not yet executed | Not yet executed |
| JH-03 | Create history for Department change | Employee has an existing assignment and at least two active Departments. | Change Department only, save with a valid new effective date, then reload history. | **Blocked:** no pass/fail expectation is approved until the product owner confirms whether a Department-only change creates a new dated row or edits the existing row. Do not infer either behavior. | Not run — blocked pending product confirmation | Blocked |
| JH-04 | Past effective date | Employee hire date is earlier than the selected date. | Add a history record with a valid past date; add another row for an even earlier date. | The past record is accepted only at or after the employee hire date and appears in chronological effective-date order. | Not yet executed | Not yet executed |
| JH-05 | Present effective date | Employee is active and available for a history update. | Add or edit a history record using today's date. | The record is valid and becomes the current active assignment for today if it is the latest applicable row. | Not yet executed | Not yet executed |
| JH-06 | Future effective date | Employee and active Job/Department exist. | Add a history record effective after today; inspect the current assignment and history list. | The future row is retained and displayed, but it does not replace the current assignment until its effective date. | Not yet executed | Not yet executed |
| JH-07 | Impossible and malformed dates | Employee is available. | Submit `2026-02-30`, text, an invalid format, and a blank date. | All malformed/invalid dates are rejected and no history row or audit stamp is created. | Not yet executed | Not yet executed |
| JH-08 | Effective date before hire date | Employee has a known hire date. | Submit an active history record with a date before the hire date. | The server rejects the effective date and no row is added or changed. | Not yet executed | Not yet executed |
| JH-09 | Duplicate effective date | Employee already has an active row for the chosen date. | Try Add for the same date; then try Edit that changes another row to the same date. | Duplicate effective-date combinations are rejected and existing records are unchanged. | Not yet executed | Not yet executed |
| JH-10 | Out-of-order effective date | Employee has latest active history dated later than the candidate date. | Add or edit a row to a date earlier than or equal to the latest assignment. | **Blocked:** confirm whether backdated additions/edits are allowed and how same-date rows are handled before asserting acceptance or rejection. | Not run — blocked pending product confirmation | Blocked |
| JH-11 | Overlapping history | Employee has history entries with different effective dates. | Attempt to add a row between two existing effective dates and inspect all retained records. | **Blocked:** product requirements must define whether each row takes effect until the next row or whether overlapping periods are allowed; do not infer interval or overwrite rules. | Not run — blocked pending product confirmation | Blocked |
| JH-12 | Negative salary | Employee has an active history row. | Submit `-1` in Add and Edit through UI and direct server/action calls. | Negative salary is rejected client- and server-side; no history row or salary change is written. | Not yet executed | Not yet executed |
| JH-13 | Zero salary | Employee has an active history row. | Submit `0` and `0.00` in Add and Edit. | Both values are accepted and stored as numeric zero under the current schema constraint `salary >= 0`. A stricter business rule requires explicit approval before this expectation changes. | Not yet executed | Not yet executed |
| JH-14 | Non-numeric salary | Employee is available. | Submit text, `NaN`, `Infinity`, comma formatting, and a number with more than two decimals. | Invalid salary values are rejected and no database mutation occurs. | Not yet executed | Not yet executed |
| JH-15 | Maximum salary precision and range | Employee is available. | Submit `99,999,999.99`, then `100,000,000.00`. | `99,999,999.99` is accepted; `100,000,000.00` is rejected. The accepted value remains exact to two decimal places. | Not yet executed | Not yet executed |
| JH-16 | Edit existing history record | Active history row exists. | Attempt to edit Job, Department, effective date, and salary while preserving the original row key. | **Blocked:** confirm the approved edit semantics for the original row, effective date, and history retention before asserting whether an edit updates in place or creates a replacement. | Not run — blocked pending product confirmation | Blocked |
| JH-17 | Soft-delete history record | Active history row exists and Employee remains active. | Delete one history row through the UI and query the database. | The row is marked inactive rather than physically removed; it remains retained for audit/history and no longer participates as an active current assignment. | Not yet executed | Not yet executed |
| JH-18 | Employee soft-delete preserves history | Employee has multiple active history rows. | Soft-delete the Employee, then inspect all history rows and the profile/timeline. | Employee soft-delete does not change or remove history records; all retained rows remain inspectable where authorization allows. | Not yet executed | Not yet executed |
| JH-19 | Chronological display | Employee has at least four rows including past, present, future, and inactive records. | Open Job History/profile timeline and compare row order and status. | Rows are effective-date ordered deterministically; inactive rows follow approved visibility; future rows are clearly distinguishable from current. | Not yet executed | Not yet executed |
| JH-20 | Current assignment selection | Employee has past, today/past, future, and inactive rows. | Load the profile and current assignment, then remove or deactivate the currently effective row. | Current assignment is the latest active, non-inactive row effective on or before today. Deleting the current row restores the prior applicable active row. | Not yet executed | Not yet executed |
| JH-21 | View and mutation right separation | Regular User accounts differ by View, Add, Edit, and Delete rights. | Test each right independently through UI and direct server/action/API calls. | View only can read permitted history, no mutation controls are shown, and direct mutations are denied. Add/Edit/Delete rights grant only their exact action. | Not yet executed | Not yet executed |
| JH-22 | Load failure and stale state | History request is unavailable or a row changes while dialog is open. | Start loading, then simulate network/database failure; refresh and retry stale edit/delete. | **Blocked:** confirm the expected user-facing error and stale-write/conflict behavior before asserting retry, refresh, or mutation outcomes. | Not run — blocked pending product confirmation | Blocked |

## Open questions blocking execution

- **JH-03:** Confirm whether a Department-only change creates a new effective-dated row or edits the existing row.
- **JH-10:** Confirm whether backdated additions/edits and same-date assignments are permitted.
- **JH-11:** Define the validity/overlap rule for effective-dated assignments.
- **JH-16:** Confirm edit-in-place versus replacement-row semantics and retention of the original values.
- **JH-22:** Define expected error handling and conflict behavior for load failures and stale writes.

## Execution record

Manual Job History cases: **0 executed; 17 not yet executed; 5 blocked pending product confirmation**.

Automated/local baseline:
- `npm run lint` — passed.
- `npm run typecheck` — passed.
- `npm run build` — passed.
- No `tests/` directory or Job History test script existed on the clean `main` base used for this task.
