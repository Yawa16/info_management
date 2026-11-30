# UI-UX-Task2 | S2-UIX-02 | Product and price history wireframes

Low-fidelity grayscale wireframes for review. Documentation only; no app code
or brand styling is specified.

> **Reference note:** `docs/reference/professor-index.html` was not present in
> the Task2 branch or repository when prepared. This draft follows the ticket
> facts and the existing Task1 wireframe style. Verify exact reference behavior
> and CSS breakpoints before implementation.

## Assumptions

| Topic | Decision |
|---|---|
| Product code | System assigns the Product Code on Add; it is read-only on Edit. Confirm with the developer/reference. |
| Product fields | Description and Unit are required. Example units: pcs, can, pair, meter, box, kg, liter. |
| **Current Price — ASSUMPTION** | Use the latest price entry whose status is Active and whose date is not in the future (effective date <= today). Inactive and future entries never determine today's current price. Confirm this rule before implementation. |
| Example "today" | 11/30/2026, for illustrating current versus scheduled price only. |
| Optional upcoming hint | If an Active future price exists, show `Next price from {date}` after today's price; the hint is optional and never replaces Current Price. |
| Price-history helpers | Optional: mark today's row with a `Current` badge; show its change from the previous price as an arrow plus signed amount and explanatory text. Never use color alone. |
| No price | Show `—` with accessible name `No price yet`; never imply `$0.00`. Offer `Set price` only when Add Price is allowed. |
| Rights | Hide unauthorized actions. User sees Active data only and no Status/Stamp. Role alone does not grant product or price rights. |
| Date and amount | Use a date-only value and a keyboard-operable date picker. Use a `$` prefix, exactly two decimals, and reject negative amounts. |
| Illustrative prices | P-003 dates and historical/future rows below are examples; only the current `$28.00` sample is treated as supplied. |

## Screen 1 — Admin / Superadmin Product list

```text
+----------------------+---------------------------------------------------------------------------------------+
| HOPE [1]             | Products [2] [Admin / Superadmin]                                                     |
| Dashboard            | Manage products and their prices.                                                     |
| Products             | [Active 4] [Inactive 1] [All 5] [3] [Search products...] [4] [+ Add Product] [5]      |
| Customers            |                                                                                       |
|                      | Prod Code | Description          | Unit | Current Price             | Status | Stamp | Actions |
|                      | P-001     | Industrial Widget A  | pcs  | $13.75                    | Active | ...   | Prices / Edit / Delete [8] |
|                      | P-002     | Steel Bracket Heavy  | pcs  | $48.50                    | Active | ...   | Prices / Edit / Delete |
|                      | P-003     | Lubricant Oil 5L     | can  | $28.00 [6]                | Active | ...   | Prices / Edit / Delete |
|                      |           |                      |      | Next price from 12/15/2026 [7]                                                     |
|                      | P-005     | Copper Wire 2.5mm    | meter| $2.35                     | Active | ...   | Prices / Edit / Delete |
+----------------------+---------------------------------------------------------------------------------------+
```

Default list filter is Active. Status tabs show full status totals. Admin and
Superadmin see Status and Stamp; inactive products appear only under Inactive
or All. Current-price values are right-aligned with consistent two decimals.

**Annotations**

1. Reuse the fixed sidebar and selected-navigation pattern from Task1.
2. Products heading and current role badge.
3. Admin/Superadmin-only Active / Inactive / All tabs.
4. Search products; search fields are listed under Table behavior.
5. Add Product appears only with `Add Product`.
6. Calculated Current Price is read-only; price amounts align right.
7. Optional secondary upcoming-price hint; it never replaces today's price.
8. Seven columns: Prod Code, Description, Unit, Current Price, Status, Stamp,
   Actions. Edit/Delete require their individual rights; Prices is available
   only to a product viewer.

## Screen 2 — Regular User Product list, permission variants

```text
USER WITH EDIT RIGHTS                         USER WITHOUT EDIT RIGHTS
Products [User 1]                             Products [User 1]
[Search products...] [2]                     [Search products...] [2]
Prod Code | Description | Unit | Current Price | Actions [3]
P-001     | Industrial Widget A | pcs | $13.75 | [Prices] [Edit] [4]
P-002     | Steel Bracket Heavy | pcs | $48.50 | [Prices] [Edit]
                                                Prod Code | Description | Unit | Current Price | Actions
                                                P-001 | Industrial Widget A | pcs | $13.75 | [Prices]  [—] [5]
```

Both variants show Active products only and omit tabs, Status, and Stamp. In
the no-edit variant, `Prices` remains if the user may view that product's
history; the `—` marks the unavailable Edit action. If no action is allowed,
show `—` in Actions. Add Product is independently controlled by `Add Product`.

**Annotations**

1. User role label; role does not itself grant Edit.
2. Search covers only visible, permitted Active products.
3. User columns omit Status and Stamp.
4. Edit appears only with `Edit Product`; Prices requires product-view access.
5. Hide unauthorized controls; show `—` in the unavailable action slot.

## Screen 3 — Add Product and Edit Product modals

```text
ADD PRODUCT                                      EDIT PRODUCT
+--------------------------------------+        +--------------------------------------+
| Add Product [1]              [Close]|        | Edit Product [1]             [Close]|
| Prod Code                            |        | Prod Code [2]                        |
| Assigned after save                  |        | P-003 (read-only)                    |
| Description * [3]                   |        | Description * [3]                    |
| [Enter product description_______]  |        | [Lubricant Oil 5L_______________]    |
| Unit *                               |        | Unit *                               |
| [Select a unit                   v] |        | [can                             v]  |
|                                      |        | Current Price $28.00 (read-only) [4] |
|               [Cancel] [Save]        |        | Set prices under Prices.             |
|                                      |        |               [Cancel] [Save] [5]    |
+--------------------------------------+        +--------------------------------------+
```

**Annotations**

1. Add/Edit title, close control, and unsaved-change guard.
2. Product Code is generated on Add and read-only on Edit.
3. Description and Unit are required; Status and Stamp are not form fields.
4. Current Price is read-only calculated context on Edit, never a price input.
5. Save/Cancel remain visible; successful Add/Edit refreshes the product list.

## Screen 4 — Price History modal (large)

```text
ADMIN / SUPERADMIN — ALL PRICES
+-------------------------------------------------------------------------------------------------+
| Price History — Lubricant Oil 5L (P-003) [1]                                           [Close] |
| [Active 3] [Inactive 1] [All 4*] [2]                             [+ Add Price] [3]            |
| Effective Date | Unit Price [4] | Status | Stamp                  | Actions                     |
| 12/15/2026     | $29.00         | Active | CREATED · user1 · ... | [Edit] [Delete]             |
|                |                | SCHEDULED — starts 12/15/2026 [5]                             |
| 10/01/2026     | $28.00         | Active | EDITED · user1 · ...  | [Edit] [Delete]             |
|                |                | CURRENT · ↑ +$1.00 from 08/01/2026 (optional) [6]           |
| 08/01/2026     | $27.00         | Active | CREATED · user2 · ... | [Edit] [Delete]             |
| 07/01/2026     | $26.00         | Inactive; shaded | DELETED · user1 · ... | [Restore] [7] |
| Current price today: $28.00                                                                   |
+-------------------------------------------------------------------------------------------------+

USER — ACTIVE PRICES ONLY
+---------------------------------------------------------------------------------------------+
| Price History — Lubricant Oil 5L (P-003) [1]                                   [Close]      |
| Current price today: $28.00                                                                 |
| Effective Date | Unit Price | Price state                                                  |
| 12/15/2026     | $29.00     | SCHEDULED — starts 12/15/2026                              |
| 10/01/2026     | $28.00     | CURRENT PRICE TODAY                                       |
| 08/01/2026     | $27.00     | Active                                                    |
+---------------------------------------------------------------------------------------------+
```

The dates other than today's `$28.00` example and the other historical/future
amounts are illustrative. History is sorted by Effective Date, newest first.
The user version has no status tabs, Status, Stamp, or Inactive rows. The
optional `Current` badge and price-change helper are suggestions, not required
visual tokens.

**Annotations**

1. Large dialog title identifies the product by Description and Prod Code.
2. Admin/Superadmin Active / Inactive / All tabs; User sees Active only.
3. Add Price appears only with `Add Price`.
4. Unit prices are right-aligned, tabular, and displayed with two decimals.
5. Future entry is identified as scheduled, not current.
6. Optional current badge and signed price-change text; use an arrow and words
   as well as any visual treatment.
7. Inactive price is labeled and shaded; Restore requires the matching right.

## Screen 5 — Add Price and Edit Price modals

```text
HISTORY REMAINS OPEN (DIMMED / INERT)      ADD PRICE (TOP LAYER)
+-------------------------------------+   +--------------------------------------+
| Price History — P-003        [Close]|   | Add Price [1]                [Close]|
| Current price today: $28.00         |   | Product: Lubricant Oil 5L (P-003) [2]|
| [+ Add Price]                       |   | Effective Date * [3]                 |
| ...                                 |   | [mm/dd/yyyy                    [date]]|
|                                     |   | Unit Price * [4]                     |
|                                     |   | [$ 0.00__________________________]   |
|                                     |   | [Cancel] [Save Price]               |
+-------------------------------------+   +--------------------------------------+

EDIT PRICE (same top layer)
+--------------------------------------+
| Edit Price [1]                [Close]|
| Product: Lubricant Oil 5L (P-003) [2]|
| Effective Date * [10/01/2026] [date] |
| Unit Price * [$ 28.00]               |
| [Cancel] [Save Price]                |
+--------------------------------------+
```

**Annotations**

1. Add/Edit Price is a child modal above the still-open Price History modal.
2. Product Code/identity stays visible and read-only.
3. Effective Date is date-only with a keyboard-operable date picker and
   `mm/dd/yyyy` guidance.
4. Unit Price has a `$` prefix, two-decimal format, and rejects negatives.
5. Duplicate-date and disallowed-future-date errors stay inline; preserve
   entered values.

### Modal stack and focus behavior

- Only the top Price form accepts input; keep Price History open behind it and
  inert/dimmed. Do not replace the history dialog.
- Cancel, Close, or Escape closes only the top form. If fields are dirty, ask
  before discarding. Return focus to the exact Add Price button or Edit action
  that opened it.
- Successful Save closes the child form, keeps Price History open, refreshes
  the rows and Current Price summary, announces `Price added.` or
  `Price updated.`, and focuses the new/updated row (or the history heading if
  the row moved to a different filter).
- Closing Price History is available only after its child form is closed.
  Return focus to the product's Prices action.
- If an operation is saving, prevent duplicate submissions and closing.

## Screen 6 — Product with no price yet

```text
PRODUCT LIST — ACTIVE ILLUSTRATIVE ROW
| P-006 | Shipping Carton | box | — No price yet [1] | [Prices] [Set price] [2] |

PRICE HISTORY — SHIPPING CARTON (P-006)
+---------------------------------------------------------------------+
| Price History — Shipping Carton (P-006) [3]                 [Close] |
|                                                                     |
|                              No price yet [4]                      |
| Add a price to show a current price for this product.              |
|                                                                     |
|                              [+ Add Price] [5]                     |
+---------------------------------------------------------------------+
```

P-006 is an illustrative active product for the no-price state; it is not
part of the supplied sample list. In the product list, `Set price` is shown
only when the viewer has `Add Price`. `Prices` opens history if the viewer may
view the product. If an existing sample product has no price, show the same
state without implying it is active or editable.

**Annotations**

1. Use `—` for alignment plus accessible text `No price yet`; not `$0.00`.
2. `Set price` is a permission-gated shortcut to Add Price.
3. Keep product identity in the history title.
4. Empty state states the exact condition and a next step.
5. Add Price is hidden when not authorized. A failed request is an error, not
   an empty state.

## Screen 7 — Tablet/mobile product list and Price History

Targets follow Task1's wireframe set: approximately **900px tablet** and
**560px mobile**. Exact professor CSS breakpoints were unavailable.

```text
TABLET — 900px (ADMIN; table may scroll horizontally)
+------------------------------------------------------+
| [Menu] Products [Admin]                  [+ Add]     |
| [Active 4] [Inactive 1] [All 5]                     |
| [Search products______________________________]      |
| Prod Code | Description | Unit | Current [1] | Status...|
| P-003     | Lubricant Oil 5L | can | $28.00 | ...   |
+------------------------------------------------------+

MOBILE — 560px (USER; product cards)
+-----------------------------------------------+
| [Menu] Products [User 3]                     |
| [Search products________________________]    |
| +-------------------------------------------+ |
| | P-003 · Lubricant Oil 5L [2]              | |
| | Unit: can                                 | |
| | Current Price: $28.00                     | |
| | Next price from 12/15/2026                | |
| | [Prices] [Edit]                           | |
| +-------------------------------------------+ |
+-----------------------------------------------+

MOBILE — PRICE HISTORY SHEET [4]
+-----------------------------------------------+
| [Close]                                       |
| Price History — Lubricant Oil 5L (P-003)      |
| Current price today: $28.00                   |
| [Add Price] [5]                               |
| 12/15/2026 · $29.00 — Scheduled              |
| 10/01/2026 · $28.00 — Current                |
+-----------------------------------------------+
```

**Annotations**

1. At tablet width, preserve a semantic product table and horizontally scroll
   rather than clipping Current Price or actions.
2. At mobile width, use labeled cards and keep prices/actions readable.
3. Admin controls and row metadata follow the same role/permission rules as
   desktop; User still sees Active products only.
4. Mobile Price History becomes a full-screen sheet with visible Close,
   current-price summary, and stacked labeled price rows.
5. Opening Add/Edit Price from the sheet uses the same stacked-modal and
   focus-return behavior as Screen 5.

## User flow

```text
[Products] -> [Add Product] -> [Save product] -> [Open Prices]
                                                   |
                                                   v
                                           [Add first price] -> [Save]
                                                   |
                                                   v
                       [Later: Add/Edit price] -> [Save] -> [View history]
```

Existing product path: `[Search products] -> [Prices] -> [View history]`.
Price changes are dated entries; editing product Description/Unit does not
edit Current Price.

## Field notes and validation

| Field | Guidance | Validation / error copy |
|---|---|---|
| Product Code | System-assigned on Add; read-only on Edit. | Not editable. |
| Description | Required; placeholder `Enter product description`. | `Enter a product description.` |
| Unit | Required select; placeholder `Select a unit`; options pcs, can, pair, meter, box, kg, liter. | `Select a unit.` |
| Effective Date | Required date-only input, `mm/dd/yyyy`, date-picker button. | `Enter an effective date.` / `Enter a valid date in mm/dd/yyyy format.` |
| Duplicate date | One Active price per product/date is assumed; exclude the edited row from its own duplicate check. | `A price already exists for this effective date.` |
| Future date | Allowed unless product policy forbids it. If forbidden, block and retain the form. | `Effective date cannot be in the future.` |
| Unit Price | Required; persistent `$` prefix; exactly two decimals; no negatives; numeric display right-aligned with tabular figures. | Empty: `Enter a unit price.` Negative: `Enter a price of $0.00 or more.` Invalid: `Enter a valid amount, such as 28.00.` Extra decimals: `Enter no more than 2 decimal places.` |
| Past date | Optional non-blocking warning because backdating can change today's Current Price. | `This date is in the past. Saving it may change today's current price.` |

Retain user input after validation/server errors. Duplicate checks must be
enforced by the server, not only the UI.

## Role visibility matrix

| Element / action | Superadmin | Admin | User |
|---|---|---|---|
| Active product list and Current Price | Yes | Yes | Yes, for visible products |
| Inactive product list / tabs / Status / Stamp | Yes | Yes | No |
| Add Product | `Add Product` right | `Add Product` right | `Add Product` right |
| Edit Product | `Edit Product` right | `Edit Product` right | `Edit Product` right |
| Delete / Restore Product | `Delete Product`; Restore mapping needs confirmation | Same | No inactive data; Delete only if right |
| Open Prices / history | Product-view access; no separate right specified | Same | Same assumption |
| Inactive prices / tabs / Status / Stamp / Restore | Yes, if authorized | Yes, if authorized | No |
| Add Price | `Add Price` right | `Add Price` right | `Add Price` right |
| Edit / Delete / Restore Price | Matching Edit/Delete Price right; Restore mapping needs confirmation | Same | Matching right; User never sees inactive prices |

Hide unauthorized controls and enforce permissions on the server. Confirm exact
backend permission keys; the labels above are design-facing rights.

## Table and price-history behavior

- Provisional product list sort: Prod Code ascending. Price History sort:
  Effective Date descending (newest first).
- Product list search covers Prod Code, Description, Unit, and Current Price;
  it does not search Stamp or Actions.
- Product Current Price is right-aligned, tabular, and consistently formatted
  to two decimal places. History Unit Price follows the same alignment.
- At about 900px, keep semantic tables with horizontal scrolling. At about
  560px, use labeled product cards and a stacked Price History sheet.
- Optional helpers: `Current` badge on today's effective row and signed
  change-from-previous text such as `↑ +$1.00 from 08/01/2026`. Pair icon,
  arrow, or color with visible explanatory text.

## Keyboard and accessibility

- Follow visible control order; skip actions hidden by role/permission.
- Product modal: focus Description; price modal: focus Effective Date.
- Price History is the parent dialog. While Add/Edit Price is open, trap focus
  in the child and make the parent inert. Closing the child returns focus to
  its opener; closing history returns focus to the product's Prices action.
- Escape closes the topmost dialog only, subject to unsaved-change and
  in-progress save guards.
- Use semantic table headers, visible text status labels, `aria-describedby`
  for field errors, and accessible names for the no-price state.
- Do not convey current/scheduled/inactive state by color alone. Announce
  updated price and row counts after a successful save.

## Open questions for developer / professor

1. Can `docs/reference/professor-index.html` be provided to verify Products,
   Product/Price modals, role visibility, and breakpoint behavior?
2. **Current Price assumption:** does it mean latest Active price with
   Effective Date <= today, excluding Inactive and future entries? Which
   timezone/date boundary determines "today"?
3. Are Product Codes system-generated? What are the exact units and max field
   lengths for Description and Unit?
4. Are future Effective Dates allowed? If so, should the UI show a scheduled
   hint; if not, should it reject or warn?
5. Are duplicate Effective Dates blocked per product, including dates on
   Inactive price rows? What should Restore do on a conflict?
6. Is `$0.00` a valid price? Are all prices USD, or should currency be
   localized?
7. What are the exact product/price permission keys, and does viewing Prices
   require a separate right?
8. Is Restore governed by the matching Delete right or a separate permission?
9. Should the optional Current badge/change-from-previous helper be included?
10. Is the optional `Next price from {date}` hint desired in the product list?
11. Confirm modal stacking behavior: child price form closes back to history;
    saving refreshes history without closing the parent.
12. Confirm provisional product sort and the Task1-matched 900px/560px
    responsive targets against the professor reference.
