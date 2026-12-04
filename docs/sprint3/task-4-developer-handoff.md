# Sprint 3 Task 4 - HR Hi-Fi Mockups and Developer Handoff

**Ticket:** S3-UIX-04

**Prototype:** [Task 4 HR hi-fi mockups](./task-4-hifi-mockups.html)

**Scope:** Documentation and static HTML/CSS only; no application code changes.

## Source review and token decisions

### Sources available

- Task 1 wireframes: `docs/sprint3/task-1-department-job-wireframes.md` on branch `S3-UI-UX-Task1`.
- Task 2 wireframes: `docs/sprint3/task-2-employee-profile-wireframes.md` on branch `S3-UI-UX-Task2`.
- Task 3 timeline specification: `docs/sprint3/task-3-job-timeline-spec.md` on branch `S3-UI-UX-Task3`.
- Canonical design system: [`docs/hope-erp-design-system.md`](../hope-erp-design-system.md).
- Sprint 2 high-fidelity mockup and handoff are tracked at repository-root `docs/task-3-hifi-mockups.html` and `docs/task-3-developer-handoff.md`, rather than the requested `docs/sprint2/` paths.

### Missing requested references

- `docs/sprint2/task-4-states-spec.md` is not present in the available `origin/main` tree.
- `docs/reference/professor-index.html` is not present in the available `origin/main` tree; its CSS section could not be reviewed.
- The requested `docs/sprint2/task-3-developer-handoff.md` and `docs/sprint2/task-3-hifi-mockups.html` paths are not present; their repository-root equivalents were reviewed instead.

The state design below follows the shared Sprint 2 state contracts in the canonical design system and root handoff: explicit empty/error states, loading indicators, inline errors, confirmation dialog, and non-success fallback for failed operations. Revisit if the missing states specification is supplied.

### Design-system conflict

Use the **canonical Hope ERP design system** as the implementation source of truth:

- Warm page `#FAF9F5`, surface `#FFFEFA`, evergreen sidebar `#263D34`.
- Primary `#397E68` with hover `#2F6D58` and pressed `#245B4B`.
- Inter with Arial/Helvetica fallback; 4px spacing scale; 6px medium and 10px large radius.
- Keep the listed status, role, focus, border, and audit tokens from the design system.

Task 3 proposed a separate blue palette (`#1e40bf`, `#0ea5e9`, etc.) and 12px radius for Job Timeline. This conflicts with the canonical design system and Task 4’s instruction to match Sprint 2. **This handoff chooses the canonical evergreen tokens** and treats the Task 3 blue palette as superseded for the integrated product UI. The Task 3 component anatomy and behavior remain reusable.

The static prototype uses fallback system typography and no network font or assets. Production should use the project's approved/self-hosted Inter setup.

## Screen-by-screen specification

### 1. HR shell and tabs

| Area | Specification |
|---|---|
| Desktop shell | 256px evergreen sidebar and remaining workspace. Center content at max 1200px; 32px desktop gutters. |
| Navigation | Global sidebar item “Human Resources” is the first level. Employees / Jobs / Departments are the second-level tabs. |
| Selected state | Selected tab uses the established selected surface/underline and `aria-selected="true"`; selected sidebar link retains `aria-current="page"`. |
| Initial module | Employees is the default landing tab unless product owner confirms a remembered/URL-persisted choice. |
| Tablet/mobile | Sidebar compacts to 72px at 1024px; becomes a dismissible drawer at 768px and below, with visible menu control. |
| Accessibility | `tablist`, `tab`, `tabpanel`; Left/Right moves between tabs, Home/End goes to first/last; one tab is in the tab sequence. |

### 2. Jobs and Departments

| Area | Specification |
|---|---|
| Admin toolbar | Active / Inactive / All tabs with counts, labeled Search, Add action. |
| Job fields | Job Code (format `J-001`, required, unique) and Job Description (required). |
| Department fields | Department Code (format `D-001`, required, unique) and Department Name (required). |
| Admin table | Job Code / Job Description or Department Code / Department Name, then Status, Stamp, Actions. Active rows show permitted Edit and Mark inactive. Inactive rows show Restore if authorized. |
| Regular User table | Active records only; no status filter tabs, Status, Stamp, or inactive records. Actions appear only when that right is granted; omit an empty Actions column. |
| Add/Edit forms | Use the shared right-side form dialog with persistent footer. Codes are read-only after creation; status/stamp are not editable fields. |
| Duplicate errors | `This Job Code is already in use. Enter a unique code.` / `This Department Code is already in use. Enter a unique code.` Preserve values and validate on server. |
| Search | Case-insensitive match over code and name/description. Search combines with selected status; counts remain full status totals. |
| Inactive while in use | Show a named warning with usage count, Cancel, View employee usage, and Mark inactive anyway. Existing history is assumed preserved; inactive values are excluded from future choices. This behavior needs confirmation before implementation. |

### 3. Employees and forms

| Area | Specification |
|---|---|
| Admin toolbar | Active / Separated / Inactive / All, Search, `+ Add Employee`. Separated is distinct from soft-delete Inactive. |
| Recommended columns | Employee No., Last Name, First Name (combined display), Hire Date, Separation Date, Current Job, Status, Stamp, Actions. Move Birth Date and Gender to the profile by default. |
| User table | Employee No., name, Current Job, and permission-gated actions. Omit Status, Stamp, filters, and records the user is not authorized to see. |
| Profile access | Employee name and explicit Profile action navigate to `/hr/employees/{id}`. Job History action opens the history view. |
| Employee fields | Employee No. is generated/read-only; Gender is Male/Female/Other; First Name and Last Name required; Birth Date and Hire Date required; Separation Date optional. |
| Date validation | Hire Date must be on or after Birth Date: `Hire Date cannot be before Birth Date (14 Jan 1992).` Separation Date must be on or after Hire Date: `Separation Date cannot be before Hire Date (04 Mar 2021).` |
| Separation state | A Separation Date produces a visible `Separated` state and date. It does not soft-delete the employee or automatically grant/hide other rights. |
| Form behavior | Field-specific inline errors on blur/submit; preserve entered values; first-invalid-field focus on submit. Status and Stamp are never editable. |

### 4. Employee profile and embedded Job Timeline

| Area | Specification |
|---|---|
| Header | 56px initials avatar; full name; Employee No.; text status badge; current job and department; permission-gated Edit / Mark inactive actions. |
| Personal details | Name and Gender. Birth Date is shown only when the viewer has approved personal-data permission. |
| Employment dates | Hire Date and optional Separation Date, with explicit `Not separated` when applicable. |
| Timeline | Reuse Task 3 newest-first vertical anatomy with canonical evergreen tokens: date range, job, department, Current label, authorized salary, duration, change text, and role-gated actions/metadata. |
| Admin timeline | Status and Stamp are shown only with their corresponding view rights. Inactive entries and Restore appear only to authorized Admin/Superadmin users. |
| User timeline | No Status or Stamp; only permitted actions; inactive rows excluded by default. Salary omitted without Salary view permission. |
| Profile naming | Page heading uses `Maya Chen`; list links use `Chen, Maya`; compact employee context uses `E-001 · Chen, Maya`. |
| Avatar | Initials only (`MC`); no photo-upload behavior is included. |

### 5. Job History list and Add/Edit

| Area | Specification |
|---|---|
| List context | Large dialog titled `Job History - Maya Chen (E-001)` or an equivalent full history page. The static concept shows a dialog. |
| Admin columns | Effective Date, Job, Department, Salary, Status, Stamp, Actions. Hide fields individually when their view rights are absent. |
| User view | No Status/Stamp; active records only; actions require explicit matching permissions. |
| Form | Employee No. (read-only), Effective Date, Job dropdown, Department dropdown, Salary. All except Employee No. are required per the current Task 2 wireframe assumption. |
| Dropdowns | Active jobs/departments for new entries; retain a selected legacy inactive value for editing when needed, but block selecting it for a new assignment. |
| Salary | Display currency code, thousands separators, two decimals, and cadence (sample: `PHP 92,000.00 / month`). This value and cadence are illustrative until confirmed. |
| Effective-date integrity | Follow server/business rules for duplicate effective dates, overlap, gaps, and future dates. Task 3 open questions remain unresolved; do not silently adjust dates. |
| Form interaction | Focus first editable field, trap focus, Escape when safe, return focus to opener. Preserve form contents after validation/server errors. |

### 6. HR states

| State | Behavior and copy |
|---|---|
| No employees | `No employees yet` with Add Employee for a viewer with Add right. |
| No Job History | `No job history yet` with Add Job History only when permitted. |
| No results | Explain the active query and provide Clear search; do not show as a data-load error. |
| Inline validation | Field-specific, persistent error, `aria-invalid`, `aria-describedby`, first-invalid-field focus. |
| Mark inactive | Explicit target name and soft-delete consequence, Cancel, Mark inactive. Use danger style only for the confirm action. |
| In-use warning | Named Job/Department, usage count and impact, safe Cancel first, View employee usage, explicit Mark inactive anyway option if policy permits. |
| Success | Specific live-region toast, e.g. `Employee updated.` or `Job moved to Inactive.`; transient only for low-risk success. |
| Loading | Stable skeleton and announced busy state; preserve surrounding shell/context. |
| Load failure | Specific error with Retry and Back to Human Resources; never render failure as empty list. |
| Restore | Explicit Restore action in Inactive view, permission-gated, with a clear result announcement. |

### 7. Mobile

| Screen | About 560px behavior |
|---|---|
| Employee list | Drawer menu, horizontally scrollable tablist, labeled employee cards showing number/name/current job/status/dates and Profile/Job History actions. |
| Profile | Stacked header and detail sections; compact initials avatar; vertical timeline with wrapping metadata/actions; no clipped Current/status or employment dates. |
| Modal | Full-width sheet/near-full-screen dialog; title/close and footer actions stay reachable; body scrolls independently; Save/Cancel remain at least 40px high. |
| Shared | 16px page gutters; no page-level horizontal overflow; reduce table columns or convert to cards instead of shrinking text. |

## Layout, tokens, and spacing

- Use the exact values from `docs/hope-erp-design-system.md`; do not add one-off brand colors.
- Desktop: 256px sidebar, 1200px content maximum, 32px gutters, panels with 20px padding and 10px radius.
- Tablet: 24px gutters; 72px compact nav at 1024px and dismissible drawer at 768px.
- Mobile: 16px gutters, one-column controls, card list layouts at 560px, near-full-screen form/dialog.
- Spacing scale: 4, 8, 12, 16, 20, 24, 32, 40, 48, 64px.
- Controls: 40px medium target, 48px large; icon-only controls must have a 40px target and accessible name.
- Tables retain semantic headers and use horizontal scrolling only where cards/detail view cannot preserve enough information.
- Status/role badges use paired foreground/background tokens and always retain a text label.
- Audit pattern: `CREATED / EDITED / DELETED · {user} · {date}`. Use `System` for system actions, never invent a person.

## Reuse list: existing CSS and components

Reuse unchanged from the Sprint 2 hi-fi implementation/design system unless app component naming differs:

- Shell: `.app-shell`, `.sidebar`, `.workspace`, `.nav-list`, `.page-head`.
- Controls: `.button` variants, `.field`, `.field-group`, `.search`, `.toolbar`, `.tabs`.
- Data: `.table-scroll`, semantic table, `.status`, `.row-actions`, `.stamp`, inactive-row treatment.
- Feedback: `.notice`, `.toast`, `.empty-note`, skeleton/loading pattern, inline form errors.
- Dialogs: `.dialog`, `.dialog-head`, `.dialog-body`, `.dialog-footer`, `.close-button`.
- State patterns: status filters/counts, soft delete, Restore, confirmation, Retry, focus ring, field associations.

The prototype uses equivalent plain HTML/CSS names for portability; map them to the existing app classes rather than duplicating styles.

## New components/classes required

| New component | Suggested class/API | Responsibility |
|---|---|---|
| HR tablist composition | `HrSectionTabs` / `.hr-section-tabs` | Composes Employees, Jobs, Departments with WAI-ARIA tabs and associated panels. |
| Employee profile header | `EmployeeProfileHeader` / `.employee-profile-header` | Name, employee number, status, current assignment, permission-aware actions. |
| Initials avatar | `EmployeeAvatar` / `.employee-avatar` | Deterministic initials; no upload; accessible decorative/label behavior. |
| Job Timeline | `JobTimeline` / `.job-timeline`, `.job-timeline__entry`, `.__current`, `.__change` | Reuses Task 3 data/behavior; use canonical Sprint 2 color and shape tokens. |
| In-use warning | `RecordInUseWarning` / `.record-in-use-warning` | Named resource, usage count, impact, safe cancel, optional proceed action. |
| Separated badge | Existing `StatusBadge` variant `separated` | Adds employment state without conflating it with soft deletion. |

## Component/state sheet - new components only

| New component | Default | Hover | Focus | Disabled | Error |
|---|---|---|---|---|---|
| `HrSectionTabs` | Selected tab and correct panel | Existing tab surface hover | Visible 2px focus ring; arrow-key movement | Only when a destination is unavailable; explain why | Tablist itself has no error; render panel alert |
| `EmployeeProfileHeader` | Name, number, status, current job/department | Profile link/action surface | Ring on link/buttons | Permission-gated action disabled or omitted with reason | Preserve shell; show identity load/retry alert |
| `EmployeeAvatar` | Initials from name | N/A unless interactive | N/A unless linked; linked avatar follows link focus | Static initials; no hidden upload affordance | Missing name uses labeled neutral placeholder, not broken image |
| `JobTimeline` | Ordered entries, Current label | Subtle card tint; actions remain discoverable | Entry actions and disclosure have visible ring | Read-only without mutation rights | Inline load error and Retry; no empty-state fallback |
| `RecordInUseWarning` | Named count and impact summary | N/A for alert; buttons follow button contract | Safe Cancel first, then other actions | Proceed disabled when policy blocks; explain reason | Persistent actionable error if usage count cannot be verified |
| `StatusBadge: separated` | Text `Separated` on warning pairing | N/A when passive | N/A when passive | N/A when passive | Status remains textual; error not represented as a badge |

## Role and permission visibility

| Data/action | Superadmin | Admin | Regular User |
|---|---|---|---|
| Active employees/jobs/departments | With module view | With module view | With module view; active records by default |
| Inactive records, tabs, Status, Stamp | With view permission | With view permission | Hidden unless explicit policy/right says otherwise |
| Add Employee/Job/Department | Matching Add right | Matching Add right | Matching Add right |
| Edit | Matching Edit right | Matching Edit right | Matching Edit right |
| Mark inactive | Matching delete/inactivate right | Matching delete/inactivate right | No unless explicitly granted |
| Restore | Approved Restore right or approved mapping | Approved Restore right or approved mapping | No unless explicitly granted |
| Profile access | Employee view right | Employee view right | Employee view right |
| Birth Date | **Assumption:** Superadmin or dedicated personal-data right | **Assumption:** Admin HR/dedicated right | Hidden by default; dedicated right only |
| Salary | **Assumption:** Superadmin or dedicated Salary right | **Assumption:** HR/Finance or dedicated Salary right | Hidden by default; dedicated right only |
| Job History | Matching history view right | Matching history view right | Matching history view right; mutation actions separately gated |
| Separated employees | Visible if employee view granted | Visible if employee view granted | Visible only under approved employee view policy |

**Security requirement:** restrict sensitive values and inactive rows at the server/API layer; hiding them in the browser is insufficient. Salary/Birth Date policy is an unresolved assumption and requires professor/product-owner confirmation before production.

## Interaction and validation details

### Navigation

- Employees/Jobs/Departments are sibling tabs within HR, not nested side navigation.
- Use Arrow Left/Right, Home/End, selected semantics, and associated tab panels.
- Employee name and explicit Profile action navigate to `/hr/employees/{employeeId}`.
- Job History row/action opens the history modal with Employee No. in the title.
- Preserve selected tab by URL or session only after product decision; default to Employees meanwhile.

### Search and filters

- Employees: Employee No., first/last name, and current job if agreed; user-facing UI should name the supported fields accurately.
- Jobs: code and job description.
- Departments: code and department name.
- Search is case-insensitive, updates results without losing focus, has a clear action, and announces a result count.
- Status selection scopes records and retains the search query; counts are total status counts, not query counts, unless approved otherwise.
- Admin/Superadmin get Active/Inactive/All. Employees additionally get Separated as a distinct employment filter. Regular User lists omit status tabs by default.

### Forms and dialogs

- Open: focus first appropriate editable field and contain Tab/Shift+Tab.
- Close: Escape when safe; return focus to invoking control. Confirm before discarding dirty input.
- Save: disable duplicate submit, keep footer stable, show loading state; inline error and preserve values on failure.
- Required employee fields: Gender, First Name, Last Name, Birth Date, Hire Date.
- Separation Date is optional.
- Hire Date must be on/after Birth Date; Separation Date must be on/after Hire Date.
- Job and Department code fields are required/unique; read-only on edit.
- Job History Employee No. is read-only. Effective Date, Job, Department, and Salary are required in current wireframe assumption.
- Salary is non-negative; decimal precision/currency/cadence need final data contract.

### Soft delete and in-use behavior

- Use “Mark inactive,” not permanent-delete language.
- Show named item and restoration consequence.
- If Jobs/Departments are in use, show count and existing/future selection impact. Safe Cancel is the first action.
- “Mark inactive anyway” is shown in this prototype as an assumption, not an approved policy; clarify before implementing.
- Restore is permission-gated and announces a specific successful result.

## Suggested React + Tailwind file/component structure

Suggested implementation paths; adapt to repository conventions and existing component ownership:

```text
src/components/hr/
  HrSectionTabs.tsx
  EmployeeProfileHeader.tsx
  EmployeeAvatar.tsx
  JobTimeline.tsx
  RecordInUseWarning.tsx
  SeparatedStatusBadge.tsx
src/app/(erp)/hr/
  page.tsx                    # Employees landing/list
  employees/[employeeId]/page.tsx
  jobs/page.tsx
  departments/page.tsx
src/features/hr/
  EmployeeFormDialog.tsx
  JobFormDialog.tsx
  DepartmentFormDialog.tsx
  JobHistoryDialog.tsx
  JobHistoryFormDialog.tsx
```

Keep Supabase/API permission enforcement server-side, enable RLS for affected tables, and do not accept role, approval, or sensitive-field authorization from the browser. UI permission props are presentation only.

## Consistency audit

| Pattern | Customers | Products | HR decision | Result |
|---|---|---|---|---|
| Toolbar | Search + Add | Search + Add | Search + Add | Same structure |
| Status tabs | Active/Inactive/All | Active/Inactive/All | Same; Employees adds Separated | Same pattern plus HR state |
| Tables | Admin Status/Stamp; User hides them | Admin Status/Stamp; User hides them | Same visibility contract | Consistent |
| Badges | Text + semantic pair | Text + semantic pair | Same plus Separated badge | Consistent |
| Modals | Shared title/body/footer/focus | Shared title/body/footer/focus | Reuse; field-specific validation | Consistent |
| Inactivation | Soft-delete, Restore | Soft-delete, Restore | Same words; show in-use impact | Consistent semantics |
| Feedback | Inline errors/toast/empty/loading | Inline errors/toast/empty/loading | Reuse exact state contract | Consistent |

## Accessibility checklist and known limits

- [x] Design-system text pairs exceed 4.5:1 for normal text; focus token has strong contrast.
- [x] Visible focus ring is specified; never remove native outline without replacement.
- [x] Status is always text-labelled, not color-only.
- [x] Form fields have visible labels; error text is associated with controls.
- [x] Tablist semantics and keyboard behavior specified.
- [x] Modal focus entry, containment, Escape behavior, and focus return specified.
- [x] Touch targets are 40px minimum for primary actions and controls.
- [ ] Static mockup cannot verify interactive tab order, modal focus trap, screen-reader announcements, or actual reflow; test in application with keyboard and assistive technology.
- [ ] Salary and Birth Date role access are assumptions; policy and server-side authorization must be approved.
- [ ] In-use warning “proceed anyway” behavior is unconfirmed.
- [ ] 560px profile/table no-overflow behavior requires browser verification against real data lengths.

## Design decisions

1. The canonical Hope ERP design system overrides Task 3’s separate blue palette for the integrated Timeline.
2. The Employee list remains profile-first, moving Birth Date and Gender out of the default wide table.
3. Employee profile is a dedicated route with links from both name and Profile action.
4. Separated remains a distinct employment state; it is not the soft-delete Inactive state.
5. Job Timeline is newest-first vertical by default; compact is for summaries and horizontal is optional only.
6. In-use Jobs/Departments show an explicit impact warning and a safe Cancel action.
7. Employee identity displays `Last, First` in lists and `First Last` as the profile heading.
8. Salary and Birth Date remain hidden unless an explicit approved view right is present.

## Open questions and known gaps

1. Confirm which roles/permissions may view Birth Date and Salary, including separated employee history.
2. Confirm whether the Task 3 blue palette is intentionally retired or should remain a one-off timeline exception.
3. Confirm whether Jobs/Departments can be marked inactive while referenced; if allowed, is an override permitted?
4. Confirm whether Restore maps to Delete/Deactivate right or uses a separate right.
5. Confirm whether tab selection is URL, session, or user-preference state.
6. Confirm employee number generation/format, code case sensitivity, and whether code fields are system-generated.
7. Confirm Job History salary currency/cadence, precision, and effective-date uniqueness/overlap rules.
8. Confirm what “Current Job” means for separated employees and future-dated history.
9. Confirm whether User views may include separated employees or job-history history.
10. Supply the missing Sprint 2 states spec and professor reference CSS if there are additional requirements to reconcile.

## Assumptions recorded

- Existing job history remains intact when Jobs/Departments are marked inactive; inactive records are excluded from future choice lists.
- Restore is visible to an authorized Admin/Superadmin in the Inactive view, but the exact permission mapping is unresolved.
- Sample employee salaries and currency are fictional/illustrative and sensitive.
- Date examples use `D MMM YYYY` in read-only views and native date controls in forms.
- Mockups show a right-side desktop form panel and near-full-screen mobile sheet; actual app uses its existing Dialog component.
