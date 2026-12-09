# Sprint 2 — Task 4 state behavior and microcopy

**Ticket:** S2-UIX-04

**Mockups:** [task-4-states-mockups.html](./task-4-states-mockups.html)

## Reference and visual baseline

The requested `docs/reference/professor-index.html` was not present in the
Task4 checkout. The mockups follow Task3's supplied blue tokens and shared
components. The tracked [Hope ERP design system](../hope-erp-design-system.md)
uses a different evergreen and warm-cream palette, so confirm the authoritative
design system before implementation; do not silently mix token sets.

| Token | Value |
|---|---|
| Primary / Primary Dark / Primary Light | `#1e40af` / `#1e3a8a` / `#3b82f6` |
| Accent / Success / Danger / Warning | `#0ea5e9` / `#10b981` / `#ef4444` / `#f59e0b` |
| Page / Surface | `#f8fafc` / `#ffffff` |
| Text / Muted / Border | `#0f172a` / `#64748b` / `#e2e8f0` |
| Sidebar / Radius | `#0f172a` / `12px` |

Use the Task3 component style: Inter with Arial/Helvetica fallback, 4/8/12/16/
24/32px spacing, rounded surfaces, visible focus, and text labels alongside
semantic color. The HTML has inline CSS and SVG only; it is static and needs
no network assets or libraries.

## 1. State inventory and behavior

| # | State | Show when | Required behavior |
|---:|---|---|---|
| 01 | First use / no records | A successful authorized list response contains zero records and no search/filter is narrowing it. | Show an icon, headline, helpful line, and the matching Add action for Customers, Products, or Price History. Hide Add if the actor lacks its permission and use State 04 instead. |
| 02 | No search results | A non-empty search returns no matches. | Preserve the selected status filter. `Clear search` clears only the query and returns to the authorized filtered rows. |
| 03 | Inactive filter empty | Admin/Superadmin selects Inactive and the successful response is empty. | Keep status tabs and full counts visible; offer a route back to Active. Never show this state to regular users. |
| 04 | No module/action permission | The user can reach the surrounding app but lacks view or a specific action right. | Explain which access is missing and how to ask an Admin. Do not fetch or expose data the user cannot view. Hide unauthorized controls rather than presenting enabled-looking actions. |
| 05 | Product has no price history | An accessible product is loaded successfully, but it has no price entries. | Show product identity and “No price history”; Add Price appears only with the matching permission. Distinguish no price from `$0.00`. |
| 06 | Inline validation | Client or authoritative server validation rejects submitted fields. | Put a visible error under each invalid field, associate it with `aria-describedby`, set `aria-invalid="true"`, and show a summary when there are multiple errors. Focus the first invalid field after submit; retain all values. |
| 07 | Save failed | Storage/network/server failure prevents a customer, product, or price save. | Keep the dialog open and retain its values. Explain the problem and offer Retry. Never show success or close the dialog as if saving worked. |
| 08 | Page failed to load | The list/history request fails. | Show a page-level message, Retry, and Back to Dashboard. Do not show an empty state or stale records as a success-shaped fallback. |
| 09 | Access denied | An authenticated user directly opens a route that returns 403. | Show a separate access-denied page, do not reveal restricted data, and provide Back to Dashboard. This differs from a permitted list with no records. |
| 10 | Mark as inactive confirmation | An authorized user starts a soft delete for a customer, product, or price entry. | Use `role="alertdialog"` and name the exact record. Explain that it moves to Inactive and an Admin is required to restore it later. Cancel is the left/safe default; only the confirm button uses the danger treatment. |
| 11 | Restore confirmation | An authorized Admin/Superadmin starts Restore on an inactive record. | Confirm the named record and explain that it will become Active. Use the normal primary style, not danger styling. |
| 12 | Success toast | A save, soft delete, restore, or authorized Undo completes successfully. | Announce in a polite live region. Keep visible 5–6 seconds (mockup uses 5.5s); pause the timer on hover or keyboard focus. Show Undo only for reversible soft-delete operations where the server authorizes it. |
| 13 | Loading / saving | A request is pending. | Use skeleton rows with `aria-busy="true"` and an announced loading label. Disable duplicate submission and show `Saving…` without losing the form. Do not flash an empty state before a successful response. |

### State 06: validation details

- Required Customer Name: `Enter a customer name.`
- Required Product Description: if validated by the form, use
  `Enter a product description.`
- Duplicate Customer No.: show
  `Customer No. C-001 is already in use. Try saving again; if it continues,
  ask an Admin.`
- Duplicate Product Code: show
  `Product Code P-003 is already in use. Try saving again; if it continues,
  ask an Admin.`
- Duplicate Effective Date:
  `A price already exists for this effective date. Choose a different date.`
- Invalid amount:
  `Enter a valid amount, such as 28.00.`
- Error summary:
  `There are 2 errors. Fix them before saving.`

Task3 treated Customer No. and Product Code as generated/read-only. If those
IDs are generated in the implementation, a duplicate is a server-side
collision, not a user-editable value: show the conflict by the identifier,
retain other fields, and allow retry/support. Do not make a generated code
editable without confirming that behavior.

### State 10–12: soft delete, restore, and Undo

The action changes status to Inactive; it does not erase the record. Use
consistent verbs: **Mark as inactive**, **Restore**, **Undo**. Avoid
“permanently delete” unless a truly permanent operation is later specified.

Undo is a short-lived compensating action for the most recent successful
soft delete. It should call an authorized, idempotent restore operation and
restore the same record to Active. It is not a permanent-delete rollback,
and must not appear on Add/Edit or Restore toasts. If authorization or the
server operation fails, keep the record Inactive and announce the failure.
Confirm whether an ordinary user with delete permission may use immediate
Undo when later Restore is Admin-only.

### Loading and retry rules

- A skeleton communicates “request pending”; do not announce each decorative
  skeleton bar to screen readers.
- Announce a single useful status such as `Loading customer records…`.
- A save retry reuses the entered values and must not create duplicates if the
  original request actually succeeded but its response was lost. Use an
  idempotency key or equivalent server-side duplicate protection.
- Keep the form and focus stable while retrying. Do not enable a second submit
  while the first request is pending.
- A failed retry remains an error state and gives an actionable message.

## 2. Microcopy guide

**Tone:** clear, calm, specific, and non-blaming. Avoid exclamation marks,
technical stack traces, and vague “Something went wrong” copy.

**Error formula:** what happened + what the user can do next. Examples:
`A price already exists for this effective date. Choose a different date.`
and `We couldn't save the customer. Your changes are still here. Check your
connection and try again.`

Use sentence case and name the affected record where a confirmation could
otherwise be ambiguous. Use “Inactive” for the soft-delete state. Toasts are
short; detailed recovery guidance belongs in the dialog or page error.

### Copy catalog

This table inventories the user-facing state headlines, supporting messages,
field errors, confirmation copy, action labels, loading announcements, and
toasts in the mockups. Entity-specific variants are grouped together where
the same component pattern is reused.

| State | Exact message or action text |
|---|---|
| 01 · First use | `No customers yet` · `Add your first customer to start managing customer records.` · `Add Customer` |
| 01 · First use | `No products yet` · `Add a product to start building your catalog.` · `Add Product` |
| 01 · First use | `No prices yet` · `Add the first price for this product to establish today's current price.` · `Add Price` |
| 02 · Search empty | `No customers match “C-999”` · `Check the search text or clear it to see active customer records.` · `Clear search` |
| 02 · Search empty | `No products match “P-999”` · `Check the code or clear the search to see active products.` · `Clear search` |
| 02 · Search empty | `No prices match “12/31/2026”` · `Try another date or clear the search to see active price history.` · `Clear search` |
| 03 · Inactive empty | `No inactive customers` · `No customers have been marked inactive.` · `View active customers` |
| 03 · Inactive empty | `No inactive products` · `No products have been marked inactive.` · `View active products` |
| 03 · Inactive empty | `No inactive prices` · `No price entries have been marked inactive.` · `View active prices` |
| 04 · Module permission | `Customers aren't available to your account.` · `Ask an Admin to grant customer-view access.` · `Ask an Admin for access` |
| 04 · Action permission | `Add Customer isn't available to your account.` · `Ask an Admin to grant customers.add access.` · `Ask an Admin for access` |
| 05 · No price history | `No price history for Shipping Carton` · `Add a price to establish today's current price. No price is not the same as $0.00.` · `Add Price` |
| 06 · Summary | `There are 2 errors. Fix them before saving.` |
| 06 · Inline prefix | `Error:` (shown before each inline field message) |
| 06 · Required | `Enter a customer name.` · `Enter a product description.` |
| 06 · Duplicate ID | `Customer No. C-001 is already in use.` · `Customer No. C-001 is already in use. Try saving again; if it continues, ask an Admin.` |
| 06 · Duplicate ID | `Product Code P-003 is already in use.` · `Product Code P-003 is already in use. Try saving again; if it continues, ask an Admin.` |
| 06 · Price validation | `A price already exists for this effective date.` · `A price already exists for this effective date. Choose a different date.` · `Enter a valid amount, such as 28.00.` |
| 06 · Form actions | `Cancel` · `Save Customer` · `Save Product` · `Save Price` |
| 07 · Save failed | `Your details are still here.` · `We couldn't save the customer.` · `Your changes are still here. Check your connection and try again.` · `Retry save` |
| 08 · Page failed | `Customers couldn't load.` · `The customer list hasn't loaded. Check your connection and try again.` · `Retry` · `Back to Dashboard` |
| 09 · Access denied | `Access denied` · `You don't have permission to view Price History. Ask an Admin to review your access.` · `Back to Dashboard` |
| 10 · Mark inactive | `Mark Acme Corporation (C-001) as inactive?` · `Mark Lubricant Oil 5L (P-003) as inactive?` · `Mark $28.00 price (10/01/2026) for Lubricant Oil 5L (P-003) as inactive?` |
| 10 · Mark inactive | `It will move to Inactive. You can restore it later; an Admin is required.` · `Cancel` · `Mark as inactive` |
| 11 · Restore | `Restore Umbrella Corp (C-004)?` · `The customer will return to Active and appear in lists for users with access.` · `Cancel` · `Restore customer` |
| 12 · Soft-delete toast | `Customer marked inactive` · `Product marked inactive` · `Price marked inactive` · `Undo` (accessible labels: `Undo marking Acme Corporation inactive`, `Undo marking Lubricant Oil 5L inactive`, `Undo marking the $28.00 price inactive`) |
| 12 · Restore toast | `Customer restored` · `Product restored` · `Price restored` |
| 12 · Save toast | `Customer saved` · `Product saved` · `Price saved` |
| 13 · Loading | `Loading customer records…` · `Saving a price entry…` · `Saving…` |

## 3. Accessibility rules

- Confirmation dialogs use `role="alertdialog"`, `aria-modal="true"`,
  `aria-labelledby`, and `aria-describedby`. Keep keyboard focus inside the
  active dialog.
- When a confirmation opens, put initial focus on **Cancel**. Escape cancels
  unless an operation is already saving. Return focus to the row action that
  opened the dialog.
- Toasts use a polite live region (`role="status"`, `aria-live="polite"`);
  validation and save errors use an assertive announcement (`role="alert"` or
  `aria-live="assertive"`).
- Link each inline error with `aria-describedby`, set `aria-invalid="true"`,
  and keep the error text visible. On submit, summarize multiple errors and
  focus the first invalid control.
- Status, validation, and confirmation meaning must never rely on color
  alone. Use visible words; icons are supplementary and decorative icons are
  hidden from assistive technology.
- Provide visible focus rings with sufficient contrast, semantic table
  headings, and at least 40px mobile hit targets. Toast Undo and Close actions
  must be keyboard reachable.
- Pause the toast timeout while a toast is hovered or one of its actions has
  keyboard focus. Provide a persistent accessible announcement; do not make
  timeout the only way to discover success.
- Honor reduced-motion preference for skeleton shimmer and transitions.

## 4. Destructive action rules

1. Use **Mark as inactive** consistently for customers, products, and price
   entries. The confirm question names the exact item and identifier.
2. The confirmation states that the item moves to Inactive and can later be
   restored by an Admin. Do not say it is permanently deleted.
3. Use a danger treatment only on the final **Mark as inactive** button within
   the confirmation. Keep Cancel left and visually safe; give Cancel initial
   focus.
4. Restore uses a normal primary confirm button and states that the record
   will return to Active.
5. After success, announce the exact record type and action. Offer Undo only
   while an authorized immediate restore is possible.

## 5. Components

### Reuse from Task3

Reuse the Task3 palette variables and patterns for `.btn`, `.btn-primary`,
`.btn-secondary`, `.btn-danger`, `.modal`/dialog header-body-footer,
`.filter-tabs`, `.search`, `.data-table`, and status/role labels. The actual
tracked app stylesheet does not yet contain a reusable ERP confirmation modal
or table component; these names refer to the mockup patterns, not existing
production components.

### New state components to add

- `EmptyState` — icon, heading, supporting line, optional permission-gated
  action.
- `ErrorSummary` and `InlineFieldError` — summary, linked error text, invalid
  field styling.
- `ConfirmSoftDeleteDialog` and `ConfirmRestoreDialog` — named target,
  accessible dialog semantics, safe default focus.
- `ToastRegion` / `ActionToast` — live region, pauseable timeout, optional
  Undo link.
- `TableSkeleton` / `SavingButton` — busy semantics and duplicate-submit
  prevention.
- `PageError` / `AccessDeniedPage` — distinct load failure and 403 states.

Keep confirmation copy, state transition, permission check, and server
operation aligned; the presentation layer is not authorization.

## 6. Open questions for the developer or professor

1. Can the professor reference HTML be provided? It was absent from the
   checkout used for these mockups.
2. Which palette is authoritative: Task3's supplied blue tokens or the
   tracked evergreen/cream design system?
3. Are Customer No. and Product Code user-entered or system-generated? How
   should a server-side generated-code collision be resolved?
4. Does `customers.delete` / its product and price equivalents authorize
   immediate Undo, even when later Restore is Admin-only?
5. Should Undo have a fixed 5–6 second limit, and should the toast remain
   dismissible independently of its timeout?
6. What should happen if the save succeeded on the server but the response
   timed out? Confirm the idempotency/retry contract.
7. Should Access denied provide a support contact, request-access route, or
   only Back to Dashboard?
8. Does Restore require a separate permission from Delete?
9. Should success toasts say “saved,” “added,” or “updated” based on the
   operation?
10. Confirm exact customer/product/price route names and whether all three
    contexts share the same empty, loading, and retry patterns.
