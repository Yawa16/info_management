# Sprint 3 - Employee and Profile Wireframes

**Ticket:** S3-UIX-02

**Prototype:** [Task 2 Employee and Profile Wireframes](./task-2-employee-profile-wireframes.html)

**Fidelity:** Low-fidelity, grayscale

## 1. Employee list - Admin view

The employee list is shown under the Human Resources Employees tab. Admin/Superadmin users see:

- Active / Separated / Inactive / All status tabs with counts
- Search
- **+ Add Employee**
- Employee No., Name, Gender, Birth Date, Hire Date, Separation Date, Current Job, Status, Stamp, and Actions

Sample employees:

- E-001 / Chen, Maya / HR Manager / Active
- E-002 / Rivera, Alex / Accountant / Active
- E-003 / Santos, Lea / Sales Associate / Separated

The employee name is the profile link. **Job History** opens the large employee job-history modal. Edit and Mark inactive require individual rights.

**Annotations**

1. Status tabs include counts; Separated is a derived employment state, not soft-deletion.
2. Search matches Employee No. and display name.
3. Admin-only Status and Stamp remain in the desktop table.
4. The name links to the profile.
5. Job History opens for the selected employee.
6. Only authorized active employees receive Mark inactive.

## 2. Employee list - Regular User variants

### User with edit rights

Shows Employee No., Name, and current job. An Edit action appears only with Edit Employee right, and Job History appears with the matching view/edit right.

### User without edit rights

Shows Employee No., Name, and current job. No Actions column is rendered.

Users do not see Admin status tabs, Status, Stamp, inactive records, or sensitive fields unless policy grants access. Server filtering remains authoritative.

**Annotations**

1. No status tabs or inactive records are shown to Users.
2. Birth Date and Salary are protected unless an approved right grants access.
3. Job History is permission-gated.
4. The profile remains reachable by name.

## 3. Add Employee and Edit Employee modals

### Fields

- Employee No.: generated or read-only in Edit
- Gender: Male / Female / Other
- First Name: required
- Last Name: required
- Birth Date: required
- Hire Date: required
- Separation Date: optional

Gender and name form fields use persistent labels. Date fields use keyboard-operable date pickers and `mm/dd/yyyy` hints.

### Validation copy

- **Hire Date before Birth Date:** `Hire Date cannot be before Birth Date (14 Jan 1992).`
- **Separation Date before Hire Date:** `Separation Date cannot be before Hire Date (04 Mar 2021).`
- **Required:** `Enter a [field name].`

Status and Stamp are never form fields.

**Annotations**

1. Add focuses the first editable field.
2. Date controls announce format and support keyboard navigation.
3. Birth Date and Hire Date are required.
4. Separation Date is optional.
5. Inline errors preserve values and move focus to the first invalid field on submit.

## 4. Employee profile

The profile is a full page/panel containing:

- Avatar initials placeholder
- Maya Chen
- E-001
- Active or Separated badge
- HR Manager
- Human Resources
- Personal details
- Employment dates
- Separation date when present
- Job timeline placeholder for Task 3
- Permission-gated Edit and Mark inactive actions

**Annotations**

1. The header repeats identity and current employment.
2. Edit and Mark inactive are located together in the header.
3. Personal details include sensitive Birth Date.
4. Employment dates show separation only when present.
5. Job timeline is reserved for the detailed Task 3 design.
6. List and profile naming follows the rules below.

## 5. Job History list modal and Add/Edit Job History modal

The Job History modal is large and includes the employee name and number in the title.

List columns:

- Effective Date
- Job
- Department
- Salary
- Status
- Stamp
- Actions

Add/Edit fields:

- Employee No.: read-only
- Effective Date: required date
- Job: required dropdown
- Department: required dropdown
- Salary: required

The default dropdown ordering may be:

1. Accountant
2. HR Manager
3. Sales Associate

and:

1. Finance
2. Human Resources
3. Sales

**Annotations**

1. The History title identifies the employee.
2. Admin status tabs and audit fields are permission-gated.
3. Job and Department are searchable/native-like dropdowns.
4. Employee No. is read-only.
5. Salary visibility follows sensitive-data policy.

## 6. Separated employee

### List row

Lea Santos:

- E-003
- Santos, Lea
- Sales Associate
- Hire Date 20 Jan 2022
- Separation Date 30 Nov 2026
- Explicit Separated status

The row can remain visually grouped, with a quiet separated-row tint and explicit text.

### Profile

The profile repeats:

- Santos, Lea or Maya Chen-style profile heading
- E-003
- Separated badge
- Sales Associate / Sales
- Hire Date
- Separation Date
- Current or final job timeline entry

Separated is derived from Separation Date and is distinct from the soft-delete Inactive state. Mark inactive is a separate lifecycle action and remains permission-gated.

**Annotations**

1. Separated is visible and text-labelled.
2. The list row retains visible separation date.
3. The profile repeats employment dates.
4. Separated and Inactive must not be conflated.

## 7. Mobile and tablet versions

### Mobile - about 560px

- The sidebar becomes a drawer/menu.
- Employee table becomes labeled cards.
- Cards show Employee No., name, current job, status/separation, hire or separation date.
- Profile and Job History actions remain visible.
- No horizontal page overflow.
- At least 40px touch targets.

### Tablet - about 900px

- Navigation remains compact/drawer-based.
- Employee list may show Employee No., Name, Hire/Separation Date, current job, and actions.
- Profile stacks personal/employment panels only where needed.
- The desktop table must not be squeezed below readable sizes.

## Wide-table comparison

### Option A - all columns with horizontal scrolling

Keep the complete desktop column set and provide horizontal scrolling at tablet/mobile:

- Employee No.
- Last/First Name
- Gender
- Birth Date
- Hire Date
- Separation Date
- Status
- Stamp
- Actions

Problems:

- A 10-column desktop table is difficult to scan.
- Tablet/mobile users lose context while scrolling.
- Sensitive fields remain visible in a dense default list.

### Option B - recommended profile-first list

Desktop keeps:

- Employee No.
- Name
- Hire Date
- Separation Date
- Current Job
- Status
- Stamp
- Actions

Birth Date and Gender move to the profile. Gender may be added as an optional desktop column only after confirmation.

Tablet keeps:

- Employee No.
- Name
- Hire Date or Separation Date
- Current Job
- Actions

Mobile uses cards with:

- Employee No.
- Name
- Current Job
- Status/separation
- Hire or separation date
- Profile and Job History actions

**Recommendation:** Option B. It preserves task-critical employment data, minimizes horizontal scrolling, and gives sensitive fields a controlled profile location.

## Reach the profile

- The employee name is always a keyboard-operable link.
- A visible **Profile** action appears in compact views.
- The Employee No. can also link to the profile.
- User permissions determine whether the link is present.

## Name display rules

Use:

- **List:** `Last Name, First Name` - for example, `Chen, Maya`.
- **Profile heading:** `First Name Last Name` - for example, `Maya Chen`.
- **Compact employee context/dropdowns:** `Employee No. · Last Name, First Name` - for example, `E-001 · Chen, Maya`.
- This mix is consistent: compact/sortable names use Last Name, First Name; narrative headings use First Name Last Name.

## Avatar placeholder

- 64px circle in profile
- 40px circle in cards/compact rows
- Initials from First Name and Last Name
- Example: Maya Chen -> `MC`
- No photo upload
- Initials are decorative when adjacent to a full name and an accessible label is used if separate

## Form guidance

- Employee No. is generated or read-only.
- Gender options: Male, Female, Other.
- Birth Date and Hire Date are required.
- Separation Date is optional.
- Date hint: `mm/dd/yyyy`.
- `Hire Date cannot be before Birth Date (14 Jan 1992).`
- `Separation Date cannot be before Hire Date (04 Mar 2021).`
- Validate on blur and submit.
- Revalidate related date fields after correction.
- Move focus to the first invalid field.
- Preserve entered values after validation errors.

## Sensitive data and role assumptions

**Assumption:** Birth Date is available only to Superadmin, Admin, or a dedicated Employee personal-data right. Salary is available only to Superadmin, HR/Finance roles, or a dedicated Salary right. Regular Users do not see salary by default.

These assumptions must be confirmed by the professor.

## Flows

### Find and view

Open Employees → search or filter → click Employee name/No. → open profile.

### Add

Open Employees → + Add Employee → enter personal/employment fields → validate dates → save → open/refresh profile.

### Add Job History

Open profile or row Job History → Add Job History → select Employee context, effective date, job, department, and salary → save.

### Separate

Open Employee Edit → enter valid Separation Date → save → row/profile show Separated.

## Role visibility matrix

| Feature | Superadmin | Admin | User with edit rights | User without edit rights |
|---|---|---|---|---|
| Employee list | Permitted records | Permitted records | Policy-result records | Policy-result records |
| Status tabs / Stamp | Yes | Yes | No | No |
| Birth Date | Assumption: yes | Assumption: role-specific | Only with right | No |
| Salary | Assumption: yes | Assumption: role-specific | Only with right | No |
| Add / Edit Employee | With right | With right | With Edit Employee right | No |
| Job History | With view right | With view right | With matching right | View only if approved |
| Mark inactive / Restore | With delete right | With delete right | No unless delete right | No |
| Separated state | Visible | Visible | Policy-dependent | Policy-dependent |

## Keyboard and accessibility

- Employee names are keyboard-operable links.
- Status is text plus badge/pattern, not color alone.
- Table headers are semantic and associated with cells.
- Mobile cards use persistent visible field labels.
- Dialog initial focus goes to the first editable field.
- Tab and Shift+Tab stay inside the dialog.
- Escape closes safely and returns focus to opener.
- Date fields and dropdowns use native or equivalent keyboard semantics.
- Inline errors use `aria-describedby`, `aria-invalid`, and first-error focus.
- Search result counts and save/deactivate/separation outcomes are announced.
- Respect reduced motion.

## Open questions

1. **Assumption:** which roles can view Birth Date?
2. **Assumption:** who can view/edit Salary?
3. Should Salary remain visible for separated employees to authorized HR users?
4. Should Gender remain in the default desktop list?
5. Which data defines Active employment?
6. Should separated employees require an explicit status tab?
7. Is Employee No. generated or manually assigned? What is the format?
8. Can Job History periods overlap?
9. Should Mark inactive be allowed after Separation Date?
10. Is a profile accessible to every authorized User or only HR roles?

## Assumptions

- Separated is a distinct derived employment state, not soft-deletion.
- Option B is the recommended wide-table strategy.
- Birth Date and Salary are sensitive and require individual role/policy decisions.
- Profile visits are permission-gated and never expose server-fetched restricted fields.
- Job timeline details are reserved for Task 3.
- Existing employee records remain accessible after separation; separation does not permanently delete the record.
