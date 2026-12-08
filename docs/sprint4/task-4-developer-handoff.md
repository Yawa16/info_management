# Sprint 4 — Task 4 Developer Handoff

**Ticket:** S4-UIX-04

**Prototype:** [task-4-hifi-mockups.html](./task-4-hifi-mockups.html)

**Scope:** Sales, payments, balances, reports, print layouts, and audit viewer

## 1. Assumptions and source conflicts

- `docs/reference/professor-index.html` was not available locally. The report and audit behavior comes from the Task 3 prompt/specification.
- `docs/sprint2/task-3-developer-handoff.md`, `docs/sprint2/task-4-states-spec.md`, and `docs/sprint3/task-4-developer-handoff.md` were not present at the checked location. Available Sprint 2/3-era CSS, handoff patterns, and user-management mockups were reused.
- The prompt requires primary `#1e40af`, accent `#0ea5e9`, success `#10b981`, danger `#ef4444`, warning `#f59e0b`, border `#e2e8f0`, and radius `12px`.
- The existing design system defines evergreen primary `#397e68`, warm cream canvas `#faf9f5`, border `#8d9188`, and radius 6/10/12px.
- **Conflict decision:** the Task 4 mockup follows the explicit Sprint 4 blue token set. The developer must confirm whether to adopt it globally or isolate it to Sprint 4. Do not silently merge it into existing modules.
- Payment, balance, due-date, overpayment, audit access, and before/after rules are ASSUMPTIONS until confirmed.

## 2. Screen-by-screen specification

### 2.1 Sales list

Desktop:
- Page title: `Sales`
- Toolbar: search, date range, Add button
- Status tabs: Active, Inactive, All
- Table columns: Trans No, Sales Date, Customer, Employee, Total, Status, Stamp, Actions
- Numeric columns: right-aligned, PHP 2 decimals
- User view: remove status tabs, Status, Stamp, inactive rows, and unauthorized actions

Tablet:
- Condense employee/audit columns into Details or horizontal scroll
- Keep Add and search controls visible

Mobile:
- Use one-card-per-sale layout
- Show transaction, date, customer, total, status, and visible actions

### 2.2 Sale entry / Sale Details

Use the full Sale page for primary entry:
- Header fields: Customer, Sales Date, Employee/Salesperson, Pay Terms
- Line editor: Product, Quantity, Unit Price, Amount
- Total summary at the bottom/right
- Save updates the sale and returns focus to the saved record or trigger

The separate Add/Edit Line behavior remains the reference review pattern:
- 520px modal on desktop
- full-screen sheet on mobile
- Enter in Quantity adds a valid line
- focus returns to Product after add

### 2.3 Payments list

Columns:
- Payment No, Payment Date, Sale, Customer, Amount, Method, Reference, Status, Stamp, Actions

Use existing status tabs:
- Active, Inactive, All

User view:
- hide status/stamp tabs and inactive rows unless a separate view right exists
- show Details, Edit, Inactivate/Restore only if the matching right exists

### 2.4 Record / Edit Payment

Choose sale first, then show:
- Sale Total
- Paid so Far
- Remaining Balance
- Live Balance after this payment

Payment fields:
- Payment No
- Payment Date
- Sale
- Customer, read-only/derived
- Amount
- Method
- Reference No
- Notes

Default amount:
- ASSUMPTION: remaining balance

Behavior:
- block or warn on overpayment until policy is confirmed
- Payment Date cannot precede Sales Date
- keep form values after validation error
- disable duplicate submission while saving

### 2.5 Sale Details payments

Show:
- Sale Total
- Total Paid
- Balance Due
- Derived Status
- Payments table
- `+ Record Payment`

Status:
- Unpaid
- Partially Paid
- Paid
- Overdue

All statuses use text plus icon.

### 2.6 Customer balance statement

Layout:
- customer heading and statement date
- four summary cards
- statement table
- grand balance

Columns:
- Sale
- Sales Date
- Total
- Paid
- Balance
- Due Date
- Status

Summary cards:
- Total Sales
- Total Paid
- Balance
- Overdue Amount

### 2.7 Balances overview

Columns:
- Customer
- Total Sales
- Total Paid
- Balance
- Overdue Amount
- Highest Status
- View Statement

ASSUMPTION:
- sorted highest balance descending
- overdue-only checkbox filters to customers with overdue balances

### 2.8 Reports

Shared shell:
- report title and purpose line
- permission-filtered tablist
- shared filter bar
- Print
- Save as PDF
- live refresh status

Desktop:
- wrap tabs or use an accessible horizontal tab strip

Tablet:
- horizontal tab strip

Mobile:
- replace tabs with labelled report selector

Representative full reports:
- Top Customers
- Top Products
- Employee Job History

Compact layouts:
- Product Master List
- Active Employees
- All Employees
- Top Sales

### 2.9 Print layouts

- Top Customers: portrait
- Employee Job History: landscape
- Shared header and footer

Browser print helper:
- `In the print window, choose Save as PDF as the destination.`

No real download is implied.

### 2.10 Audit viewer

Desktop:
- filter bar
- active filter chips
- audit table
- event detail side panel

Mobile:
- audit event cards
- detail opens full-screen or in place
- keep Date, User, Action, Module, Record, Summary visible

Audit detail:
- who
- when
- action
- module
- record
- summary
- before/after comparison if captured

ASSUMPTION:
- before/after field values are not available unless event capture is added

## 3. Calculation rules

### 3.1 Line amount

```text
lineAmount = quantity * effectiveUnitPrice
quantity = whole number >= 1
effectiveUnitPrice = product price effective on Sales Date
```

ASSUMPTION:
- use sale line amount as quantity × date-effective unit price

### 3.2 Sale total

```text
saleTotal = sum(activeLineAmounts)
```

### 3.3 Paid total

```text
paidTotal = sum(activePaymentAmounts)
```

Inactive payments are excluded.

### 3.4 Sale balance

```text
saleBalance = saleTotal - paidTotal
```

ASSUMPTION:
- do not return a negative balance; overpayment policy is unresolved

### 3.5 Customer balance

```text
customerBalance = sum(saleBalance for customer's active sales)
```

Inactive sales are excluded unless the professor confirms audit inclusion.

### 3.6 Derived status

```text
Unpaid       = balance > 0 and paidTotal == 0
Partially Paid = balance > 0 and paidTotal > 0
Paid         = balance == 0
Overdue      = dueDate passed and balance > 0
```

Status precedence:
1. Overdue
2. Paid
3. Partially Paid
4. Unpaid

ASSUMPTION:
- status precedence must be confirmed

### 3.7 Due date

ASSUMPTION:
- Net 30 = Sales Date + 30 calendar days
- Net 15 = Sales Date + 15 calendar days
- COD and Prepaid = Sales Date unless policy says otherwise

Payment Date:
- ASSUMPTION: cannot be before Sales Date

### 3.8 Balance after payment

```text
balanceAfterPayment = saleBalance - enteredAmount
```

Default entered amount:
- ASSUMPTION: remaining sale balance

## 4. Tokens

| Token | Value | Use |
|---|---:|---|
| Primary | `#1e40af` | primary actions, selected tab, focus |
| Accent | `#0ea5e9` | informational emphasis |
| Success | `#10b981` | paid/active success |
| Danger | `#ef4444` | error/inactive/destructive |
| Warning | `#f59e0b` | overdue/validation warning |
| Border | `#e2e8f0` | cards, inputs, dividers |
| Radius | `12px` | cards, dialogs, major surfaces |
| Page | `#f8fafc` | mockup canvas |
| Surface | `#ffffff` | cards, dialogs, tables |
| Text | `#172033` | primary text |
| Muted | `#475569` | supporting text |

Keep text/semantic contrast at least 4.5:1.

## 5. Spacing and elevation

- Base spacing: 4, 8, 12, 16, 24, 32, 48px
- Small card/field radius: 8px
- Major surface radius: 12px
- Card shadow: `0 2px 8px rgb(15 23 42 / 7%), 0 1px 2px rgb(15 23 42 / 5%)`
- Modal shadow: `0 18px 50px rgb(15 23 42 / 18%)`

## 6. Reuse map

Existing components reused unchanged:
- button
- text input
- select
- data table
- status tabs
- modal/dialog
- confirmation dialog
- toast
- loading skeleton
- role/status badges
- soft-deleted row styling

Components extended:
- status badge with payment and overdue variants
- data table with summary rows and balance columns
- tabs with permission-filtered report tabs

New components:
- balance summary card
- payment/sale status badge set
- report filter bar
- report print header/footer
- audit filter chips
- audit event detail panel
- History record-link

## 7. React + Tailwind names

Suggested files:

```text
app/(erp)/sales/page.tsx
components/sales/SalesTable.tsx
components/sales/SaleForm.tsx
components/sales/SaleDetails.tsx
components/sales/LineItemForm.tsx

components/payments/PaymentsTable.tsx
components/payments/RecordPaymentDialog.tsx
components/payments/PaymentStatusBadge.tsx

components/balances/BalanceSummaryCards.tsx
components/balances/CustomerStatement.tsx
components/balances/BalancesOverview.tsx

components/reports/ReportsPage.tsx
components/reports/ReportFilterBar.tsx
components/reports/ReportTable.tsx
components/reports/PrintReportHeader.tsx

components/audit/AuditLog.tsx
components/audit/AuditFilters.tsx
components/audit/AuditFilterChip.tsx
components/audit/AuditDetailPanel.tsx
components/audit/HistoryLink.tsx
```

Use existing Tailwind primitives unless the project already defines matching CSS utility classes.

## 8. Role and permission visibility

| Capability | Superadmin | Admin | User |
|---|---|---|---|
| View sales | Yes | Yes | Yes if module right |
| Create/Edit sales | If rights granted | If rights granted | If rights granted |
| Soft-delete/Restore sales | If rights granted | If rights granted | Assumed No |
| Record/Edit payments | If rights granted | If rights granted | If rights granted separately |
| Inactivate/Restore payments | If rights granted | If rights granted | Assumed No |
| View payment/audit stamps | If view right | If view right | No by default |
| View balances | If view right | If view right | If view right |
| Run report tabs | If tab right | If tab right | Only permitted tabs |
| View audit log | Assumed Admin/Superadmin right | Assumed Admin/Superadmin right | No |

Server-side authorization is mandatory.

## 9. Interaction notes

### Modals and panels
- move focus into title/first field
- trap Tab/Shift+Tab
- close Escape for non-destructive unsaved-safe dialogs
- guard unsaved changes
- keep footer sticky
- return focus to opener

### Mark inactive
- Cancel is initially focused
- name the payment
- show resulting balance
- prevent duplicate submission

### Filters and search
- validate date range before Run
- show active filter chips when applicable
- preserve values after errors
- debounce remote search

### Keyboard sale entry
- Tab through Customer → Salesperson → Sales Date
- Tab through Product → Quantity
- Enter in Quantity adds a valid line
- focus returns to Product

## 10. Print stylesheet

```css
@page { size: A4; margin: 12mm; }
@media print {
  .sidebar, .topbar, .filters, .tabs, .toolbar-actions,
  .button, .modal, nav { display: none !important; }
  body { background: white; color: black; }
  table { width: 100%; border-collapse: collapse; }
  thead { display: table-header-group; }
  tr { break-inside: avoid; page-break-inside: avoid; }
  .print-header { margin-bottom: 12px; }
  .print-footer { position: fixed; bottom: 0; }
}
```

Portrait:
- Top Customers
- Top Products
- Product Master List
- Top Sales

Landscape:
- Active Employees
- All Employees
- Employee Job History

Use:
- repeated table headers
- no sidebar/buttons/filter controls
- Page X of Y
- black text on white

## 11. Component state sheets

### Balance summary card
- Default: one label and value
- Loading: stable skeleton
- Emphasized: Balance card gets stronger border
- Error: amount unavailable with text explanation

### Status badge
- Default: icon plus text
- Hover/focus: only interactive badges change
- Disabled: no action
- Error: danger badge plus explanation

### Report filter bar
- Default: visible labels
- Focus: 3px blue ring
- Disabled: no Run
- Error: field border/message

### Audit filter chip
- Default: removable
- Hover: surface tint
- Focus: ring
- Disabled: not applicable

### Audit detail panel
- Default: event identity and summary
- Loading: stable skeleton
- Error: before/after unavailable explanation
- Read-only: no editing controls

## 12. Money and date format

| Item | Rule |
|---|---|
| Currency | PHP 14,000.00, exactly 2 decimals |
| Numeric alignment | Right-aligned for amounts and quantities |
| Date | DD MMM YYYY, for example 20 Oct 2026 |
| Timestamp | DD MMM YYYY, h:mm AM/PM |
| Quantity | Whole number, minimum 1 |
| Negative balance | Do not display without a confirmed credit/overpayment rule |

## 13. Accessibility checklist

- Visible label and accessible name for every field
- 3px visible focus ring
- 40px default control touch target
- 4.5:1 normal text contrast target
- status text plus icon, never color alone
- report tabs use `tablist/tab/tabpanel`
- tables use `<table>/<caption>/<th>`
- modal focus trap and opener focus return
- live announcements for report refresh and payment success
- print black text on white

Automated contrast and screen-reader testing have not been performed. The final engineering build must verify WCAG 2.1 AA.

## 14. Open questions and known gaps

1. Confirm global primary token versus isolated Sprint 4 blue token.
2. Confirm exact due-date, overdue, status precedence, and Net 30/15 rules.
3. Confirm overpayment behavior: block, credit, or refund.
4. Confirm whether editing or inactivate/re-record is authoritative for payment correction.
5. Confirm report ranking totals and Top N tie handling.
6. Confirm real PDF download vs browser print.
7. Confirm audit event storage and before/after capture.
8. Confirm audit access rights and export limits.
9. Confirm whether inactive sales and inactive payments participate in balances.
10. Confirm the missing Sprint 2/3 handoff files and reference CSS source.
