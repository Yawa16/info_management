# Sprint 2 — Task 3 developer handoff

**Ticket:** S2-UIX-03 · **Prototype:** [Task 3 high-fidelity mockups](./task-3-hifi-mockups.html)

This handoff turns the S2-UIX-01 Customer and S2-UIX-02 Product/Price History
patterns into a consistent, accessible visual specification. Reuse the tracked
[Hope ERP design system](./hope-erp-design-system.md) and
[style guide](./hope-erp-style-guide.html) exactly. Do not introduce new
colors, typography, spacing, radii, shadows, or component states.

## 1. Screen-by-screen specification

### Shared desktop application shell

| Property | Specification |
|---|---|
| Viewport | 1440px desktop. Expanded 256px sidebar and remaining content area. |
| Content | Center a maximum 1200px content region within the work area; 32px desktop gutters. Keep tables readable; use horizontal scrolling rather than compressing required content. |
| Sidebar | Existing evergreen surface, white/secondary labels, active navigation indicator, 20px icons, and `aria-current="page"`. Customers and Products are distinct navigation items. |
| Page frame | Warm cream page surface; 28px/36px semibold page title; 14px/20px body; 12px/16px table headers/captions. |
| Components | Existing buttons, text/search inputs, select, status tabs/badges, data table, pagination, form dialog, confirmation dialog, toast/alert, and responsive drawer. |
| Responsive reference | 1280px wide-layout breakpoint, 1024px compact sidebar, 768px navigation drawer and card lists, 480px single-column mobile controls and full-width sheets/dialogs. |

### Mockup 1 — Customer Management (Admin and User, desktop 1440)

| Area | Specification |
|---|---|
| Admin toolbar | `Customers` title, `+ Add Customer` when authorized, Active/Inactive/All tabs with counts, labeled Search, clear action, and result count. |
| Admin columns | Cust No, Customer Name, Address, Pay Terms, Status, Stamp, Actions. Show status text with badge/icon and inactive-row shading. |
| User columns | Cust No, Customer Name, Address, Pay Terms, authorized Actions. Active rows only; omit Status, Stamp, tabs, and inactive rows. |
| Rows | C-001 Acme Corporation / Net 30; C-002 Globex Industries / Net 45; C-003 Initech LLC / COD; C-004 Umbrella Corp / Prepaid (inactive); C-005 Stark Enterprises / Net 15. Addresses are `—` because no sample addresses were supplied. |
| Actions | Active rows: Edit and Delete individually gated by `Edit Customer` / `Delete Customer`. Inactive rows: Restore gated by `Delete Customer` and Admin/Superadmin visibility. |
| Search behavior | Match Cust No, Customer Name, Address, and Pay Terms case-insensitively. Apply the query within the selected status; counts remain full status totals. |

### Mockup 2 — Add/Edit Customer dialog

| Area | Specification |
|---|---|
| Layout | Existing right-side form dialog, 480px maximum width, scrollable body, persistent footer. At mobile width use the full available screen/sheet. |
| Fields | Customer Name (required), Address (optional), Pay Terms (required drop-down). Cust No is generated on Add and read-only on Edit. |
| Guidance | Status and Stamp are never editable. Do not expose status controls in the form. |
| Actions | Cancel, Save, close. Add/Edit entry points require their matching right. Guard unsaved edits before dismissing. |
| Validation | Required errors appear on blur and submit, remain associated with the field, and move focus to the first invalid field on submit. Preserve input on failure. |

### Mockup 3 — Product Management (Admin and User, desktop 1440)

| Area | Specification |
|---|---|
| Admin columns | Prod Code, Description, Unit, Current Price (right-aligned), Status, Stamp, Actions. |
| User columns | Prod Code, Description, Unit, Current Price (right-aligned), authorized Actions. Active rows only; no Status or Stamp. |
| Rows | P-001 Industrial Widget A / pcs / $13.75; P-002 Steel Bracket Heavy / pcs / $48.50; P-003 Lubricant Oil 5L / can / $28.00; P-004 Safety Gloves XL / pair / — (inactive); P-005 Copper Wire 2.5mm / meter / $2.35. |
| Price hint | Show secondary `Next price from {date}` only when an Active future price exists. Keep today's calculated amount primary. The prototype's sample future schedule is illustrative. |
| Actions | Prices opens history for product viewers. Add/Edit/Delete Product require their matching rights. Inactive product row offers Restore only, subject to Delete Product and Admin/Superadmin visibility. |

### Mockup 4 — Add/Edit Product dialog

| Area | Specification |
|---|---|
| Layout | Existing right-side form dialog with persistent footer. |
| Fields | Prod Code is system-assigned on Add and read-only on Edit; Description and Unit are required. Unit options: pcs, can, pair, meter, box, kg, liter. |
| Current Price | Read-only context on Edit only; never an input. Use helper text `Set prices under Prices.` |
| Actions | Cancel and Save. `Add Product` / `Edit Product` rights gate the whole form. |

### Mockup 5 — Price History dialog (Admin and User)

| Area | Specification |
|---|---|
| Title | `Price History — {Product description} ({Prod Code})`. |
| Admin controls | Active / Inactive / All tabs with counts, `+ Add Price` if authorized, Status and Stamp. |
| User controls | Active rows only; no tabs, Status, Stamp, or Inactive rows. Price mutations remain individually gated. |
| Columns | Effective Date, Unit Price (right-aligned), Status, Stamp, authorized Actions. User view omits Status and Stamp. |
| Current marker | Mark the current row with icon plus text `CURRENT PRICE TODAY`; never use color alone. Show a separate `Current price today: {amount}` summary. |
| Future row | Distinguish with a clock icon plus text `SCHEDULED — starts {date}`. A future price never replaces today's price before its date. |
| Example P-003 history | Illustrative only: 12/15/2026 $29.00 Active (future); 10/01/2026 $28.00 Active (current in the example); 07/01/2026 $27.00 Inactive. The source supplies only the $28.00 current value, not these dates or other prices. |
| Inactive action | Restore requires Delete Price and Admin/Superadmin visibility. Active Edit/Delete actions require their respective rights. |

### Mockup 6 — Add/Edit Price form

| Area | Specification |
|---|---|
| Layout | Existing form dialog, scrollable body, persistent footer; full-screen sheet on mobile. Show product identity throughout. |
| Effective date | Required date-only value with `mm/dd/yyyy` hint and keyboard-operable date picker. |
| Unit price | Required currency value, `$` prefix, exactly two decimals, no negatives; align numeric display right. |
| Validation | `Enter an effective date.`; `Enter a valid date in mm/dd/yyyy format.`; `A price already exists for this effective date.`; `Enter a price of $0.00 or more.`; `Enter a valid amount, such as 28.00.`; `Enter no more than 2 decimal places.` |
| Past date | Non-blocking warning: `This date is in the past. Saving it may change today's current price.` |
| Actions | Save Price requires Add Price/Edit Price; preserve values on field/server errors. Check duplicate product/effective date on client and server; server is authoritative. |

### Mockup 7 — Mobile (390px)

| Screen | Specification |
|---|---|
| Customer list | One-column labeled cards with C-001..C-005 data. User sees Active only and no Status/Stamp. Actions stay visible at each card bottom. |
| Product list | One-column labeled cards with P-001..P-005 data. Right-align currency; show `—` plus accessible `No price yet` for P-004; show future hint only when available. |
| Price History | Full-screen sheet for P-003 with current-price summary, future row, active price, and only the permitted user controls. |
| Controls | 16px page gutters, 40px minimum touch targets where space permits, wrapping buttons, no horizontal page overflow. Dialog body scrolls; title/close and footer actions remain reachable. |

## 2. Component and token references

| Component | Existing token/pattern | Spacing / dimensions |
|---|---|---|
| Page/sidebar | `--color-page`, `--color-sidebar`, `--color-sidebar-text`, `--color-sidebar-text-secondary` | 256px expanded sidebar; 72px compact; 32px desktop / 24px tablet / 16px mobile page gutters. |
| Main/surface | `--color-surface`, `--color-border`, `--shadow-card` | 1200px max content width; 20px panel padding; 10px radius. |
| Primary action | `--color-primary-600`, hover `--color-primary-700`, pressed `--color-primary-800` | 40px default, 48px large; 14px semibold. |
| Secondary action | Surface + `--color-border` + `--color-primary-800` | 40px default; use explicit action labels. |
| Destructive action | `--color-danger-700`, hover `--color-danger-800-solid` | 40px default; confirmation identifies target and soft-delete consequence. |
| Inputs/selects | `--color-surface`, `--color-border`, `--color-focus` | 40px minimum control height; 14px input text; 12px persistent label. |
| Status badge | `--color-success-50/800`, `--color-danger-50/800` | `--radius-pill`; visible status text plus icon. |
| Inactive row | `--color-row-deleted`, `--color-row-deleted-secondary` | Keep normal text contrast; use `Inactive` text in addition to shading. |
| Dialog | `--color-surface`, `--color-border`, `--shadow-dialog` | 480px max form width; 20px/24px padding; sticky footer. |
| Spacing | `--space-1` through `--space-16` | 4, 8, 12, 16, 20, 24, 32, 40, 48, 64px; no new spacing values. |
| Type | Inter with Arial/Helvetica fallback | Title 28/36 semibold; section 20/28; body 14/20; headers/captions 12/16. |

### Table columns and alignment at 1440px

Widths are design targets within a 1120px table viewport; allow horizontal
scrolling rather than shrinking labels or values. Actions remain visible
without hover.

| Table | Column | Target width | Alignment |
|---|---|---:|---|
| Customer Admin | Cust No / Customer Name / Address / Pay Terms | 96 / 190 / 170 / 115px | Left |
| Customer Admin | Status / Stamp / Actions | 100 / 255 / 180px | Left; actions grouped to the right |
| Customer User | Cust No / Customer Name / Address / Pay Terms / Actions | 96 / 210 / 210 / 130 / 180px | Text left |
| Product Admin | Prod Code / Description / Unit / Current Price | 105 / 230 / 90 / 130px | Text left; Current Price right |
| Product Admin | Status / Stamp / Actions | 100 / 255 / 180px | Left; actions grouped to the right |
| Product User | Prod Code / Description / Unit / Current Price / Actions | 105 / 250 / 90 / 140 / 190px | Text left; Current Price right |
| Price History Admin | Effective Date / Unit Price / Status / Stamp / Actions | 150 / 130 / 110 / 240 / 180px | Date left; Unit Price right |
| Price History User | Effective Date / Unit Price / Price state / Actions | 150 / 130 / 300 / 180px | Date/state left; Unit Price right |

## 3. Interaction and state table

| Event | Result |
|---|---|
| Search input | Filter visible rows as the user types; remote requests debounce 250ms. Keep focus in Search and announce result count. Search combines with selected status. |
| Clear search | Clear the query without changing the selected status tab. |
| Status tab change | Change Active/Inactive/All result set for Admin/Superadmin only. Retain search query; reset pagination to page 1. |
| Add | Open the matching dialog only when the corresponding Add right is present. Focus first editable field; trap dialog focus. |
| Edit | Open form for selected active record/price; focus first editable field; keep identifiers read-only. |
| Delete | Open explicit confirmation. Blocked delete reports the authoritative active sales/sale-line count and offers Close only. Success soft-deletes and refreshes counts/list. |
| Restore | Confirm target and return record to Active. Hide action if matching Delete right is absent. |
| Validation timing | Validate required inputs on blur; after first error revalidate on input/change; validate all on submit and focus first invalid. Past price date is a non-blocking warning. |
| Loading | Preserve current values and stable control sizes; set busy state and prevent duplicate submit. Do not represent a failed request as an empty result or success. |
| Success toast | `Customer added/updated.`, `Product added/updated.`, `Price added/updated.`, `Customer moved to Inactive.`, `Product moved to Inactive.`, or `Price moved to Inactive.` Return focus to the originating list/action. |
| Restore success | Announce `Customer restored.`, `Product restored.`, or `Price restored.` Refresh counts and current-price calculation. |
| Request failure | Keep dialog and inputs open. Show exact inline/dialog error; never show a success toast for a failed operation. |

## 4. Data and permission notes

### Role visibility and controls

| Role / data | Visible records and fields | Control rules |
|---|---|---|
| Admin/Superadmin | Active, Inactive, or All; Status and Stamp columns; deleted-row shading; tabs/counts. | Each Add/Edit/Delete action still requires its specific right. Role alone is not authorization. |
| User | Active rows only; no tabs, Status, Stamp, or inactive rows. | Show only individually granted actions. The prototype uses an example User permission set and is not a fixed role contract. |
| Customer | Cust No, Customer Name, Address, Pay Terms. | `Add Customer`, `Edit Customer`, `Delete Customer`; Restore maps to Delete Customer unless a dedicated right is defined. |
| Product | Prod Code, Description, Unit, Current Price. | `Add Product`, `Edit Product`, `Delete Product`; Restore maps to Delete Product unless a dedicated right is defined. |
| Price | Effective Date, Unit Price, derived current/future state. | `Add Price`, `Edit Price`, `Delete Price`; Restore maps to Delete Price unless a dedicated right is defined. |

**The server must enforce every right. The UI must never be the only check.**
The server must also filter inactive rows in SQL for User-facing list/history
requests; hiding inactive rows only in the browser is insufficient.

### Data source per screen

The DB Admin owns views and query implementation. These notes name the fields
each UI state needs; they do not prescribe or duplicate database view logic.

| Screen | Needed fields / result behavior |
|---|---|
| Customer list | Cust No, Customer Name, Address, Pay Terms, active/inactive status, latest audit verb/user/time, permissions for row actions, total/status counts, page metadata. User request returns Active rows only from the server. |
| Customer Add/Edit | Editable Customer Name, Address, Pay Terms; generated Cust No on successful Add; current read-only values on Edit; validation/save result and latest audit stamp. |
| Product list | Prod Code, Description, Unit, current price as of today (or null), next future Active price date if present, status, latest audit stamp, permissions, counts/page metadata. User request returns Active products only. |
| Product Add/Edit | Editable Description/Unit; generated Prod Code on Add; read-only current price context on Edit; validation/save result and latest audit stamp. |
| Price History | Product identity; Effective Date, Unit Price, status, audit verb/user/time, current-as-of-today marker, future marker, per-tab counts, rights. User request returns Active prices only. |
| Add/Edit Price | Product ID, date-only Effective Date, Unit Price, uniqueness validation result, permission, and resulting current/future price state. |
| Mobile list | Same authorized and filtered result fields as desktop, reshaped as labeled cards; do not make a client-side all-records fetch to support layout. |

Current Price is read-only and computed as the latest eligible effective price
as of today. Task 2's illustrative convention excludes Inactive prices and
future-dated prices; confirm the DB view follows that rule. A no-price result
is null/`—`, never zero.

## 5. Responsive rules and breakpoints

| Width | Rule |
|---|---|
| 1280px and wider | Wide content; 1440px desktop artboards show the expanded 256px sidebar and full tables. |
| 1024px and below | Compact 72px sidebar; preserve accessible names and selected navigation state. |
| 768px and below | Sidebar becomes a dismissible drawer with visible menu trigger. Customer/Product tables become labeled cards; retain the same role/permission visibility. |
| 480px and below | 16px page gutters; one-column controls; forms/dialogs use full-width mobile sheet. Keep Close/title and Save/Cancel reachable while body scrolls. |
| 390px target | Mobile mockups show Customer list, Product list, and P-003 Price History. No horizontal page overflow; numeric prices remain right-aligned. |

Honor reduced-motion preferences. No essential information or action may
depend on hover, animation, or viewport-specific color changes.

## 6. Accessibility checklist by screen

### Shared contrast results

Use the design-system pairings and do not alter token values:

| Pair | Contrast | Result |
|---|---:|---|
| Primary text `#202C29` on page `#FAF9F5` | 13.71:1 | Passes normal-text WCAG AA. |
| Primary text `#202C29` on surface `#FFFEFA` | 14.31:1 | Passes normal-text WCAG AA. |
| Secondary text `#58635D` on page `#FAF9F5` | 5.94:1 | Passes normal-text WCAG AA. |
| White on primary action `#397E68` | 4.82:1 | Passes normal-text WCAG AA. |
| White on sidebar `#263D34` | 11.67:1 | Passes normal-text WCAG AA. |
| Focus `#245B4B` against page/surface | 7.46:1 / 7.86:1 | Exceeds 3:1 non-text focus requirement. |
| Active text `#285D3E` on `#E7F1E8` | 6.66:1 | Passes; visible Active text remains present. |
| Inactive text `#9F3029` on `#FBEAE7` | 6.15:1 | Passes; visible Inactive text remains present. |

| Screen | Required accessibility checks |
|---|---|
| Customer list | Persistent column headers and Search label; sortable headers expose `aria-sort`; status has text/icon, not color alone; User receives only Active rows from server; row actions have record-specific names. |
| Customer dialog | Native dialog semantics or `role=dialog`, `aria-modal=true`, labeled title/description; required fields, inline errors with `aria-describedby` and `aria-invalid`; focus trap/return; unsaved-change guard. |
| Product list | Currency right-aligned but remains readable; Current Price and future state use text; inactive row has `Inactive` text as well as tint; action names identify product. |
| Product dialog | Description/Unit have persistent labels; Current Price is clearly read-only; helper states `Set prices under Prices.`; errors are inline; no Status/Stamp form controls. |
| Price History | Dialog title includes product; current marker is icon plus `CURRENT PRICE TODAY`; future marker includes text/date; tabs expose selected state; User is not shown inactive price data. |
| Price form | Date picker is keyboard-operable and announces format; currency label/prefix is announced; exact validation copy is associated; past-date warning is not color-only; duplicate date error retains values. |
| Mobile views | Card values have visible labels; target areas are at least 40px where space allows; sheet has reachable Close and footer actions; focus is visible and not clipped. |

## 7. Asset list

| Asset | Size / usage | Guidance |
|---|---|---|
| Existing logo/wordmark | Existing dimensions | Reuse current project asset; do not redraw or add a new brand mark. |
| Navigation icons | 20px | Use the project's approved licensed icon family; accessible name remains the text label. |
| Search, chevron, calendar, edit, trash, restore, status | 16px | Same approved stroke family. Controls retain text labels or accessible names. |
| Empty-state illustration/icon | 24px maximum | Use the existing library only if available; text `No price yet` remains primary. No new illustration required. |
| Prototype icons | Inline SVG/local CSS only | No external icon/font requests. Replace placeholders with the project's approved icon package during implementation if it differs. |

## 8. Suggested build order

1. Shared tokens and shell/table/dialog primitives from the existing design system.
2. Role-aware table and permission-gated row actions.
3. Customer list, filters/search, Add/Edit dialog, and soft-delete/restore states.
4. Product list, calculated Current Price display, Add/Edit dialog, and soft-delete/restore states.
5. Price History dialog, current/future markers, empty state, and price mutation form.
6. Responsive card/sheet layouts and end-to-end keyboard/focus/error validation.

## Open assumptions for implementation

- Customer addresses and audit identities/timestamps were not supplied; mockups
  use `—` and neutral sample stamp values.
- Only P-003's current `$28.00` and product current values are source data. Other
  P-003 historical/future rows in the visual prototype are explicitly
  illustrative and must be replaced with actual approved sample history.
- User rights are examples for the mockup, not a role-wide entitlement.
- Restore uses the associated Delete right because no separate Restore right was
  provided. Confirm policy with the product owner.
- The UI displays only fields supplied by authorized backend responses; the
  backend owns active-row filtering and current-price calculation.
