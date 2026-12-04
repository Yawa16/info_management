# Task 5 — Usability Review

## Review scope and confidence

- **Implementation reviewed:** the cumulative developer implementation at [`PR #131`](https://github.com/Yawa16/info_management/pull/131), head `7ef06dba51707c93554829b08d93858906e906c5` (`feature/s2-dev-08-price-consistency`). The Task5 branch itself is based on `main`, which does not contain these Customer/Product routes.
- **Design references:** [Task 1 customer wireframes](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task1/docs/sprint2/task-1-customer-wireframes.md), [Task 2 product/price wireframes](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task2/docs/sprint2/task-2-product-price-wireframes.md), [Task 3 mockups](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task3/docs/sprint2/task-3-hifi-mockups.html) and [handoff](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task3/docs/sprint2/task-3-developer-handoff.md), and [Task 4 state spec](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task4/docs/sprint2/task-4-states-spec.md). The professor reference file was not available in the checkout.
- **Test type:** code review, not a hands-on usability test. I started the PR implementation locally, but middleware returned HTTP 500 because this environment has no `NEXT_PUBLIC_SUPABASE_URL` or `NEXT_PUBLIC_SUPABASE_ANON_KEY`. No credentials were requested or used, and no database actions were attempted.
- Findings below are evidence-based from the PR-head source. Role walkthrough timing is an estimate from the available controls, not measured.

## Role walkthroughs (source-based)

### Superadmin and Admin

| Task | Source-based path and feel | Estimate |
|---|---|---:|
| Find a customer by name | Open Customers, type in the labelled search field, and wait for its 300 ms URL update. Customer search covers number, name, address, and pay terms; records sort by customer number. The component keeps a controlled input while replacing the URL, so source inspection does not confirm the hypothesized focus-loss bug. | 20–40 sec |
| Add, then edit a customer | Use **+ Add Customer**, enter the required name and optional address/terms, save, then use the row’s **Edit** button. Customer number is assigned automatically. Errors appear in the modal, but are not attached to individual fields. | 1–2 min |
| Mark inactive, then restore | Choose **Delete**, accept the browser confirmation, select the Inactive tab, and choose **Restore**. Restore happens immediately, without a confirmation step or success message. | About 1 min |
| Add a product and two prices | Add the product, then use **Add Price** twice with separate effective dates. The list calculates Current Price as the latest active, non-future entry. There is no visible price-history screen to inspect both entries or their status. | 2–3 min |
| Try an action the role should not have | Admin and Superadmin are treated as manager roles and receive all module actions; there is no relevant denied action to attempt in this path. | Not applicable |

### Regular User with limited permissions

The source gates module navigation by module rights, action buttons by action rights, and server actions by the same permission checks. A user without module access is redirected to No access; a user with view access but no mutation rights sees no Customer action column. Product rows retain an empty Actions cell in that case. Restore is manager-only. These controls were not exercised in a signed-in session.

For users with the relevant rights, the source provides the same search and form workflow as above, with buttons hidden when the matching permission is absent. A direct unauthorized server action returns a permission error. Actual behavior for a limited-permission account, including whether the message is exposed helpfully in the UI, remains untested.

## Findings

| ID | Screen | Role | What happens (evidence) | Heuristic or rule | Severity | Recommended fix | Effort |
|---|---|---|---|---|---|---|---|
| F-01 | Product list / Price History | All roles with Products access | The product page renders one calculated Current Price and Add/Edit/Delete Price buttons, but no View Price History action, history table, or history modal. Users cannot inspect prior entries or their inactive status. [Product page](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L76-L128) | Nielsen #6, recognition rather than recall; core task completion | **Critical** | Add the designed Price History entry point and large history view, including dates, statuses, admin filtering, and add/edit flows. | L |
| F-02 | Customer, Product, and Price deactivation | Admin/Superadmin and users with delete rights | Deactivation calls `window.confirm()`. Copy begins with “Delete”; Product mentions it becomes inactive, Customer says an Admin can restore it, and price confirmation does not explain the soft-delete result. This is not the designed named-item alert dialog with a safe Cancel default. [Customer confirmation](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/CustomerStatusButton.tsx#L18-L24), [Product confirmation](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductDeleteButton.tsx#L17-L26), [Price confirmation](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductPriceDeleteButton.tsx#L18-L25) | Nielsen #2, #3, #5; Task 4 soft-delete wording and confirmation behavior | **Major** | Replace native confirms with the shared accessible confirmation dialog. Say “Mark as inactive,” name the record, explain restoration, and focus Cancel by default. | M |
| F-03 | Customer/Product load failure | All module users | A caught load error renders a `role="alert"` paragraph, but offers no Retry control or Back to Dashboard link. Users must rely on browser refresh or navigation. [Customer page](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/customers/page.tsx#L48-L63), [Product page](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L35-L48) | Nielsen #9, help users recover from errors; Task 4 | **Major** | Add a retry action and a Dashboard link; preserve a clear, announced error message. | S |
| F-04 | Add/Edit Customer, Product, and Price | Users with the relevant add/edit rights | Form errors are rendered as one alert at the top of the form. Inputs do not receive `aria-invalid` or `aria-describedby`, and no field-specific error summary is provided. Duplicate/future price errors therefore do not identify the input to correct. [Customer form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/CustomerForm.tsx#L68-L84), [Product form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductForm.tsx#L62-L75), [Price form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductPriceForm.tsx#L58-L77) | Nielsen #9; WCAG error identification and association; Task 4 | **Major** | Attach validation to the relevant field, set `aria-invalid` and `aria-describedby`, retain entered values, and show a summary when multiple fields fail. | M |
| F-05 | Customer/Product empty results | All roles with module access | First-use, no-search-match, and empty Inactive-filter cases all end with the same one-line “No customers found” or “No products found.” There is no Clear search action or context-specific guidance. [Customer empty result](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/customers/page.tsx#L157-L162), [Product empty result](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L133-L138) | Nielsen #9 and #10; Task 4 empty-state guidance | **Minor** | Distinguish first use, no search match, and empty Inactive filter; show the matching Add or Clear search action. | S |
| F-06 | Save, deactivate, restore | All roles allowed to perform the action | Successful actions close the form or refresh the route, but no success toast or Undo feedback is shown. [Customer form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/CustomerForm.tsx#L24-L37), [Product delete](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductDeleteButton.tsx#L28-L38) | Nielsen #1, visibility of system status; Task 4 | **Minor** | Announce success in a pausable, time-limited `aria-live` toast; provide Undo only where reversal is supported and authorized. | M |
| F-07 | Customer/Product lists at 560px | All roles | At widths up to 700px, CSS hides table headers and creates labels from `td[data-label]`. The Customer and Product page cells do not set `data-label`, so the mobile card layout loses the field names. [Responsive table CSS](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/globals.css#L405-L423), [Customer markup](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/customers/page.tsx#L93-L156), [Product markup](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L78-L131) | Nielsen #2; responsive context and accessibility | **Minor** | Add meaningful labels to every cell or use explicit record cards that retain each field name. | S |
| F-08 | Shared shell at 560px | All roles | The mobile breakpoint changes the sidebar to 210px, while the shell starts with `menuOpen=true`. On a 560px viewport, that leaves only 350px for the page before content gutters. [Shell state](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProtectedAppShell.tsx#L15-L24), [mobile shell CSS](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/globals.css#L405-L411) | Nielsen #8; Task 3 mobile navigation design | **Minor** | Default to a collapsed or overlay navigation at mobile widths; verify the menu control remains easy to reach. | S |
| F-09 | Customer/Product table headings | All roles | The 10px table-heading color `#78827d` on white measures **3.97:1**, below the 4.5:1 normal-text target in Task 3. [Table styles](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/globals.css#L308-L314) | Accessibility contrast; Task 3 checklist | **Minor** | Darken the heading color or use a background that gives at least 4.5:1; rerun contrast checks. | S |
| F-10 | Customer/Product row actions on mobile | All roles with actions | Row buttons use 7px vertical padding (or 8px for edit/add) and have no 40px mobile minimum height. At the 12px table text size, these targets are below the Task 3 mobile target. [Action styles](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/customers/customers.css#L14-L18) | Accessibility and Task 3 hit-target requirement | **Minor** | Set a minimum 40px touch target at mobile widths, while allowing action groups to wrap. | S |
| F-11 | Product with no current price | Users with Product view; Add Price users | A product without a price displays only “—”. The row may have an **Add Price** button, but does not say “No price set” or label that action **Set price**. [Product price cell/actions](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L91-L124) | Nielsen #6; Task 2 no-price state | **Minor** | Replace the dash with “No price set” and provide a clear Set price action when permitted. | S |
| F-12 | Product search | All roles with Products access | Product search filters only `prod_code`, `description`, and `unit`; it cannot match the displayed Current Price, although Task 2 specifies price as a search field. [Product search columns](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/lib/products/list.ts#L44-L70) | Nielsen #2; Task 2 table behavior | **Minor** | Include Current Price in search or explicitly revise the design spec and placeholder so users know the search scope. | M |
| F-13 | Customer/Product restore | Admin/Superadmin | Restore executes immediately; neither the Customer status button nor Product restore button asks for confirmation. [Customer status action](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/CustomerStatusButton.tsx#L18-L45), [Product restore action](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductRestoreButton.tsx#L15-L39) | Nielsen #3 and #5; Task 4 restore confirmation | **Minor** | Add the lighter restore confirmation from Task 4, or get an explicit design decision to omit it. | S |
| F-14 | Product actions with no mutation rights | Regular User with view-only access | The Product table always renders the Actions heading and a blank cell when all action permissions are absent. Task 2’s no-rights variant calls for “—”; the Customer table omits the column when no action is available. [Product action column](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L78-L131), [Customer action column](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/customers/page.tsx#L93-L156) | Nielsen #4 and #6; role-variant design | **Minor** | Hide the column consistently or show an explicit “—” in the cell. | S |
| F-15 | Customer list | All roles; especially Admin/Superadmin | The Customer table includes a Current Prices column and inline customer-price actions that are not in Task 1’s customer-list design. This expands the manager table beyond its seven designed columns and mixes customer management with customer-product pricing. [Customer table](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/customers/page.tsx#L92-L156) | Nielsen #4 and #8; Task 1 scope/design match | **Minor** | Confirm this added workflow is intentional; if retained, move pricing into a clearly separated detail/history view or update the customer design. | M |
| F-16 | Product prices | All roles with Product access | Current prices are rendered in ordinary left-aligned cells, with no tabular-number styling. Price inputs show a bare number without a PHP prefix or helper text, while the list formats values as PHP. [Product price cell](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/%28protected%29/products/page.tsx#L90-L98), [Price form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductPriceForm.tsx#L58-L77) | Nielsen #4; Task 2 price alignment/input guidance | **Minor** | Right-align prices with tabular numerals and identify the currency in the input or its label/help text. | S |
| F-17 | Add/Edit Customer, Product, and Price | All roles with relevant rights | The dialogs use native `<dialog>` and `showModal()`, and the close button is labelled; however, no first-field autofocus is specified and the Close button precedes the fields in DOM order. The intended first-field focus was not verified in a browser. [Customer form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/CustomerForm.tsx#L42-L60), [Product form](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/components/ProductForm.tsx#L41-L59) | Keyboard accessibility; Task 3 focus order | **Minor** | Explicitly focus the first appropriate field on open; keep native modal focus containment/Escape behavior and return focus to the trigger. | S |
| F-18 | Shared styling | All roles | The app uses evergreen/cream tokens and Arial, while Task 3 mockups use the brief’s blue palette and Inter. The Task 3 handoff explicitly records this discrepancy and asks for confirmation, so this is a known unresolved design decision, not an unannounced regression. [Task 3 handoff](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task3/docs/sprint2/task-3-developer-handoff.md#L14-L20), [app base styles](https://github.com/Yawa16/info_management/blob/feature/s2-dev-08-price-consistency/app/globals.css#L1-L14) | Nielsen #4; design-system consistency | **Cosmetic** | Ask the professor/product owner which token source is canonical, then align the mockups or implementation deliberately. | S |

## Nielsen heuristic evaluation

| Heuristic | Review result |
|---|---|
| 1. Visibility of system status | Pending labels such as “Saving…” are present; success feedback is absent (**F-06**). |
| 2. Match between system and the real world | “Delete” is used for a restorable inactive state, and a missing price is shown as “—” (**F-02**, **F-11**). |
| 3. User control and freedom | Browser confirmation allows cancel, but restore is immediate and successful mutations have no Undo (**F-02**, **F-06**, **F-13**). |
| 4. Consistency and standards | Customer and Product action-column behavior differs; the palette/typeface differs from Task 3, as already flagged in its handoff (**F-14**, **F-18**). |
| 5. Error prevention | Deactivation has a confirm step, but not the designed soft-delete dialog; restore has no confirm (**F-02**, **F-13**). |
| 6. Recognition rather than recall | Price History is not accessible and “—” does not explain an unset price (**F-01**, **F-11**). |
| 7. Flexibility and efficiency of use | Search is URL-backed and debounced, and lists paginate; no additional confirmed issue from source review. |
| 8. Aesthetic and minimalist design | Customer pricing controls are embedded in the customer list, adding density beyond the Task 1 design (**F-15**). |
| 9. Help users recognize, diagnose, and recover from errors | Errors are announced, but not linked to fields; page-load failures have no retry path (**F-03**, **F-04**). |
| 10. Help and documentation | Generic empty messages do not explain how to clear a search or what an empty Inactive filter means (**F-05**). |

## Accessibility and responsive checks

- **Labels and names:** Customer/Product/Price form controls are wrapped in `<label>` elements. Search fields have visible labels. The modal close button has an accessible name; status is communicated with text as well as color.
- **Dialog behavior:** Forms use native `<dialog>` with `showModal()`, `aria-labelledby`, and an Escape cancel handler (dismissal is prevented while saving). Native focus containment/return behavior was not manually verified. First-field focus is not explicitly set (**F-17**).
- **Errors:** `role="alert"` is used for form/action errors and page failures. Errors are not associated with individual invalid fields (**F-04**). Keyboard and screen-reader behavior were not run.
- **Contrast:** Representative values calculated from source CSS: main text on page **13.71:1** (pass); Active badge **4.59:1** (pass); Inactive badge **5.62:1** (pass); error text **5.54:1** (pass); table headings **3.97:1** (fail, **F-09**).
- **Touch targets:** Customer/Product row actions are below the Task 3 target of 40px (**F-10**).
- **1280px:** Not rendered in a browser. Source uses a 270px sidebar and an overflow-x table wrapper; the Customer table adds an eighth manager column.
- **900px:** Not rendered in a browser. There is no list-specific tablet breakpoint above 700px; the table can scroll horizontally within its wrapper.
- **560px:** Not rendered in a browser. The sidebar is 210px and starts open; table headers are hidden, but table cells provide no `data-label` values (**F-07**, **F-08**).

## What works well

1. Module pages and server actions both check permissions; action controls are generally hidden when the matching right is absent.
2. Admin and Superadmin views expose Active/Inactive/All counts, Status, Stamp, and Restore; regular users do not receive those manager-only fields.
3. Customer search covers customer number, name, address, and payment terms; both lists sort by identifier and paginate.
4. Current Price follows Task 2’s stated assumption: latest active, non-future price. Inactive/future entries do not determine today’s value.
5. Product price validation rejects negative/out-of-range values and handles duplicate/future effective dates with understandable text.
6. Form dialogs have headings, labelled close buttons, labelled inputs, pending/save states, and prevent dismissal while a save is pending.
7. The No access page explains the permission issue and links back to the Dashboard.

## Screen scorecard

Scores are source-review readiness ratings, not observed usability scores (1 = substantial gaps; 5 = matches the design and supports the workflow).

| Screen/state | Score | Summary |
|---|---:|---|
| Customer list | 3/5 | Search, tabs, pagination, status and permissions are present; extra pricing column and mobile labels need attention. |
| Add/Edit Customer | 3/5 | Required name and limits exist; field-linked errors and success feedback are missing. |
| Product list | 2/5 | Current Price and lifecycle actions exist; Price History entry point is missing. |
| Add/Edit Product | 3/5 | Core form exists with automatic code assignment; error/success feedback is incomplete. |
| Price History | 0/5 | No user-facing history screen/modal found; core review task cannot be completed. |
| Add/Edit Price | 3/5 | Forms and server validation exist, but no history context, currency cue, field-linked errors, or success feedback. |
| Empty states | 1/5 | Generic one-line results only; no distinct first-use/search/inactive/no-price guidance. |
| Error states | 2/5 | Alert messages exist; no field association or page-level Retry action. |
| Confirm/Restore | 1/5 | Native confirm for deactivation; restore is immediate; no designed success/Undo feedback. |
| No access | 4/5 | Clear explanation and Dashboard link. |

## Prioritized top 10

1. **F-01 — Implement Price History.** This is the main workflow gap and blocks review of prior prices.
2. **F-02 — Replace browser confirms with soft-delete confirmation dialogs.**
3. **F-04 — Associate validation errors with the fields that need correction.**
4. **F-03 — Give page-load failures a Retry and Dashboard recovery path.**
5. **F-05 — Differentiate first-use, no-results, and empty-Inactive states.**
6. **F-06 — Add accessible success feedback and safe Undo behavior.**
7. **F-07 — Preserve table labels in the 560px card layout.**
8. **F-09 — Raise table-heading contrast to at least 4.5:1.**
9. **F-10 — Bring mobile action targets to at least 40px.**
10. **F-11 — Replace the no-price dash with an explicit “No price set” state.**

## Not tested

- No Superadmin, Admin, or limited-permission User session: there were no test credentials or configured Supabase URL/key in the review environment.
- No record creation/edit/deactivation/restore against a database; duplicate/future-price behavior was reviewed in source only.
- No hands-on timing, keyboard-only walkthrough, screen-reader run, or browser focus check.
- No rendered screenshots or visual checks at 1280px, 900px, or 560px. Responsive findings are based on the CSS and markup.
- The search-focus-loss hypothesis was not observed. Source keeps the search input controlled and debounces URL replacement; no confirmed focus-loss defect is reported.

## Open questions for the developer/professor

1. Is the Price History modal intentionally deferred, or should it be included in this implementation?
2. Confirm Task 2’s Current Price rule (latest active effective date on or before today); the code currently implements that assumption.
3. Is customer-specific product pricing intentionally part of the Customer list, or should it move to a separate detail/history workflow?
4. Which palette/typeface is canonical: the existing evergreen/Arial system or Task 3’s brief-supplied blue/Inter mockups?
5. Should Restore always require confirmation, and which price-history entries can Admins restore?
6. Can the developer provide approved test accounts for all three roles and a configured local Supabase environment for a hands-on follow-up?

## Overall impression

The underlying list, permission, and price-calculation foundations are promising, and the soft-delete model is retained. The UI is not ready for Task 5 sign-off: users cannot open Price History, and several Task 4 recovery/confirmation states are still absent. The top five fixes are Price History, designed deactivation confirmation, field-linked validation, load-error recovery, and differentiated empty states.
