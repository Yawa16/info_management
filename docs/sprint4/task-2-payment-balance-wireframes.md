# Sprint 4 - Payment and Balance Wireframes

**Ticket:** S4-UIX-02

**Wireframes:** [task-2-payment-balance-wireframes.html](./task-2-payment-balance-wireframes.html)

**Fidelity:** Low fidelity, grayscale

> **Important:** This document is a design proposal. Payment and balance rules were not present in the professor reference file. Every rule below is an assumption unless stated otherwise.

## Assumptions to confirm

### Calculation assumptions
1. Sale Total = sum of the sale's line-item amounts.
2. A customer can make one or more active payments for a sale.
3. Sale Balance = Sale Total minus the sum of active payment amounts.
4. Customer Balance = sum of that customer's sale balances.
5. Payment Date must not be before the Sale Date.
6. Due Date is derived from the customer's pay terms, but the exact due-date/calendar rule is not confirmed.

### Status assumptions
1. Derived sale statuses are: `Unpaid`, `Partially Paid`, `Paid`, and `Overdue`.
2. `Overdue` means the due date passed and a sale balance remains.
3. Payments use Active/Inactive statuses and Restore.
4. Overpayments are blocked in the primary proposal; a warning/confirmation or customer credit policy is not assumed.
5. Payment methods are proposed: Cash, Bank Transfer, Check, and Card.
6. Customer balance and aging are balance reporting views, not invoices, refunds, or taxes.

## 1. Status legend and balance-first summary

Status badges use text, a symbol, and a border/surface treatment:

- `○ Unpaid`
- `◐ Partially Paid`
- `✓ Paid`
- `! Overdue`
- `− Inactive`

Summary cards show:
- **Total Sales** = sum of sale totals
- **Total Paid** = sum of active payment amounts
- **Balance** = Total Sales minus Total Paid
- **Overdue Amount** = sum of balances with passed due dates

## 2. Payments list

### Admin view

Columns:
1. Payment No.
2. Payment Date
3. Sale / Transaction No.
4. Customer
5. Amount
6. Method
7. Reference No.
8. Status
9. Stamp
10. Actions

List features:
- Active, Inactive, and All tabs with counts
- Search by payment number, sale, or customer
- Payment Date range
- `+ Record Payment`
- Details, Edit, Inactivate / Restore actions according to rights
- Status and Stamp visible for authorized Admin/Superadmin users

Sample payments:
- PY-001 · 03 Oct 2026 · T-001 · C-001 Acme Corporation · PHP 5,000.00 · Bank Transfer
- PY-002 · 12 Oct 2026 · T-001 · C-001 Acme Corporation · PHP 9,000.00 · Check
- PY-003 · 15 Oct 2026 · T-003 · C-003 Initech LLC · PHP 2,000.00 · Cash · Inactive

### Regular user view

With Edit rights:
- Show Details and Edit.
- Show Record Payment when Add right is granted.
- Hide Status/Stamp tabs and inactive audit context unless separately permitted.

View-only:
- Show Details only.
- Disable or omit Record Payment.
- Hide Status, Stamp, Delete/Inactivate, and Restore.

## 3. Record / Edit Payment

Choose the Sale first. The form then shows:
- Sale Total
- Paid so Far
- Remaining Balance
- Live Balance after this payment

Fields:
- Payment No., system-generated or read-only
- Payment Date
- Sale / Transaction No.
- Customer, derived from the sale
- Amount
- Method: Cash, Bank Transfer, Check, Card
- Reference No. optional
- Notes optional

Form protection:
- Default Amount to the remaining balance.
- Recalculate balance after payment as the user types.
- Block Save for overpayment.
- Do not allow a Payment Date before the Sale Date.
- Keep submitted values visible on validation error.
- Confirm before marking a payment inactive.

Example:
- T-001 Sale Total: PHP 14,000.00
- Paid So Far: PHP 14,000.00
- Remaining Balance: PHP 0.00
- Enter PHP 1,000.00
- Balance after Payment: PHP -1,000.00
- State: overpayment; Save disabled

## 4. Sale Details extended with Payments

Header summary:
- Sale Total
- Total Paid
- Balance Due
- Derived Sale Status

Payments table:
| Payment | Date | Method | Reference | Amount | Status | Actions |
|---|---|---|---|---|---:|---|
| PY-001 | 03 Oct 2026 | Bank Transfer | BT-1001 | PHP 5,000.00 | Active | Edit, Inactivate |
| PY-002 | 12 Oct 2026 | Check | CHK-220 | PHP 9,000.00 | Active | Edit, Inactivate |

For T-001:
- Sale Total: PHP 14,000.00
- Total Paid: PHP 14,000.00
- Balance Due: PHP 0.00
- Status: Paid

## 5. Customer balance statement

The customer header shows the customer code/name and a statement date.

Summary cards:
- Total Sales
- Total Paid
- Balance
- Overdue Amount

Statement table:
| Sale | Sale Date | Total | Paid | Balance | Due Date | Status |
|---|---|---:|---:|---:|---|---|
| T-001 | 01 Oct 2026 | PHP 14,000.00 | PHP 14,000.00 | PHP 0.00 | 31 Oct 2026 | Paid |
| T-005 | 05 Oct 2026 | PHP 25,000.00 | PHP 1,500.00 | PHP 23,500.00 | 04 Nov 2026 | Overdue |

Grand Total Balance: PHP 23,500.00.

## 6. Balances overview

Table:
- Customer
- Total Sales
- Total Paid
- Balance
- Overdue Amount
- Highest status
- View statement action

Default sort: highest balance first, as an assumption. Provide an Overdue-only filter.

Illustrative order:
1. C-001 Acme Corporation - PHP 23,500.00
2. C-002 Globex Industries - PHP 20,000.00
3. C-003 Initech LLC - PHP 0.00

## 7. Edge cases

### Overpayment attempt
- Show inline and persistent error.
- Display “Balance after this payment” as negative.
- Disable Save in the primary proposal.
- Do not imply credit/refund support.

### Payment on an inactive sale
- Block the payment.
- Explain that the sale is inactive.
- Offer Restore to an authorized Admin or instruct the user to choose an Active sale.

### Fully paid sale
- Show `Paid`.
- Set remaining balance to zero.
- Disable Record Payment unless confirmed overpayment policy permits it.

### Payment marked inactive
- Recalculate the sale balance using only Active payments.
- Confirmation copy names the payment and shows the balance impact.
- Use the Sprint 2 confirmation pattern: named target, consequence, Cancel, explicit action.
- Restore reverses the inactive state and recalculates again.

### Customer with no sales
- Show a clear empty state.
- Total Sales, Paid, and Balance are zero.
- No payment can be recorded.

### Payment date before sale date
- Show an inline error.
- Prohibit Save.
- Mark this rule as an assumption pending confirmation.

## 8. Mobile and tablet

### Record Payment
- 900px: two-column header fields and condensed balance cards.
- 560px: single-column fields, stacked footer actions, and visible live balance preview.
- Preserve Sale, Payment Date, Amount, and balance preview.

### Customer balance
- 900px: balance cards plus a condensed statement table.
- 560px: cards for each sale with Total, Paid, Balance, Due Date, and Status.
- Preserve the grand balance near the top.

## 9. Role visibility matrix

| Capability | Superadmin | Admin | User with rights | User without rights |
|---|---|---|---|---|
| View payments | Yes | Yes | Yes | Yes |
| Record payment | If right granted | If right granted | If right granted | No |
| Edit payment | If right granted | If right granted | If right granted | No |
| Inactivate / Restore | If right granted | If right granted | If right granted by policy | No |
| Status / Stamp | If view right | If view right | No by default | No |
| Customer balance / overdue | If view right | If view right | If view right | No by default |

Role and capability mapping are assumptions until implementation rights are confirmed.

## 10. Flows

- **Record a payment:** Payments → Choose sale → Review balance → Enter date/amount/method → Save.
- **Correct a payment:** Payment row → Edit → Correct fields → Recalculate balance.
- **View customer balance:** Balances overview → Customer statement → Sale details.
- **Find overdue accounts:** Balances overview → Overdue only → Review sorted statements.

## 11. Optional aging view

A low-priority optional proposal:

| Bucket | Meaning |
|---|---|
| Current | Not yet due |
| 1-30 | 1-30 days overdue |
| 31-60 | 31-60 days overdue |
| 61+ | More than 60 days overdue |

Do not implement before the professor confirms aging rules and due dates.

## 12. Accessibility

- Use persistent field labels and associated inline errors.
- Move focus to the first invalid field.
- Keep payment dialogs keyboard-contained and return focus to the trigger.
- Announce live balance updates in a polite status region.
- Use visible text and symbols for all status badges.
- Right-align numeric columns and use tabular numerals.
- Keep at least 40px controls and visible keyboard focus.
- On mobile, preserve key information and avoid nested horizontal scrolling.

## 13. Open questions

1. Is overpayment blocked, allowed with a customer credit, or handled by a future refund feature?
2. Should payments be corrected by Edit or only inactivated and re-recorded?
3. What exact due-date rule applies to Net 30, Net 15, COD, and Prepaid?
4. Are aging buckets based on Sales Date or Due Date?
5. Can regular Users record, edit, or inactivate payments?
6. Can inactive payments be edited or restored, and does restoration recalculate immediately?
7. Is customer balance sorted by descending balance and should overdue-only include only customers with overdue sales?
8. Should the customer statement support print/export now or later?

## Out of scope / ask the professor

- No invoices or invoice numbers.
- No taxes or tax reporting.
- No refunds or negative payment records.
- No customer credits or unapplied cash.
- No bank reconciliation or payment gateway.
- No print/export implementation in this task.

## 14. Summary

Created the Sprint 4 Task 2 low-fidelity grayscale payment and balance wireframes in HTML and Markdown.

Included are payment list/admin and user views, record/edit forms, Sale Details payments, customer statements, balance overview, edge cases, tablet/mobile variants, status legend, role matrix, flows, accessibility notes, assumptions, and open questions.

Top professor/developer decisions:
1. Define overpayment behavior.
2. Confirm due-date and overdue rules.
3. Confirm payment correction versus inactivate/re-record.
4. Confirm role rights and whether User roles can mutate payments.
