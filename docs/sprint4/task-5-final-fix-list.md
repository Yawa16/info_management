# Sprint 4 — Task 5 Final Fix List

**Status:** Preliminary; do not merge. Role walkthrough evidence and release-scope decision are pending.

## Validation and release-scope gate

- `npm run typecheck`, `npm run lint`, and `npm run build` passed on 2026-12-09.
- These checks do not replace the required authenticated Superadmin/Admin/User walkthroughs.
- Product-owner/Scrum-Master decision on whether missing ERP modules are included or deferred is still pending. Do not mark the missing-module finding resolved or the report final until that decision is recorded.

## Critical

| ID | Module | Fix | Acceptance check |
|---|---|---|---|
| UX-009 | ERP module scope | Implement or formally remove Customers, Products/Price History, Human Resources, Sales, Payments, Reports, and Audit from this release scope. | Every promised route is implemented and reachable, or the release scope explicitly excludes it in product documentation. |

## Major

| ID | Module | Fix | Acceptance check |
|---|---|---|---|
| UX-001 | Register | Collect First name, Last name, and Email only; defer Password setup until approval. | Register has no password field and creates a User/pending access request. |
| UX-003 | Register | Add on-blur validation, linked inline errors, and submit-summary focus. | Empty fields show associated errors on blur/submission; submit moves focus to the error summary. |
| UX-004 | Auth | Replace low-contrast auth text, placeholder, and boundary colors with approved tokens. | Automated contrast: text ≥4.5:1 and boundaries ≥3:1. |
| UX-005 | Auth | Replace low-contrast focus shadow with a 2px `--color-focus` outline and offset. | Keyboard focus is visible at 3:1 or better and uses the approved outline. |
| UX-010 | Dashboard/sidebar | Build the role-gated ERP shell and module navigation. | Admin/Superadmin/User see only approved modules and the active page is marked. |

## Minor

| ID | Module | Fix | Acceptance check |
|---|---|---|---|
| UX-002 | Auth | Use Inter-first typography and 12-14px readable text sizes. | Computed labels/support/input/button text meets the approved sizes. |
| UX-006 | Auth mobile | Increase link and Remember-me targets to at least 44px. | 375px touch targets meet 44 × 44px. |
| UX-007 | Login | Set initial focus and logical Tab order. | Reload focuses Email; Tab reaches Password, Show/Hide, Remember me, Forgot password, Sign in. |

## Cosmetic

| ID | Module | Fix | Acceptance check |
|---|---|---|---|
| UX-008 | Auth wording | Standardize Sign in/Register/Reset labels and neutral error copy. | Copy matches the approved microcopy and never reveals account existence. |

## Carry-over items

| ID | Module | Fix | Acceptance check |
|---|---|---|---|
| CO-001 | ERP interactions | Implement designed confirmation modals instead of browser `confirm()` for destructive/soft-delete actions. | No browser confirm popup; Cancel is initially focused and impact text names the record. |
| CO-002 | Reports | Implement browser-print Save as PDF helper and real-PDF decision only after confirmation. | Inline helper explains Save as PDF; no misleading downloaded-PDF claim. |
| CO-003 | Dialogs | Implement focus trap, Escape behavior, and opener focus return. | Keyboard cannot move behind a modal; Escape closes only when safe; focus returns on close. |
| CO-004 | Search/filter | Preserve search-box focus and update in-place. | Every search keystroke retains focus and no whole-table remount occurs. |
| CO-005 | Tabs | Use semantic tablist/tab/tabpanel behavior. | Arrow-key, selected, and panel associations pass an accessibility check. |
| CO-006 | Status | Use icon plus visible text rather than color alone. | Each status is understandable in grayscale. |

## Top-10 launch order

1. Decide release scope for unimplemented modules.
2. Fix Register approval flow.
3. Fix Register validation.
4. Fix auth contrast.
5. Fix auth focus.
6. Add ERP shell/navigation.
7. Establish common table/toolbars/dialogs.
8. Implement customer/product/HR first; sales/payments next.
9. Implement reports and print after core transactions.
10. Implement read-only audit viewer and structured event capture.
