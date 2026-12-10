# S3-TST-04 — Salary Visibility and HR Permission Test Matrix

## Scope and evidence

- **Repository base:** `main` (`Yawa16/info_management`).
- Base database rights include `HR_EMPLOYEE_ADD`, `HR_EMPLOYEE_EDIT`, `HR_EMPLOYEE_DELETE`, `HR_EMPLOYEE_READ`, `HR_JOB_HISTORY_VIEW`, `HR_JOB_HISTORY_ADD`, `HR_JOB_HISTORY_EDIT`, and `HR_JOB_HISTORY_DELETE` in `db/migrations/003_create_user_management_schema.sql`.
- The actual HR Job History implementation is covered in PR #190 and the profile/timeline implementation in PR #279. Salary-view authorization is tightened in PR #281.
- Admin and Superadmin roles bypass individual regular-User rights in the reviewed implementation; regular Users require the exact matching right.
- No browser, approved database, or role accounts were available for this document task. Matrix cases are test specifications, not executed results.

## Role and right definitions

| Actor | Employee Read | Job History View | Job History Add | Job History Edit | Job History Delete | Employee Add/Edit/Delete | Salary visibility |
|---|---:|---:|---:|---:|---:|---|---|
| Superadmin | Bypass | Bypass | Bypass | Bypass | Bypass | Allowed | Full active/history salary visibility; approved inactive data and stamps are also visible |
| Admin | Bypass | Bypass | Bypass | Bypass | Bypass | Allowed | Full active/history salary visibility; approved inactive data and stamps are also visible |
| Regular User with all HR rights | Required | Required | Allowed | Allowed | Allowed | Allowed only for granted rights | Full salary column in active history; inactive records are hidden if no separate inactive-view behavior |
| Regular User with Employee rights only | Required | Not granted | Denied | Denied | Denied | Allowed only for granted Employee rights | No Job History salary; Employee form may collect salary for a new/changed assignment and must not expose unrelated history |
| Regular User with View only | Required | Allowed | Denied | Denied | Denied | Denied unless separately granted | Active history salary visible; inactive history and manager-only Status/Stamp hidden |
| Regular User with Add/Edit/Delete rights but no View | Required | Denied | Allowed/Allowed/Allowed independently | Allowed/Allowed/Allowed independently | Allowed/Allowed/Allowed independently | Denied unless separately granted | Mutation forms may accept salary for authorized save/edit; no history salary is shown in read UI |
| Regular User with no HR rights | Denied | Denied | Denied | Denied | Denied | Denied | No Employee Job History or salary data |
| Pending or blocked account | Denied | Denied | Denied | Denied | Denied | Denied | No protected HR or salary data |

## Salary visibility test matrix

| ID | Description | Preconditions | Steps | Expected Result | Actual Result | Status |
|---|---|---|---|---|---|---|
| SV-01 | Superadmin salary visibility | Superadmin account; employee has active history. | Open Employee list/profile, History dialog, and profile timeline; inspect exports/API response. | Superadmin can see salary values and active/inactive history permitted by the approved view, with no UI masking. Direct server/API reads remain protected by approved authentication and role checks. | Not yet executed | Not yet executed |
| SV-02 | Admin salary visibility | Admin account; employee has active history. | Repeat all salary views and direct read paths. | Admin receives the same approved history visibility as Superadmin, subject to Employee Read/History View bypass and inactive visibility. | Not yet executed | Not yet executed |
| SV-03 | Regular View-right salary visibility | Regular User has Employee Read and `HR_JOB_HISTORY_VIEW`, no mutation rights. | Open profile/timeline and History dialog; inspect table, exports if available, browser/network/API calls. | Salary is visible for active history records; Edit/Delete controls are absent; inactive history, Status, and Stamp are not exposed. | Not yet executed | Not yet executed |
| SV-04 | Regular User without View right | Regular User has Employee Read but no `HR_JOB_HISTORY_VIEW`. | Open profile, Employee list, and History dialog. Also invoke the history server action/API directly. | No salary/history table or salary data is rendered. Direct read returns the permission error and no rows; mutation-only rights do not grant read. | Not yet executed | Not yet executed |
| SV-05 | Regular User with no Employee Read | User lacks `HR_EMPLOYEE_READ` and may have view/mutation rights. | Open employee URL/profile, History direct URL/API, and stale UI action. | Employee/profile/history access is denied. No salary, employee, or history payload is returned. | Not yet executed | Not yet executed |
| SV-06 | Add-only User can change assignment salary | Regular User has Job History Add but not View/Edit/Delete. | Open History, inspect controls, add a valid row with salary, then attempt Edit/Delete. | Add control/form is usable; salary field is accepted for authorization-valid new data. No read history is exposed and Edit/Delete controls/actions are denied. | Not yet executed | Not yet executed |
| SV-07 | Edit-only User salary visibility | Regular User has Employee Read and Job History Edit, but no View. | Open history/profile and attempt direct read/edit. | Read is denied. Edit form may not be opened because View is not granted; direct edit is unauthorized unless a separate implementation decision explicitly allows Edit-only access. | Not yet executed | Not yet executed |
| SV-08 | Delete-only User salary visibility | Regular User has Job History Delete but no View. | Attempt Delete through UI and direct RPC/action. | No history salary/read UI. Authorized Delete-only state, if UI exposes it separately, can delete only; direct read and Edit/Add remain denied. | Not yet executed | Not yet executed |
| SV-09 | Pending/blocked account | Account is pending or blocked. | Sign in and directly open Employee, profile, History, API, or export URLs. | Protected data is denied; no salary or employee history appears in UI/network response. | Not yet executed | Not yet executed |
| SV-10 | Salary direct URL/API | Each role/account type available. | Request `/human-resources/employees/<emp-no>`, History server action, RPC/view, and any report/export endpoint directly. | Page/API applies server-side approval and exact right checks; denied callers receive authorization errors or redirects and no salary fields/values. | Not yet executed | Not yet executed |
| SV-11 | Salary in exports or print | Product/Employee/report export is available for active HR data. | Export or print as Admin, Superadmin, and each regular User role. | Only actors with authorized History/View or report rights receive salary if the export includes it. Unauthorized exports contain no salary data and cannot expose hidden records. | Not yet executed | Not yet executed |
| SV-12 | Browser stale state | User starts with a View/Edit/Add right, then the right is revoked. | Reload while dialog is open and retry direct action/API. | Rights disappear from the UI after reload or stale data is refused; server action denies and no mutation or salary read occurs. | Not yet executed | Not yet executed |

## HR per-right permission matrix

| Module/action | Superadmin | Admin | Regular User right | Denied UI | Denied API/action |
|---|---|---|---|---|---|
| Employee Read | Allowed | Allowed | `HR_EMPLOYEE_READ` | Profile/list blocked, denied navigation | Direct read/action returns authorization error |
| Employee Add | Allowed | Allowed | `HR_EMPLOYEE_ADD` | Add button/form hidden | Insert denied; no row or initial history created |
| Employee Edit | Allowed | Allowed | `HR_EMPLOYEE_EDIT` | Edit control hidden | Update denied; employee/history unchanged |
| Employee Delete | Allowed | Allowed | `HR_EMPLOYEE_DELETE` | Delete control hidden | Soft-delete denied; employee/history unchanged |
| Job Add | Allowed | Allowed | `HR_JOB_ADD` | Add control hidden | Insert denied |
| Job Edit | Allowed | Allowed | `HR_JOB_EDIT` | Edit control hidden | Update denied |
| Job Delete | Allowed | Allowed | `HR_JOB_DELETE` | Delete/restore controls follow role | Delete denied or manager-only restore denied |
| Department Add/Edit/Delete | Allowed | Allowed | Matching `HR_DEPARTMENT_*` right | Matching control hidden | Matching action denied |
| Job History View | Allowed | Allowed | `HR_JOB_HISTORY_VIEW` | History table hidden or unavailable | Read returns permission error and no salary rows |
| Job History Add | Allowed | Allowed | `HR_JOB_HISTORY_ADD` | Add History hidden | Direct Add RPC denied |
| Job History Edit | Allowed | Allowed | `HR_JOB_HISTORY_EDIT` | Edit control hidden | Direct Edit RPC denied |
| Job History Delete | Allowed | Allowed | `HR_JOB_HISTORY_DELETE` | Delete control hidden | Direct soft-delete RPC denied |

## HR allowed/denied test cases

| ID | Description | Preconditions | Steps | Expected Result | Actual Result | Status |
|---|---|---|---|---|---|---|
| HRP-01 | Employee module access matrix | Superadmin, Admin, regular User with/without Employee rights. | Open Employee list/profile and direct URLs for all actors. | Managers are allowed; regular User needs Employee Read; no-right/pending/blocked actors receive redirect/error and no Employee/salary data. | Not yet executed | Not yet executed |
| HRP-02 | Employee Add/Edit/Delete exact rights | Separate regular Users grant only Add, only Edit, or only Delete. | Inspect controls and directly call each server action. | Each action is denied unless its exact right is granted; granted action succeeds only for valid data and active targets. | Not yet executed | Not yet executed |
| HRP-03 | Job and Department action rights | Regular Users differ by matching Job/Department rights; manager accounts available. | Exercise Add/Edit/Delete/Restore and direct server calls. | Controls and server actions match the exact right/manager role; unauthorized requests make no database changes. | Not yet executed | Not yet executed |
| HRP-04 | Job History View required for read | One user has no View but Add/Edit/Delete rights; another has View only. | Open History, profile timeline, and direct history API. | View only can read active history/salary; mutation-only users cannot read history, and View without mutation rights cannot change records. | Not yet executed | Not yet executed |
| HRP-05 | Job History Add exact right | Regular User without Add tries direct Add while a granted Add user succeeds. | Submit valid row with each account and inspect response/data. | Denied account receives permission error and creates no row; granted account creates only valid active history. | Not yet executed | Not yet executed |
| HRP-06 | Job History Edit exact right | Regular User without Edit tries direct Edit while a granted Edit user succeeds. | Change Job/Department/effective date/salary with each account. | Denied account makes no change; granted account updates only a valid active row and preserves audit/inactive behavior. | Not yet executed | Not yet executed |
| HRP-07 | Job History Delete exact right | Regular User without Delete tries direct Delete while a granted Delete user succeeds. | Attempt soft-delete with each account and inspect history. | Denied account leaves all records unchanged; granted account soft-deletes only the selected active row. | Not yet executed | Not yet executed |
| HRP-08 | Revoked right on existing session | Granted user opens UI; manager revokes one right. | Retry UI and direct action/API without new sign-in. | UI refresh and server checks remove the capability; stale direct requests are denied and no data changes. | Not yet executed | Not yet executed |
| HRP-09 | Direct RPC/view/table access | API/SQL caller uses anon, authenticated, or stale service path. | Call Job History view/RPC/table directly; inspect response and grants. | Public/anon/authenticated direct access is denied or absent; service-role/trusted server checks perform approved reads/actions. | Not yet executed | Not yet executed |
| HRP-10 | Salary data in network and DOM | Authorized View user and unauthorized user inspect page source, DOM, console/network, and browser storage. | Open profile/timeline and compare returned fields and UI. | Unauthorized callers receive no salary fields or values in DOM/network. Authorized caller sees salary only under active/profile visibility rules. | Not yet executed | Not yet executed |

## Execution record

Manual matrix cases: **0 executed; 22 not yet executed**.

Automated/local baseline:
- `npm run lint` — passed.
- `npm run typecheck` — passed.
- `npm run build` — passed.
- No `tests/` directory or dedicated HR-permission test script existed on the clean `main` base used for this task.
