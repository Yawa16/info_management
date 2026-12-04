# Task 5 — Developer Fix List

Reviewed implementation: [`PR #131`](https://github.com/Yawa16/info_management/pull/131), head `7ef06dba51707c93554829b08d93858906e906c5`. Findings are detailed in [task-5-usability-review.md](./task-5-usability-review.md). This is a source-based review; runtime checks require a configured Supabase environment and role test accounts.

## Critical

- [ ] **F-01 · Product list / Price History · L**
  - **Fix:** Add a visible View Price History action and the designed large history modal. Show all effective prices newest first, status/stamp for managers, and the current-price rule; allow add/edit from the history context.
  - **Acceptance:** A product with zero, one, or multiple prices opens a history view; entries are ordered by effective date; Admin/Superadmin can see inactive entries and permitted actions; the displayed Current Price matches the latest active entry effective on or before today.

## Major

- [ ] **F-02 · Customer/Product/Price deactivation · M**
  - **Fix:** Replace `window.confirm()` with the shared accessible soft-delete confirmation dialog. Use “Mark as inactive,” name the item, explain that an Admin can restore it, and make Cancel the safe initial focus.
  - **Acceptance:** Cancel leaves the record unchanged; confirm marks it inactive; dialog uses alert-dialog semantics, supports Escape-to-cancel, and does not imply permanent deletion.
- [ ] **F-03 · Customer/Product load failures · S**
  - **Fix:** Add Retry and Back to Dashboard controls to the module load-error state.
  - **Acceptance:** Simulated load failure exposes both actions; Retry reattempts the load and announces the result; Dashboard link navigates successfully.
- [ ] **F-04 · Add/Edit forms · M**
  - **Fix:** Add field-specific validation and connect messages with `aria-describedby`/`aria-invalid`; include an error summary for multiple errors.
  - **Acceptance:** Required, duplicate effective-date, future-date, and invalid-price errors identify the affected field; focus remains in the form and entered values are preserved.

## Minor

- [ ] **F-05 · Customer/Product empty states · S**
  - **Fix:** Separate first-use, no-search-results, and empty-Inactive messages; include Add or Clear search actions as appropriate.
  - **Acceptance:** Each state has distinct explanatory copy and its expected action; empty Inactive says no records have been marked inactive.
- [ ] **F-06 · Mutation feedback · M**
  - **Fix:** Add a pausable, `aria-live` success toast after save/deactivate/restore; offer Undo only when authorization and the data operation support reversal.
  - **Acceptance:** Each successful action announces a specific result; toast stays about 5–6 seconds, pauses on hover/focus, and Undo restores the prior state when offered.
- [ ] **F-07 · Mobile Customer/Product tables · S**
  - **Fix:** Add `data-label` values to cells or replace the table with labelled cards at 700px and below.
  - **Acceptance:** At 560px, every value has a visible field name, including status, stamp, price, and actions where applicable.
- [ ] **F-08 · Mobile navigation · S**
  - **Fix:** Use a collapsed or overlay sidebar at mobile widths instead of reserving 210px by default.
  - **Acceptance:** At 560px, page content has usable width without first dismissing a persistent sidebar; menu control remains keyboard- and touch-accessible.
- [ ] **F-09 · Table heading contrast · S**
  - **Fix:** Adjust the 10px table-heading color/background combination to meet at least 4.5:1.
  - **Acceptance:** Automated or manual contrast calculation confirms 4.5:1 or better on the rendered table surface.
- [ ] **F-10 · Mobile action targets · S**
  - **Fix:** Give row action buttons a minimum 40px target at mobile widths and allow action groups to wrap.
  - **Acceptance:** Edit, mark inactive, restore, add-price, and price actions are at least 40px high at 560px without hiding adjacent actions.
- [ ] **F-11 · Product with no price · S**
  - **Fix:** Replace “—” with “No price set” and label the permitted quick action “Set price.”
  - **Acceptance:** A product without a price is unambiguous to view-only users; users with price-add rights can start the first-price flow directly.
- [ ] **F-12 · Product search · M**
  - **Fix:** Include Current Price in search, or update the search placeholder and Task 2 behavior agreement if price search is intentionally unsupported.
  - **Acceptance:** Searching a displayed amount returns the matching product, or approved copy clearly limits search to code, description, and unit.
- [ ] **F-13 · Restore confirmation · S**
  - **Fix:** Add the lighter Restore confirmation for Customer and Product records.
  - **Acceptance:** Cancel leaves the record inactive; confirm restores it; only Admin/Superadmin can access the action.
- [ ] **F-14 · Product action column · S**
  - **Fix:** For users without mutation rights, hide the Actions column or show “—” consistently with the Customer design.
  - **Acceptance:** A view-only User never sees a blank Actions heading/cell.
- [ ] **F-15 · Customer pricing scope · M**
  - **Fix:** Confirm whether customer-product prices belong in the Customer list; if retained, separate the workflow or update the design/handoff.
  - **Acceptance:** The approved design documents the Customer list columns and the location of customer-price add/edit/deactivate actions.
- [ ] **F-16 · Price display/input · S**
  - **Fix:** Right-align prices with tabular numerals and identify PHP in the input label/help or a visible prefix.
  - **Acceptance:** Product prices use consistent two-decimal formatting and the currency is clear before entry.
- [ ] **F-17 · Modal initial focus · S**
  - **Fix:** Focus the first appropriate form field when Add/Edit opens; preserve native modal containment, Escape behavior, and focus return.
  - **Acceptance:** Keyboard test confirms first-field focus on open, Tab stays in the active dialog, Escape closes when not saving, and focus returns to the opener.

## Cosmetic

- [ ] **F-18 · Design tokens · S**
  - **Fix:** Confirm whether the evergreen/Arial app system or Task 3’s blue/Inter tokens are canonical; align the chosen source and document the decision.
  - **Acceptance:** Professor/product owner confirms the palette/typeface and the app plus handoff use the same approved tokens.
