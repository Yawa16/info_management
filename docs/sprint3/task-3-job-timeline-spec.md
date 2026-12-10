# Sprint 3 Task 3 - Job Timeline Component

**Ticket:** S3-UIX-03

**Prototype:** [Job Timeline component design](./task-3-job-timeline-component.html)

**Component:** `JobTimeline`

**Fidelity:** Mid-to-high, using the explicitly requested Sprint 3 tokens

## Purpose and recommendation

`JobTimeline` is a reusable chronological component for an employee's job history. Use the **vertical timeline** as the default in the Task 2 employee profile and the standalone Job History screen. Render Scheduled future assignments first by earliest effective date, the Current assignment next, and Past assignments newest first. It gives each entry enough space for effective dates, job, department, salary (when authorized), change summaries, duration, and optional Admin metadata/actions.

The horizontal variant is optional, recommended only as a short overview for wide screens. It must not be the only way to reach history because it compresses details and creates horizontal navigation.

## Visual tokens

| Token | Value | Use |
|---|---|---|
| Primary | `#1e40bf` | Current marker, titles/links, primary action |
| Accent | `#0ea5e9` | Change-summary boundary and informational emphasis |
| Success | `#10b981` | Active semantic indicator |
| Danger | `#ef4444` | Inactive/error semantic indicator |
| Warning | `#f59e0b` | Gap/overlap and ended-record warning |
| Border | `#e2e8f0` | Cards, dividers, input/entry boundaries |
| Radius | `12px` | Timeline cards and major component surfaces |

Use dark foreground text on light status tints to meet at least 4.5:1. The raw accent/success/warning colors should not be used as small white-text backgrounds unless verified for contrast. Color never carries state by itself.

> **Source note:** `docs/reference/professor-index.html` was not present on `origin/main` when this task was created. The entry data contract follows the supplied task prompt. The supplied Task 3 token palette is used even though the Sprint 2 mockup also contains Hope evergreen tokens.

## 1. Anatomy

Each entry includes:

1. **Timeline line and marker:** chronological affordance; the Current marker is filled and accompanied by a text badge.
2. **Date label:** start date through end date or `Present`.
3. **Job title:** primary role label.
4. **Department:** separate, readable line.
5. **Salary:** amount, currency, and cadence only for authorized viewers.
6. **Current/status badge:** visible `Current`, `Active`, or `Inactive` text.
7. **Change summary:** explicit “what changed” text, with arrows only as a supporting cue.
8. **Duration:** derived elapsed time for the assignment.
9. **Stamp:** Admin-only created/edited actor and timestamp.
10. **Actions:** permission-gated Edit, Mark inactive, and Restore controls.

## 2. Default vertical timeline

- Render three separate sections in this order:
  1. **Scheduled future assignments**, ordered by earliest effective date first.
  2. **Current assignment**, clearly marked with a filled marker **and** `Current` badge.
  3. **Past assignments**, ordered by newest effective date first.
- Scheduled entries appear before the current and past sections and are visibly labelled `Scheduled`.
- Use the earliest effective date first within Scheduled, so a record taking effect soonest appears closest to the Current section.
- Past assignments use newest effective date first and never include future-dated or current records.
- The current assignment is derived only from the server's effective-date/state result for the viewing date; it is never inferred from list position or a client-provided flag.
- Example current announcement: “Current. HR Manager, Human Resources, from 1 March 2026.”
- Past entries show the date range ending immediately before the next assignment, per approved date semantics.
- Future-dated records are labelled `Scheduled` and must not be marked `Current` before their effective date.
- The sample employee is Maya Chen (E-001), aligned with Task 2. Sample current assignment: HR Manager / Human Resources / PHP 92,000.00 per month.

## 3. Variants

### Vertical desktop - recommended

Full details, change copy, durations, Admin-only stamps/status, and available actions.

### Vertical mobile - about 560px

Single column, labeled metadata, wrapping actions, visible line/marker, no clipped dates or horizontal page overflow.

### Compact list

For small profile summaries. Show effective date, job, department, current badge, and authorized salary. Use a Details button to expand or navigate to full history. Do not compress change summaries into ambiguous symbols.

### Horizontal overview

Optional on wide screens for short histories and summary-only use. Preserve vertical history as the full-detail and accessible alternative. Ensure the horizontal rail is keyboard-scrollable and has a visible scroll affordance.

## 4. Entry types and change summaries

| Type | Example text |
|---|---|
| First job / hired | `First recorded assignment: HR Generalist in Human Resources.` |
| Job change in same department | `Job: HR Generalist → HR Manager. Department unchanged: Human Resources.` |
| Department transfer | `Department: Finance → Human Resources. Job remains Accountant.` |
| Salary-only change | `Salary increased by PHP 7,000.00, from PHP 85,000.00 to PHP 92,000.00 per month.` |
| Ended / separated | `Assignment ended 30 November 2026 following separation.` |

Always include words and before/after values. Arrows or icons reinforce the description and are never the only indication. Salary transition values are shown only to viewers authorized to see salary.

## 5. Duration and date integrity

- Display whole calendar years and remaining months, such as `2 yrs 3 mos`.
- For an assignment under one month, show days (for example `18 days`).
- For current assignments, calculate through today in the viewer's timezone.
- Do not display negative duration; for invalid dates, show a warning and omit the derived duration.
- **Possible gap:** `This assignment ends 30 Jun 2023; the next begins 5 Jul 2023. There are 4 days with no recorded job history.`
- **Overlap:** `This entry overlaps the next assignment by 2 days. Review effective dates before saving.`
- Do not silently modify data. The product owner must decide if these warnings block save, require acknowledgement, or remain informational.

## 6. States and long history

### Loading

Show stable skeleton entries and announce `Loading job history…` using a status region. Preserve surrounding profile context.

### Empty

Show **“No job history yet”** with an explanatory sentence. Show **Add job history** only when the viewer has Add permission.

### Error

Show **“Job history couldn’t load”** with Retry. Keep the employee profile visible; do not render an error as an empty history.

### Inactive

Admin/Superadmin view may show inactive entries with a muted but readable surface, explicit `Inactive` badge, deactivation stamp, and permission-gated Restore. Do not rely on desaturation or red alone.

### Long history

Show a bounded set of recent entries, then **Show earlier history**. Load a page above the oldest visible entry while preserving chronology and keyboard position. Avoid nested scroll containers on mobile.

## 7. Role views

### Admin / Superadmin

When permitted, show Status, Stamp, inactive entries, and authorized row actions. Role does not grant every action by itself: Add, Edit, Mark inactive, Restore, Salary view, and Stamp view are separate capabilities.

### Regular User

Omit Status and Stamp and never return inactive entries unless policy explicitly authorizes them. Show actions only if the matching permission exists. Salary is hidden by default pending approval of a sensitive-data policy.

## 8. Interaction

- Hover: subtle surface tint and border emphasis; never reveal essential actions exclusively on hover.
- Focus: visible 3px primary ring; ensure it is not clipped.
- Expand: a button with changing label and `aria-expanded` reveals full entry details.
- Add: opens the Job History form with the employee number prefilled and read-only.
- Edit: opens the same form populated for the selected entry.
- Mark inactive: explicit confirmation names the assignment, explains soft-delete/restore availability, and offers Cancel.
- Restore: follows the approved Restore permission and confirmation pattern.
- After successful save: refresh/reorder entries, announce a specific success message, and return focus to the saved entry or original trigger.
- On save failure: preserve form values, show an actionable inline error, and never show a success state.

## 9. Responsive rules

### About 900px

- Keep a single vertical column with full-width cards.
- Move actions to their own footer line if metadata wraps.
- Do not use alternating left/right timeline entries.
- A compact profile summary can link to full history.

### About 560px

- Keep vertical line and markers visible.
- Use one column; allow metadata/actions to wrap.
- Keep dates, job, department, Current/status labels, and available actions visible.
- Use at least 40px action targets and 16px page gutters.
- Prefer Show earlier history over nested scroll containers.

## 10. Accessibility

- Use an ordered list: `<ol>` containing `<li>` entries.
- Announce each entry in sensible order: current/state, job, department, date range; example: “Current. Senior Accountant, Finance, from 1 March 2026.”
- Current badge is visible text, even with a filled marker.
- Keyboard order: Add (if permitted), entry details toggle, Edit, Mark inactive/Restore, Show earlier history.
- Use semantic headings/buttons, accessible action names, `aria-expanded`, and polite live status announcements.
- Inline form errors use field associations and first-invalid-field focus.
- Maintain at least 4.5:1 text contrast and 40px minimum interactive targets.
- Do not send salary data to clients without Salary view permission. Omit it entirely if a “Restricted” disclosure would itself be undesirable.
- Respect reduced motion and do not make animation necessary to understand state.

## Date and money format

- Date: `D MMM YYYY`, for example `1 Mar 2026`.
- Date range: `1 Mar 2026 — Present`.
- Stamps use viewer timezone and include time for event ordering.
- Currency: `PHP 92,000.00 / month` (currency code, thousands separators, exactly two decimals, cadence).
- Use tabular numerals for amounts.
- If currency is unknown, show `Currency not set`; do not infer or default an amount.
- Omit salary for unauthorized viewers, including screen-reader output.

## Developer props specification

```ts
type JobTimelineProps = {
  entries: JobTimelineEntry[];
  role: 'superadmin' | 'admin' | 'user';
  permissions: {
    viewSalary: boolean;
    viewStamp: boolean;
    viewStatus: boolean;
    add: boolean;
    edit: boolean;
    deactivate: boolean;
    restore: boolean;
  };
  employee: {
    id: string;
    employeeNo: string;
    firstName: string;
    lastName: string;
  };
  loading?: boolean;
  error?: string | null;
  variant?: 'vertical' | 'compact' | 'horizontal';
  onAdd?: () => void;
  onEdit?: (entry: JobTimelineEntry) => void;
  onDeactivate?: (entry: JobTimelineEntry) => void;
  onRestore?: (entry: JobTimelineEntry) => void;
  onRetry?: () => void;
};

type JobTimelineEntry = {
  id: string;
  effectiveDate: string; // ISO YYYY-MM-DD
  endDate?: string | null;
  job: { id: string; code: string; title: string };
  department: { id: string; code: string; name: string };
  salary?: {
    amount: number;
    currency: string;
    cadence: 'hour' | 'month' | 'year';
  };
  status: 'scheduled' | 'active' | 'inactive';
  stamp?: {
    verb: 'created' | 'edited' | 'deactivated';
    actor: string;
    at: string;
  };
  changeSummary?: string;
  isCurrent?: boolean; // server-derived; true only for the active record in effect
  isScheduled?: boolean; // server-derived; true only when effectiveDate is after asOfDate
  durationLabel?: string;
};
```

Default-deny missing permission values. UI gating does not replace server-side authorization.

The component receives the complete authorized entry set and an API-provided `asOfDate` (or server derives the same date in one consistent timezone). Server classification is authoritative:

- `scheduled`: `status === 'scheduled'` or `effectiveDate > asOfDate`;
- `current`: `status === 'active'`, `effectiveDate <= asOfDate`, and no end date (or `asOfDate` is within the approved inclusive range);
- `past`: an active or inactive non-current record with `effectiveDate <= asOfDate`;
- `inactive`: retained in the Past section only when the viewer is permitted to see inactive history.

Never let a client-only `isCurrent` or `isScheduled` flag establish status. Render Scheduled first, then Current, then Past. Scheduled records use ascending effective date; Past records use descending effective date.

## Do and Don't

### Do

- Show a visible Current label.
- Explain changes in text with before/after values.
- Keep the Scheduled → Current → Past section order and explicit date ranges.
- Keep permitted inactive history auditable for Admin views.
- Omit sensitive salary data from unauthorized responses and UI.

### Don't

- Depend on color alone for any state.
- Use a filled dot as the only Current marker.
- Use an arrow or salary color without words.
- Show audit stamps or inactive data to unauthorized Users.
- Hide actions until hover.
- Silently repair gaps, overlaps, or malformed dates.

## Open questions

1. Confirm the explicitly requested Sprint 3 palette supersedes the Evergreen tokens in the Sprint 2 HTML mockup.
2. Confirm authoritative currency and salary cadence; PHP/month is illustrative.
3. For authorized salary viewers, show exact before/after values, delta only, or both?
5. Are end dates inclusive? Should duration round down to calendar months?
6. Should gap/overlap warnings block save, require acknowledgement, or remain informational?
7. Does Restore use the Mark inactive permission or a separate permission?
8. Can regular Users with a history-view right access inactive history?
9. Should long histories load by button pagination or automatic scroll?
