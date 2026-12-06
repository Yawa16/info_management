# Sprint 3 - Department and Job Wireframes

**Ticket:** S3-UIX-01

**Prototype:** [Task 1 Department and Job Wireframes](./task-1-department-job-wireframes.html)
**Fidelity:** Low-fidelity, grayscale

## 1. HR shell with Jobs tab active

The 256px sidebar is the first navigation level and includes a labeled **Human Resources** item. The page heading identifies the module; inside it, the Employees / Jobs / Departments tablist is the second navigation level. Jobs is selected with underline and selected-state semantics.

**Annotations**
1. Sidebar item is the first navigation level and remains visible by label.
2. Page heading identifies the module.
3. Jobs is active by underline and `aria-selected=true`.
4. The three tabs are the second navigation level.

## 2. Jobs list - Admin view

Admin/Superadmin users see Active / Inactive / All tabs with counts, search, **+ Add Job**, and the Job Code, Job Description, Status, Stamp, and Actions columns.

Sample rows:
- J-001 / Accountant / Active
- J-002 / HR Manager / Active
- J-003 / Sales Associate / Active

Active rows have Edit and Mark inactive actions. Add/Edit/Mark inactive visibility depends on individual rights; role alone is not authorization.

**Annotations**
1. Status tabs are admin-only and include counts.
2. Search matches Job Code and Job Description.
3. Status and Stamp are admin-only columns.
4. Edit and Mark inactive require individual rights.
5. Explicit text actions are used instead of hover-only controls.

## 3. Jobs list - Regular User variants

### User with edit rights
Shows Active records only and an Edit action. It does not show status tabs, Status, Stamp, or inactive rows.

### User without edit rights
Shows only Job Code and Job Description; no Actions column is rendered.

User rows must be filtered on the server. The browser is not the authorization boundary.

**Annotations**
1. Users receive only Active records.
2. With Edit Job rights, only Edit appears.
3. Without edit rights, Actions is omitted.
4. No inactive data is sent or displayed to a User.

## 4. Add Job and Edit Job modals

### Add Job
- Job Code (required): manually entered text input with placeholder `J-001`.
- Hint: `Format: J-001. Required and unique.`
- Job Description (required): text input with placeholder `Accountant`.
- Actions: Cancel and Save Job.

### Edit Job
- Job Code: the code entered during creation, shown read-only (example: `J-001`).
- Job Description: editable required field.
- Actions: Cancel and Save Changes.

Duplicate Job Code wording: **“This Job Code is already in use. Enter a unique code.”**

**Annotations**
1. Add focuses Job Code; Edit focuses Job Description.
2. Code format is J-001, required and unique.
3. Status and Stamp are not form fields.
4. Escape closes safely and returns focus to the opener.

## 5. Departments list - Admin and User views

Admin/Superadmin users see Department Code, Department Name, Status, Stamp, and Actions. The toolbar includes status tabs/counts, search, and **+ Add Department**.

Sample rows:
- D-001 / Finance
- D-002 / Sales
- D-003 / Human Resources

The view-only User view is active-records-only and contains no status tabs or Status/Stamp/Actions columns. A User with Edit Department receives an Edit action.

**Annotations**
1. Department fields are Department Code and Department Name.
2. Admin view includes status tabs, Status, Stamp, and permitted actions.
3. View-only User omits controls and inactive records.
4. User Edit Department rights add an Edit action only.

## 6. Add Department and Edit Department modals

### Add Department
- Department Code (required): manually entered text input with placeholder `D-001`.
- Hint: `Format: D-001. Required and unique.`
- Department Name (required): placeholder `Finance`.

### Edit Department
- Department Code: the code entered during creation, shown read-only (example: `D-001`).
- Department Name: editable required field.

Duplicate Department Code wording: **“This Department Code is already in use. Enter a unique code.”**

**Annotations**
1. Code format is D-001, required and unique.
2. Department Name has a required inline error on blur and submit.
3. Status and Stamp are not editable.
4. Dialog focus is trapped and returns to the opener on close.

## 7. Inactive views with Restore - Jobs and Departments

Admin/Superadmin users can select Inactive or All. Inactive rows remain visible with text label and deleted stamp.

Example:
- J-004 / Purchasing Clerk / Inactive / DELETED stamp
- D-004 / Legal / Inactive / DELETED stamp

Restore requires the Delete Job/Department right unless the product owner approves a separate restore right. Restore asks for confirmation; Cancel leaves the record inactive.

**Annotations**
1. Inactive is admin-only.
2. Restore is permission-gated.
3. Restore confirmation is explicit and reversible.
4. Inactive rows retain audit context.

## 8. Mobile and tablet versions

### Mobile - about 560px
- Navigation opens as a drawer/menu.
- The HR tablist remains visible and wraps cleanly.
- Job data uses labeled cards instead of compressed table columns.
- Status, stamp, and actions remain text-labelled.
- Controls meet approximately 40px touch targets.

### Tablet - about 900px
- Sidebar becomes a compact/drawer navigation.
- The HR tablist remains visible.
- A usable list may remain a table or become cards only if needed for readability.
- Horizontal page overflow is not used for required content.

## Flow

Open Human Resources → choose Jobs or Departments tab → Add or Edit with matching right → Mark inactive → handle usage warning if needed → Admin opens Inactive → Restore.

## Navigation notes

- Sidebar **Human Resources** is the first navigation level.
- Employees / Jobs / Departments is the second navigation level.
- The active tab has an underline and `aria-selected=true`.
- The active sidebar item has a visible indicator and `aria-current="page"`.
- **Assumption:** remember the selected HR tab for the current session or in the URL, then restore it when the user returns. Confirm persistence with the product owner.

## In-use relationship note

Jobs and Departments are later selected in the job history form. When a User/Admin tries to mark J-001 Accountant or D-001 Finance inactive while Employee records reference it, show a warning:

> This job/department is currently used by 3 employee records. Existing history will remain unchanged. It may no longer be available for future selections.

Options:
- Cancel
- Mark inactive anyway
- View employee usage

**Assumption:** existing job-history records remain intact, while inactive values are excluded from future dropdown choices. This is an open question.

## Code field guidance

| Field | Format hint | Required | Unique | Duplicate error |
|---|---|---|---|---|
| Job Code | J-001 | Yes | Yes | This Job Code is already in use. Enter a unique code. |
| Department Code | D-001 | Yes | Yes | This Department Code is already in use. Enter a unique code. |

Validate on blur and submit. Preserve entered values after errors. Recheck uniqueness on the server.

## Role visibility matrix

| Feature | Superadmin | Admin | User with edit rights | User without edit rights |
|---|---|---|---|---|
| Employees / Jobs / Departments tabs | All | All | All | All |
| Active / Inactive / All tabs | Yes | Yes | No | No |
| Status and Stamp | Yes | Yes | No | No |
| Add Job / Department | With right | With right | With right | No |
| Edit Job / Department | With right | With right | With right | No |
| Mark inactive / Restore | With delete right | With delete right | No | No |
| Inactive records | Yes when selected | Yes when selected | No | No |

## Keyboard and accessibility notes

- Use `tablist`, `tab`, and matching `tabpanel` semantics.
- Arrow Left/Right moves and activates tabs; Home/End move to the first/last tab.
- Only the active tab has `tabindex=0`; inactive tabs use `tabindex=-1`.
- On dialog open, focus the first editable field.
- Keep Tab/Shift+Tab inside the modal.
- Escape closes a non-destructive dialog when safe and returns focus to the opener.
- Associate hints and errors with fields using `aria-describedby` and `aria-invalid`.
- Move focus to the first invalid field on submit.
- Status has text plus an icon/pattern; not color alone.
- Announce save, deactivate, restore, warning, and search-result outcomes.
- At narrow widths, all essential actions use at least approximately 40px targets.
- Honor reduced-motion preferences.

## Open questions

1. Should Job/Department tab choice persist by URL, session, or user preference?
2. Should in-use records be blocked or allowed with warning when marking inactive?
3. Should marking inactive require a reason or extra confirmation copy?
4. Should Restore require Delete Job/Department or a separate Restore right?
5. Are codes case-insensitive and trimmed before uniqueness checks?
6. How many employee usage links should an in-use warning show?
7. Should “View employee usage” open a list or navigate to Employees?
8. Are status counts visible regardless of individual row mutation rights?

## Assumptions

- Existing employee job-history records remain intact after a Job or Department becomes inactive.
- Inactive values are excluded from future selection dropdowns.
- Restore maps to the Delete right for Sprint 3 unless a separate Restore right is approved.
- Job and Department codes are manually entered in Add and read-only in Edit.
- Tab choice is remembered within the session or URL as an implementation preference, pending confirmation.
