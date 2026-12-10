# Sprint 2 — Task 3 developer handoff

**Ticket:** S2-UIX-03

**Mockups:** [task-3-hifi-mockups.html](./task-3-hifi-mockups.html)

## Reference and palette decision

The requested `docs/reference/professor-index.html` was absent from the Task3
checkout, so its markup, CSS, and breakpoints could not be verified. The
mockups use the blue token values explicitly supplied in the task. The tracked
[Hope ERP design system](../hope-erp-design-system.md) and
[style guide](../hope-erp-style-guide.html) use a different evergreen/warm-cream
palette, including `#397E68` primary, `#263D34` sidebar, `#FAF9F5` page, and
10px large radius. This discrepancy is intentional and visible in the HTML;
confirm the authoritative palette before implementation. Do not silently mix
the two token sets.

The design system's general component and accessibility guidance remains
useful, but the mockups follow the brief-supplied colors. The 560px mobile and
900px tablet samples are provisional because the professor CSS is unavailable.

## 1. Screen-by-screen specification

### Shared shell — shown once in the mockups

| Area | Specification |
|---|---|
| Desktop viewport | 1440px example; fixed 256px sidebar, 68px top bar, content max-width 1200px. |
| Sidebar | Hope ERP mark, Dashboard, Customers, Products, Price History; selected route is visibly highlighted and exposes `aria-current="page"`. |
| Top bar | Breadcrumb, current role badge, account/avatar control. |
| Page frame | 32px desktop content gutters, 16px mobile gutters; title and short purpose statement precede the toolbar. |
| Narrow navigation | Replace the sidebar with a visible, labeled menu control; do not compress navigation text into unlabeled icons. |
| Reuse | The HTML shows the shell once. Other desktop artboards represent content placed inside the same shell. |

### Customer list — Admin/Superadmin

- Toolbar: Active/Inactive/All tabs with full status counts, labeled search,
  and `+ Add Customer` when `customers.add` is granted.
- Columns: Customer No., Customer Name, Address, Pay Terms, Status, Stamp,
  Actions.
- Default Active example rows: C-001 Acme Corporation / Net 30; C-002 Globex
  Industries / Net 45; C-003 Initech LLC / COD; C-005 Stark Enterprises /
  Net 15. Address values were not supplied and display `—`.
- C-004 Umbrella Corp / Prepaid is shown in the Inactive preview, with
  `DELETED · user1 · 2026-10-13 1:01 PM` and Restore.
- Admin/Superadmin only: status tabs, Status, Stamp, inactive rows, and
  Restore. Edit, Mark inactive, and Add remain individually permission-gated.
- Search fields: Customer No., Customer Name, Address, Pay Terms.

### Customer list — User

- Active rows only. Omit status tabs, Status, Stamp, and inactive rows.
- Columns: Customer No., Customer Name, Address, Pay Terms, Actions.
- Show Edit/Delete only when the matching rights exist; show `—` when no row
  action is allowed. Add is separately controlled by `customers.add`.

### Customer Add/Edit modal

- Medium dialog, 520px maximum width; mobile uses a full-height sheet.
- Fields: Customer Name (required, placeholder `Enter customer name`),
  Address (optional, placeholder `Street address, unit, city, etc.`), and
  Payment Terms (required select).
- Add: Customer No. is assigned after save. Edit: prefilled, read-only
  Customer No. and prefilled values.
- Footer has Cancel and Save Customer / Save Changes. Show inline errors,
  preserve values, and focus the first invalid field after submit.
- Do not expose Status or Stamp as editable form fields.

### Product list — Admin/Superadmin and User

- Admin columns: Prod Code, Description, Unit, Current Price, Status, Stamp,
  Actions. User omits tabs, Status, Stamp, and inactive rows.
- Search fields: Prod Code, Description, Unit, Current Price.
- Sample rows: P-001 Industrial Widget A / pcs / $13.75; P-002 Steel Bracket
  Heavy / pcs / $48.50; P-003 Lubricant Oil 5L / can / $28.00; P-005 Copper
  Wire 2.5mm / meter / $2.35. P-004 Safety Gloves XL / pair is inactive.
- Current Price is right-aligned and tabular. It is read-only. Product
  Description/Unit edits do not edit price entries.
- P-006 Shipping Carton / box is an additional illustrative no-price state:
  show `—` and `No price yet`, never `$0.00`. Show Set price only with Add
  Price permission.
- Actions: Prices requires price-history view access; product Edit and Mark
  inactive require their own rights.

### Product Add/Edit modal

- Medium dialog, 520px maximum width; full-height sheet at mobile.
- Add: Product Code is assigned after saving.
- Edit: Product Code is read-only; Description and Unit are prefilled.
- Description and Unit are required. Example units: pcs, can, pair, meter,
  box, kg, liter.
- Current Price is read-only context; use helper `Set prices under Prices.`
- No Status or Stamp controls in the form.

### Price History modal

- Large dialog, 940px maximum width, title includes description and Prod Code.
- Current-price summary remains above history.
- History order: Effective Date descending (newest first). Unit Price is
  right-aligned, tabular, and consistently formatted to two decimals.
- Admin/Superadmin sees Active/Inactive/All tabs, Status, Stamp, and authorized
  Restore action. User sees Active prices only; hide the tabs, Status, Stamp,
  and Inactive data.
- Optional helpers in the mockup: `CURRENT PRICE TODAY`, `SCHEDULED — starts
  {date}`, and signed price change with text. Do not rely on color or an arrow
  alone.
- The example dates and non-current values for P-003 are illustrative; only
  `$28.00` was given as current sample data.

### Add/Edit Price modal

- Child dialog opens above the still-open Price History dialog. Keep the
  parent inert/dimmed; only the child accepts input.
- Product identity and Product Code remain visible and read-only.
- Fields: Effective Date (required date-only input with keyboard-operable
  date picker) and Unit Price (required, `$` prefix, non-negative, two
  decimals).
- Errors retain entered values. Suggested copy:
  - `Enter an effective date.`
  - `Enter a valid date in mm/dd/yyyy format.`
  - `A price already exists for this effective date.`
  - `Enter a price of $0.00 or more.`
  - `Enter a valid amount, such as 28.00.`
  - `Enter no more than 2 decimal places.`
  - Optional past-date warning: `This date is in the past. Saving it may
    change today's current price.`
- Cancel/Close/Escape closes the child first and returns focus to the exact
  Add Price/Edit action. On save, refresh history and return focus to the
  updated row (or history heading if it moved).

### Mobile mockups — about 560px

- Customer and Product lists use labeled cards; actions remain visible and
  independently permission-gated.
- Product Price History uses a full-screen sheet with product identity and
  today's current-price summary visible. The included example uses the User
  view (Active entries only) and shows permission-gated Add/Edit actions.
- Use the same full-height sheet treatment for customer/product forms.
- At about 900px, keep semantic tables and allow horizontal scrolling instead
  of clipping required columns.
- At about 560px, cards replace wide lists; search and tabs wrap. Avoid page
  overflow. Exact breakpoints require confirmation against the missing
  professor reference.

## 2. Current Price assumption

**Assumption from Task2:** Current Price is the latest price whose status is
Active and whose Effective Date is on or before today. Inactive and
future-dated entries do not determine today's current amount. A future
eligible price may be labeled Scheduled, but it does not replace today's
amount before its effective date.

The current-price values, future example, and history rows are illustrative.
Confirm the date boundary/timezone and database behavior before implementation.
Do not silently treat an empty price as zero.

## 3. Design tokens and layout

| Token | Value | Use |
|---|---|---|
| Primary | `#1e40af` | Primary actions, active navigation |
| Primary dark | `#1e3a8a` | Pressed/hover action and high-contrast link text |
| Primary light | `#3b82f6` | Accent detail; use dark text if used as a surface |
| Accent | `#0ea5e9` | Scheduled/informational cue, with dark text |
| Success / Danger / Warning | `#10b981` / `#ef4444` / `#f59e0b` | Semantic marker; pair with readable dark text and a status label |
| Page / Surface | `#f8fafc` / `#ffffff` | Canvas and cards/dialogs |
| Text / Muted | `#0f172a` / `#64748b` | Body text / supporting text |
| Border / Sidebar | `#e2e8f0` / `#0f172a` | Decorative divider / navigation |
| Radius | `12px` | Card, dialog, and primary grouping radius |
| Spacing | 4 / 8 / 12 / 16 / 24 / 32px | Gap and padding scale |
| Type | Inter 400/500/600/700 | Page 28–32px; section 20px; body 14px; headers/captions 12px |

No external font or library is loaded by the static mockup. Use Inter through
the app's approved font setup, with Arial/Helvetica fallback.

## 4. Component inventory and states

| Component | State guidance |
|---|---|
| Primary / secondary / ghost / danger buttons | Default, subtle hover, visible focus, pressed without layout shift, readable disabled state; errors are explained in text. |
| Inputs and select | Persistent labels, clear boundary, visible focus, read-only explanation, associated error text. |
| Filter tabs | Selected state has text and `aria-selected`; keyboard focus is visible; hide tabs for regular users. |
| Search | Labeled input, clear query control when non-empty, announce result count; request failure is not an empty state. |
| Table | Semantic header cells, sticky header where useful, zebra/hover cues, numeric alignment; table-level loading/error/empty states are explicit. |
| Status badge | Active/Inactive/Current/Scheduled visible as words; color is supplementary. |
| Action buttons | Text labels Edit, Delete/Mark inactive, Restore; visible focus; omit unauthorized actions instead of showing disabled controls. |
| Modal | Medium form, large history, mobile sheet; title, close, body, footer; focus trap and return; child price form is topmost. |
| Alert / empty state | Clear heading/message and next step; a request failure must not look like “no records.” |

Every interactive component supports default, hover, focus, active, disabled,
and error behavior where those states apply. Static badges have no hover,
focus, active, or disabled state. Errors are explicit text and associated
with their field or operation.

## 5. Accessibility and contrast

Contrast ratios are calculated from the brief-supplied tokens:

| Pair | Ratio | Result |
|---|---:|---|
| White on Primary `#1e40af` | 8.72:1 | Pass |
| White on Primary Dark `#1e3a8a` | 10.36:1 | Pass |
| `#0f172a` on Primary Light `#3b82f6` | 4.85:1 | Pass |
| Muted `#64748b` on white | 4.76:1 | Pass |
| Dark text on Accent / Success / Danger / Warning | 6.44 / 7.04 / 4.74 / 8.31:1 | Pass |
| White on Primary Light / Accent / Success / Danger / Warning | 3.68 / 2.77 / 2.54 / 3.76 / 2.15:1 | Fail for normal text; do not use white labels there |
| Border `#e2e8f0` against white | 1.23:1 | Fail as the sole meaningful control boundary; reserve for decorative dividers |

Checklist:

- Visible focus ring, logical keyboard order, and labeled icon-only controls.
- Minimum 40px hit target on mobile; standard controls are at least 42px and
  compact mobile actions are 40px high.
- Status conveyed by words and visual cue, never color alone.
- Modal opens at the first editable field; Escape closes the topmost dialog;
  focus returns to the opener.
- Input errors are associated with fields, and values survive failed
  validation or requests.
- Use semantic table headers and `aria-sort`; right-align tabular prices.
- Respect reduced-motion preference.

## 6. Table behavior

- Default Customer and Product sort: identifier ascending. Confirm with the
  developer/professor.
- Price History sort: Effective Date descending.
- Customer search: Cust No., Customer Name, Address, Pay Terms.
- Product search: Prod Code, Description, Unit, Current Price.
- Use sticky headers in long table containers. Use row hover/zebra as
  supplementary scanning cues; never hide actions until hover.
- Truncate long addresses only; preserve the full value in an accessible
  description/tooltip. Do not truncate IDs, prices, or status.
- At about 900px, horizontally scroll a semantic table. At about 560px,
  render labeled cards. Verify these provisional breakpoints against the
  professor CSS.

## 7. Role and permission visibility

| Element / action | Superadmin | Admin | User |
|---|---|---|---|
| Active Customer/Product data | If view permission exists | If view permission exists | Active records only, where permitted |
| Tabs, Status, Stamp, Inactive records | Visible | Visible | Hidden |
| Add Customer/Product/Price | Matching add permission required | Matching add permission required | Matching add permission required |
| Edit | Matching edit permission required | Matching edit permission required | Matching edit permission required |
| Delete / Mark inactive | Matching delete permission required | Matching delete permission required | Matching delete permission required; no inactive data |
| Restore | Admin data visibility and matching delete/restore permission | Admin data visibility and matching delete/restore permission | Hidden |
| View Price History | Product/price view permission | Product/price view permission | View permission; price mutations still separate |

Suggested design-facing permission names are `customers.add/edit/delete`,
`products.add/edit/delete`, and `prices.add/edit/delete`. Confirm exact
backend keys and whether Restore has a separate right. Enforce access on the
server; hiding a button is not authorization.

## 8. Interaction notes

- Search filters only the authorized dataset and combines with the selected
  status tab. Clearing search does not change the selected tab.
- Tabs are Admin/Superadmin only; selecting a tab preserves query and resets
  pagination.
- Add/Edit opens only with the matching permission and focuses the first
  editable field. Escape/Close is guarded while saving and prompts before
  discarding dirty values.
- Delete/Mark inactive should explain the soft-delete consequence and use a
  confirmation step. Inactive records are marked, never erased.
- Restore returns the record to Active and refreshes the counts/list.
- For stacked dialogs, close only the child price form first. On save, refresh
  the parent history without closing it.
- Errors preserve values and are explicit. Do not replace a failed list
  request with an empty state or show success after a failed mutation.

## 9. Suggested React/Tailwind components

- `AppShell`, `SidebarNav`, `TopBar`, `RoleBadge`
- `CustomersPage`, `CustomerToolbar`, `CustomerTable`, `CustomerFormDialog`
- `ProductsPage`, `ProductToolbar`, `ProductTable`, `ProductFormDialog`
- `PriceHistoryDialog`, `PriceHistoryTable`, `PriceFormDialog`
- Shared `FilterTabs`, `SearchField`, `StatusBadge`, `AuditStamp`,
  `PermissionGate`, `ConfirmSoftDeleteDialog`, and `EmptyState`

Suggested files can follow existing App Router conventions, for example
`app/(protected)/customers/page.tsx`, `app/(protected)/products/page.tsx`,
and feature components in `components/customers/`, `components/products/`,
and `components/prices/`. Treat these as names, not an instruction to create
application code in this documentation-only task.

## 10. Existing reuse and new CSS

Inspected the tracked app CSS and component usage:

- Existing generic button patterns are `.button`, `.button-dark`,
  `.button-light`, and `.button-small` in `app/globals.css`. The current
  implementation uses evergreen colors, 5px corners, and mostly 41–50px
  heights; reuse the button structure only after the palette and sizing are
  reconciled.
- Existing `.auth-field`, `.auth-form`, and input styles are authentication
  specific. Reuse their persistent-label pattern, not the auth layout/classes
  as ERP components.
- Tailwind is imported in `app/globals.css`.
- No existing domain data-table, filter-tab, status-badge, audit-stamp, ERP
  shell, or modal CSS/component was found in the tracked app styles/components.

New classes/components needed: `.erp-shell`, `.sidebar-nav`,
`.role-badge`, `.filter-tabs`, `.search-field`, `.data-table`,
`.status-badge`, `.audit-stamp`, `.row-actions`, `.form-dialog`,
`.price-history-dialog`, `.mobile-record-card`, and `.alert`/`.empty-state`.
Implement reusable React components rather than styling each screen
independently.

## 11. Design decisions

- A fixed desktop sidebar creates a consistent route context across modules.
- Admin-only audit/status controls protect inactive-record visibility.
- Text labels accompany status colors and action icons for accessibility.
- Price history is separate from product editing to preserve dated price
  records.
- Current price is summarized above the history to reduce ambiguity.
- A “No price yet” state is distinct from `$0.00` to avoid financial errors.
- Mobile labeled cards retain data context better than a compressed table.

## 12. Open questions and known gaps

1. Provide the professor reference HTML and confirm its exact CSS palette,
   screen details, and breakpoints.
2. Resolve blue task tokens vs. tracked evergreen design-system tokens before
   coding.
3. Confirm Current Price rule and timezone/date boundary.
4. Confirm Customer/Product field limits, Payment Terms options, valid units,
   currency, and whether zero is valid.
5. Confirm whether future prices are allowed, how duplicate effective dates
   are handled, and whether inactive entries block Restore.
6. Confirm exact permission keys and whether Price History view is separately
   permissioned.
7. Confirm whether Restore maps to Delete or has its own permission.
8. Confirm sort order and mobile breakpoint behavior against the reference.
9. Confirm whether the P-006 no-price and illustrative P-003 price-history
   examples should be retained.
