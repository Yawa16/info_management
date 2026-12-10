# Sprint 4 - Sales Entry and Line Items Wireframes

**Ticket:** S4-UIX-01

**Wireframe:** [task-1-sales-wireframes.html](./task-1-sales-wireframes.html)
**Fidelity:** Low fidelity, grayscale

## 1. Scope and assumptions

Included:
- Admin and regular-user sales lists
- New/Edit Sale header form
- Sale Details with line items
- Add/Edit Line forms
- Empty, missing-price, and inactive-sale states
- About 900px tablet and 560px mobile layouts
- Role matrix, flows, keyboard behavior, and open questions

Assumptions:
- `docs/reference/professor-index.html` was not present locally, so seed SQL was used for realistic sample data.
- Customer pay terms are read from the customer; due-date logic is illustrative and must be confirmed.
- Admin means Superadmin or Admin unless separate capabilities are named.
- Unit prices come from product price history effective on the Sales Date.

## 2. Sales entry layout comparison

### A. Reference approach

Use a header modal first, save it, then open a large Sale Details modal and a second small Add/Edit Line modal.

**Pros**
- Matches the stated `salesModal`, `sdFormModal`, and `sdListModal` pattern.
- Separates header validation from line editing.
- Keeps line add/edit focus concise.

**Cons**
- Creation is a two-stage flow.
- A nested details and line modal structure adds navigation depth.
- Sales Date changes require visible recalculation follow-up.

### B. Full Sale page

Edit the header and line items together on one page with an inline add-line row.

**Pros**
- Fastest entry.
- All entry context remains visible.
- Supports Tab/Enter keyboard entry and live totals.

**Cons**
- More content and validation on one page.
- Narrow layouts need card/reflow patterns.
- Differs from the existing reference modal approach.

**Recommendation:** Use B for the primary new/Edit workflow and retain A for the existing details-and-line-modal behavior. This balances fast entry with reference consistency.

## 3. Sales list - admin view

Columns:
1. Trans No.
2. Sales Date
3. Customer
4. Employee / Salesperson
5. Total
6. Status
7. Stamp (admin only)
8. Actions: Details, Edit, Delete / Restore

Admin list includes:
- Active, Inactive, and All tabs with counts
- Search for transaction number or customer
- From/To Sales Date filters
- `+ New Sale`
- Details, Edit, and Delete actions for active rows
- Details and Restore actions for inactive rows

Sample:
- T-001 · 01 Oct 2026 · C-001 Acme Corporation · E-002 Robert Cruz · PHP 14,000.00 · Active
- T-002 · 05 Oct 2026 · C-002 Globex Industries · E-001 Maya Chen · PHP 25,000.00 · Active
- T-003 · 08 Oct 2026 · C-003 Initech LLC · E-002 Robert Cruz · PHP 18,000.00 · Active
- T-004 · 12 Oct 2026 · C-005 Stark Enterprises · E-001 Maya Chen · PHP 9,500.00 · Inactive

## 4. Sales list - regular user

### With Edit right
- Search and date filter remain available.
- Show `+ New Sale` if the Add right is granted.
- Show Details and Edit actions.
- Do not show status tabs, Status column, or Stamp column.
- Do not show inactive sales or Restore.

### Without Edit right
- Show only Details.
- Disable or omit `+ New Sale`.
- Keep customer, date, and total visible.
- Do not show status tabs, Status column, Stamp column, Delete, or Restore.

## 5. New / Edit Sale header

Fields:
- Transaction No.: system-generated or read-only in Edit
- Sales Date: required
- Customer: required, searchable, code + name
- Employee / Salesperson: required
- Customer Pay Terms: read-only from customer
- Suggested Due Date: read-only assumption

New Sale:
- Transaction No. may be generated.
- Primary action: **Save Header & Open Details**.
- Secondary: Cancel.

Edit Sale:
- Preserve existing header values.
- Saving the header refreshes detail view.
- Header changes do not silently alter existing line prices.

### Pay terms assumption

Customer terms:
- Net 30
- COD
- Prepaid
- Net 15

Suggested due date:
- Net 30: Sales Date + 30 calendar days
- Net 15: Sales Date + 15 calendar days
- COD / Prepaid: Sales Date or payment-dependent language

The exact due-date business rule is an assumption until confirmed.

## 6. Sale Details

Header summary:
- Transaction No.
- Sales Date
- Customer
- Employee / Salesperson
- Pay terms and suggested due date

Line-item table:
| Product | Description | Unit | Qty | Unit Price | Amount | Actions |
|---|---|---|---:|---:|---:|---|
| P-001 | Industrial Widget A | pcs | 10 | PHP 1,000.00 | PHP 10,000.00 | Edit, Remove |
| P-002 | Steel Bracket Heavy | pcs | 2 | PHP 2,000.00 | PHP 4,000.00 | Edit, Remove |

Running Total: `PHP 14,000.00`.

Footer actions:
- Close
- Save Sale

## 7. Add / Edit Line

### Add Line
- Searchable Product dropdown
- Quantity stepper
- Unit Price and Line Amount
- Add Line / Cancel

### Edit Line
- Product may remain read-only after creation.
- Quantity stepper
- Updated Unit Price and Line Amount
- Save Line / Cancel

Rules:
- Quantity is a whole number and at least 1.
- Amounts use exactly 2 decimals and thousands separators.
- Amount columns are right-aligned.
- Unit Price is resolved as of the Sales Date.
- Duplicate P-001/P-002 selection shows a warning that recommends editing the existing line.

## 8. Empty and missing-price states

### No line items
- Show: **No line items**
- Explain that adding a valid product and quantity will calculate the total.
- Show `+ Add Line`.
- Running total is `PHP 0.00`.

### Product has no effective price
- Show: **Price unavailable**
- State the product code and Sales Date.
- Preserve Product and Quantity.
- Unit Price and Line Amount show `Not available` / `—`.
- Do not save the invalid line.

### Inactive sale
- Use quiet deleted-row treatment and an **Inactive** label.
- Show Details and Restore for authorized users.
- Confirmation: “Restore T-004 and make it available in the Active tab?”

## 9. Live calculation

Example:
1. Choose `P-001 Industrial Widget A`.
2. Quantity: `10`.
3. Unit Price: `PHP 1,000.00` as of `01 Oct 2026`.
4. Line Amount: `PHP 10,000.00`.
5. Sale Total: sum of all active lines.

If Sales Date changes after lines exist:
- Keep existing lines.
- Show: “Prices may change because the Sales Date changed.”
- Re-resolve unit prices using the new date.
- Recalculate all line amounts and the sale total.
- Require visible review and Save; do not silently alter the audit meaning of an existing sale.

## 10. Dropdown behavior

- Customer: searchable; show code plus name, for example `C-001 Acme Corporation`.
- Product: searchable; show code plus name, for example `P-001 Industrial Widget A`.
- New-sale dropdowns include only Active records.
- If the needed Customer is inactive:
  - Block selection for a new sale.
  - Show the inactive record and explain: “This customer is inactive and cannot be used for a new sale.”
- If the needed Product is inactive:
  - Block selection for a new sale.
  - Show the inactive record and explain: “This product is inactive and cannot be used for a new sale.”
- In Edit, preserve and visibly warn for an existing inactive record rather than silently replacing it.

## 11. Responsive layouts

### About 900px tablet
- Keep the sales list usable as a condensed table.
- Move Employee, Status, and Stamp to detail or secondary regions.
- Sale Details uses full width and a condensed line table.

### About 560px mobile
- Convert sales list rows into cards.
- Show Trans No., status, date, customer, total, and actions per card.
- Convert Sale Details lines into stacked line cards.
- Stack modal footer actions only when needed.
- Use 16px gutters and at least 40px controls.
- Avoid nested horizontal scrolling.

## 12. Role visibility matrix

| Capability/content | Superadmin | Admin | User with rights | User without rights |
|---|---|---|---|---|
| View sales list | Yes | Yes | Yes | Yes |
| Search/date filter | Yes | Yes | Yes | Yes |
| Active/Inactive/All tabs | Yes | Yes | No | No |
| New Sale | If right granted | If right granted | If right granted | No |
| Edit Sale/line | If right granted | If right granted | If right granted | No |
| Delete/Restore | If right granted | If right granted | If right granted | No |
| Status and Stamp | If view right | If view right | No by default | No |
| Inactive sale audit | If view right | If view right | No by default | No |

## 13. User flows

### Create a sale
Sales list → New Sale header → Save header → Sale Details → Add lines.

### Add lines
Sale Details → Add Line → Search/select product → Enter quantity → Review live Unit Price and Amount → Add Line.

### Correct a line
Sale Details → Edit line → Change quantity or product context → Recalculate line and total → Save Line.

### Delete a sale
Sale Details or row action → Confirm Delete → Sale becomes Inactive → visible in Inactive tab to authorized roles.

### Restore
Inactive tab → Restore action → Confirm → Sale becomes Active.

## 14. Keyboard flow

1. Tab through Customer, Employee/Salesperson, and Sales Date.
2. In Add Line, Tab from Product to Quantity.
3. Press Enter in Quantity to add the line when valid.
4. After successful add, return focus to Product for the next line.
5. Tab through line Edit and Remove actions in table order.

## 15. Accessibility

- Give every field a persistent label.
- Associate inline errors and move focus to the first invalid field.
- Trap focus in dialogs, support Escape, and return focus to the trigger.
- Announce live totals and validation outcomes in a polite status region.
- Use visible Active/Inactive text and explicit actions.
- Keep at least 40px controls and 12px supporting text.
- Preserve 4.5:1 text contrast and visible keyboard focus.

## 16. Open questions

1. Should Restore share Delete permission or use a separate right?
2. May regular Users create sales assigned to themselves or choose any salesperson?
3. Should duplicate products be blocked or allowed as separate line records?
4. Reprice automatically after a Sales Date change or require confirmation?
5. Are due dates calendar or business days; how are Net 45 terms handled?
6. May a sale with no lines be saved as draft, or must it contain at least one valid line?
7. What exact stamp/status rights apply to each User role?

## 17. Summary

Created the requested low-fidelity grayscale sales wireframes in HTML and Markdown. The deliverables cover the admin and user sales lists, header form, details and line modals, live calculations, inactive state, responsive layouts, role visibility, flows, keyboard behavior, and open questions.

The key recommendation is to use a full Sale page for fast primary entry and preserve the reference-style header/details/line modal pattern for existing sale review and correction. All price, due-date, duplicate, and inactive-record decisions that need product-owner confirmation are explicitly identified as assumptions or open questions.
