# Sprint 4 - Reports and Audit Viewer Specification

**Ticket:** S4-UIX-03

**Wireframes:** [task-3-reports-audit-designs.html](./task-3-reports-audit-designs.html)

**Fidelity:** Low to mid fidelity, grayscale

> **Source note:** `docs/reference/professor-index.html` was not present locally. Report facts come from the prompt. Audit detail, before/after values, role access, and export behavior are design proposals.

## Assumptions to confirm

### Report assumptions
1. The seven report tabs are individually permission-controlled.
2. From/To apply to sales-based reports.
3. Top N applies to Top Customers, Top Products, and Top Sales, is 1-100, and defaults to 10.
4. Save as PDF initially opens the browser print dialog and does not create a direct file download.
5. Report totals and rank data use approved business definitions in the open questions below.

### Audit assumptions
1. Audit viewer access is read-only and visible only to Admin/Superadmin.
2. Audit events are sorted newest first.
3. The reference stamp text is the only stored history unless event capture is added.
4. Before/after values require a new audit/event field structure.
5. CSV and Print export are optional, low-priority proposals.
6. Pagination or Load more is acceptable for long histories.

## 1. Report shell

Use the existing Hope ERP page toolbar, tabs, filter bar, tables, buttons, badges, and modal conventions.

The report title includes a purpose line that answers one question.

Desktop:
- Seven tabs may wrap if they do not fit.
- Keep the filter bar and action buttons in one consistent region.

Tablet:
- Use a horizontally scrollable tab strip.
- Retain visible labels and keyboard scrolling.

Mobile:
- Prefer a labelled report selector/dropdown.
- Stack date/Top N filters and actions.
- Never hide an approved report behind an unlabeled menu.

## 2. The seven reports

### Top Customers
- Purpose: identify customers with the highest sales in the selected dates.
- Filters: From, To.
- Sort: Sales Total descending.
- Columns: Rank, Customer, Sales Total, Sale Count.
- Tie handling: customer code ascending.
- Totals: grand sales total and sale count.

### Product Master List
- Purpose: review the product catalog.
- Filters: none or status if later approved.
- Sort: product code ascending.
- Columns: Product Code, Description, Unit, Status, Stamp.
- Meaning: snapshot of the retained product master data.

### Top Products
- Purpose: identify products with the highest sales in the selected dates.
- Filters: From, To, Top N.
- Sort: Sales Amount descending.
- Columns: Rank, Product, Description, Quantity, Sales Amount.
- Tie handling: product code ascending.

### Active Employees
- Purpose: review the active employee roster.
- Filters: as of report date if approved.
- Sort: employee number ascending or name ascending.
- Columns: Employee No., Name, Department, Job, Hire Date, Status.

### All Employees
- Purpose: review the complete employee roster authorized for the viewer.
- Filters: none or status.
- Sort: employee number ascending.
- Columns: Employee No., Name, Department, Job, Status, Stamp.

### Employee Job History
- Purpose: review assignment and effective-date history.
- Filters: employee optional and date range if approved.
- Sort: Employee No. ascending, Effective Date descending.
- Columns: Employee, Effective Date, End Date, Department, Job, Salary, Status.
- Recommended print orientation: landscape.

### Top Sales
- Purpose: identify the highest-value sales transactions.
- Filters: From, To, Top N.
- Sort: Sales Total descending.
- Columns: Rank, Transaction, Sales Date, Customer, Total.
- Tie handling: transaction number ascending.

## 3. Filters and sorting

Date format:
- Dates: `DD MMM YYYY`
- Stamps: `DD MMM YYYY, H:MM AM/PM`
- Time zone: viewer locale/time zone, unless the system records a separate timezone.

Number format:
- Currency: `PHP 1,234.56`
- Exactly two decimals
- Thousands separators
- Quantities: whole numbers
- Numeric columns right-aligned

Top N:
- Integer 1-100
- Default 10
- Invalid values show an inline error and prevent Run

Tie handling:
- Top report ranks sort by the primary amount descending.
- A stable secondary key is used:
  - Top Customers: customer code ascending
  - Top Products: product code ascending
  - Top Sales: transaction number ascending
- Tie handling must be confirmed rather than implemented as an undisclosed tie rule.

## 4. Report states

### No data
Title: `No records match the selected filters`

Give a clear filter/reset next action.

### Invalid date range
When From is after To:
- mark both fields invalid
- show `From date must be on or before To date`
- move focus to From
- disable Run

### Loading
- keep the shell, tabs, and filters stable
- show stable skeleton rows
- announce `Loading report`
- prevent duplicate Run actions

### Very long report
- use bounded screen pagination
- print the complete authorized result
- preserve reading and print order
- do not load every row into the mobile DOM if pagination is used

## 5. Print specification

Print format:
- Page: A4
- Top and bottom margins: consistent with the browser print setup
- Sidebar and app controls: hidden
- Tab strip/filter controls: hidden
- Buttons: hidden
- Page: portrait or landscape as listed below

Header block:
- `Hope, Inc.`
- Report title
- Filters used
- Top N, if applicable
- Date generated
- Generated by

Footer:
- `Page X of Y`
- Optional confidentiality label

Table:
- repeated table header on each page
- avoid row splits
- no color-only status
- black/dark text on white
- caption and meaning retained in the data contract

Recommended orientations:
| Report | Orientation |
|---|---|
| Top Customers | Portrait |
| Product Master List | Portrait |
| Top Products | Portrait |
| Active Employees | Landscape |
| All Employees | Landscape |
| Employee Job History | Landscape |
| Top Sales | Portrait |

## 6. Save as PDF flow

1. Validate filters.
2. Use the browser print flow.
3. Show inline helper:
   - `In the print window, choose Save as PDF as the destination.`
4. Suggested file name:
   - `Hope_TopCustomers_2026-12-07.pdf`
   - `Hope_EmployeeJobHistory_2026-12-07.pdf`
5. Do not claim a file was downloaded.
6. Real PDF download is a developer option and open question.

## 7. Report permissions

The report user sees only tabs for which they have permission:
- Top Customers
- Product Master List
- Top Products
- Active Employees
- All Employees
- Employee Job History
- Top Sales

No-access state:
- no report tabs
- show `No report access`
- explain that an administrator must grant a report right

Role-specific data such as employee salary, stamp, or inactive records may require independent rights.

## 8. Audit log list

Columns:
- Date and Time
- User
- Action
- Module
- Record ID
- Short summary

Modules:
- Customers
- Products
- Price History
- Employees
- Jobs
- Departments
- Job History
- Sales
- Sale Lines
- Payments

Actions use icon plus text:
- `+ CREATED`
- `✎ EDITED`
- `- DELETED`
- `↶ RESTORED`

Default sorting: newest Date and Time first.

## 9. Audit filters

- Date range
- User
- Action type
- Module
- Search by Record ID

Active filters:
- removable chips
- Clear all link
- update list immediately or on Apply according to implementation preference

## 10. Audit detail

Event detail shows:
- Who
- When
- Module
- Record ID
- Action
- Short summary

Before/after fields are not available in the reference stamp format.

Assumed implementation:
- server stores a structured audit event
- event detail is read-only
- field names and before/after values are shown in a two-column comparison
- if values were not captured, show `Before/after not available` instead of inventing data

No edit or delete controls are shown for audit entries.

## 11. Record-level History shortcut

Use a `History` link/button on records such as customer rows.

Opening it:
1. navigates to Audit Log
2. applies the Record ID filter
3. shows the matching event list
4. keeps the chip removable so the user can widen the search

## 12. Audit access

Assumption:
- read-only Admin/Superadmin access only
- regular User access is No

Every user role can see no edit/delete action on audit entries.

No access state:
- `Audit Log unavailable`
- explain that the viewer is restricted

No results state:
- `No audit events match these filters`
- clear chips or clear all

## 13. Audit length and export

For long lists:
- paginate, or
- use Load more

Recommended default:
- 25 or 50 events per page
- total count or loaded count
- preserve filter state and keyboard position

Optional export:
- CSV
- Print
- Export applies only to the filtered result
- no new audit mutation

## 14. Role visibility matrix

| Capability | Superadmin | Admin | User |
|---|---|---|---|
| Run permitted reports | Yes | Yes | Only permitted tabs |
| Print/Save permitted report | Yes | Yes | Only permitted report |
| View audit list | Assumed if right granted | Assumed if right granted | Assumed No |
| Open audit detail | Assumed if right granted | Assumed if right granted | Assumed No |
| Edit/Delete audit event | No | No | No |
| Record History link | Assumed if audit right | Assumed if audit right | Hidden |

## 15. User flows

### Run a report
Reports → permitted tab → set filters → Run → refresh table → live-announced result count.

### Change filters
Edit From/To or Top N → validate → Run → replace results.

### Print or Save PDF
Run report → Print or Save as PDF → browser print dialog → choose printer/PDF destination.

### Investigate a record
Customer row → History → Record ID filter → Audit event list → event detail → before/after if captured.

## 16. Accessibility

- Report tabs use `tablist`, `tab`, `tabpanel`, and visible focus.
- Tables use `<table>`, `<caption>`, `<th>`, and appropriate header scope.
- Date and Top N filters have persistent visible labels.
- A report refresh uses a polite live region.
- Print uses high-contrast black text on white.
- Audit chips are real removable buttons with accessible names.
- Side-panel detail is keyboard operable and returns focus on close.
- Active filters are announced and removable.

## 17. New components

- **Report Tab Strip:** permission-filtered responsive tabs or dropdown.
- **Print Report Header:** report identity and filter metadata.
- **Audit Filter Chip:** removable filter with clear action.
- **Event Detail Panel:** read-only before/after event view.
- **History Link:** record shortcut that seeds Record ID filter.

## 18. Open questions

1. What exact permission names and combinations control each report tab?
2. For Top N ties, include all tied rows or stop exactly at N?
3. Which data source and totals define Top Customers, Top Products, and Top Sales?
4. Should reports include inactive records and stamps, and what role rights control them?
5. Is real PDF download required, or is browser print acceptable?
6. Can audit before/after values be newly captured? What retention period and storage size apply?
7. Is audit access Admin/Superadmin plus separate right, or inherited role visibility?
8. What export limit applies to CSV/Print?
9. Which timezone, amount currency, and due-date rules appear in report metadata?

## 19. Summary

Created:
- a responsive reports shell
- all seven report screens
- print layouts for all seven reports
- report state designs
- permission-limited and no-access views
- an audit log, filters, detail panel, record shortcut, and states
- role matrix, flows, accessibility rules, sorting/format rules, and open questions

Key confirmations needed:
1. Exact report permissions and ranking totals
2. Top N tie behavior
3. Real PDF versus browser print
4. Audit before/after capture and access rights
