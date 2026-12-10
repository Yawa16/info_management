# Sprint 3 Task 5 - Design Readiness Fix List

**Scope:** Pre-implementation design review only. These are design/spec actions, not confirmed application defects. No HR build was available to inspect or test.

## Critical

None confirmed from the available design evidence.

## Major

- [ ] **F-S3-01 · Employee profile / Job History · M**
  - **Fix:** Approve and document exactly which roles/permissions can read Birth Date, salary amounts/deltas, and separated employee history. Ensure the design requires server-side filtering.
  - **Acceptance:** The role matrix has no “assumption” cells; each sensitive field is either authorized or omitted for each role/view.
- [ ] **F-S3-02 · Job/Department in-use confirmation · M**
  - **Fix:** Decide if in-use records are blocked from inactivation or may be inactivated with an override. Update the warning, actions, and permission rules to match.
  - **Acceptance:** One approved flow clearly states the usage impact, safe Cancel action, permitted continuation, and future dropdown behavior.
- [ ] **F-S3-03 · Job History / Timeline · M**
  - **Fix:** Define current assignment, duplicate effective-date, future-date, gap/overlap, and inclusive end-date rules.
  - **Acceptance:** Examples cover accepted/rejected date sequences and identify whether each warning blocks save; Timeline “Current” matches the documented rule.
- [ ] **F-S3-04 · Jobs/Departments mobile · M**
  - **Fix:** Add 560px labeled card/compact-list mockups for Jobs and Departments, including Admin controls and the view-only User variant.
  - **Acceptance:** At 560px, code, name/description, status (where authorized), and permitted actions have persistent labels and are reachable without page-level horizontal overflow.
- [ ] **F-S3-05 · HR mobile tablist · S**
  - **Fix:** Apply complete tab semantics to the mobile tablist in the prototype and handoff.
  - **Acceptance:** Each child uses `role="tab"`, selected state and roving tabindex; arrow/Home/End behavior and tab-panel association match desktop.

## Minor

- [ ] **F-S3-06 · Row actions · S**
  - **Fix:** Raise `.row-action` from 36px to the 40px minimum target or more, including timeline/mobile controls.
  - **Acceptance:** Every interactive row/timeline action measures at least 40px high at narrow widths and wraps instead of shrinking.
- [ ] **F-S3-07 · Employee User table · S**
  - **Fix:** Choose whether to hide Actions if no employee row has an available action or consistently render an explicit unavailable value; align Task 2 and Task 4.
  - **Acceptance:** The User no-rights example has no blank/inconsistent Actions column, and the same rule applies across Jobs, Departments, and Employees.
- [ ] **F-S3-08 · Job History User view · S**
  - **Fix:** Add the view-only/limited User Job History modal or page variant, with role-gated salary, status, stamp, inactive rows, and actions.
  - **Acceptance:** A User with view-only right can read permitted active history without Status/Stamp; absent rights hide the entire feature/action.
- [ ] **F-S3-09 · Jobs/Departments Inactive state · S**
  - **Fix:** Add a high-fi inactive list and restore confirmation/result for both modules.
  - **Acceptance:** Admin example shows explicit Inactive text, audit stamp, permitted Restore, and Cancel/Restore outcomes; User cannot access inactive rows.
- [ ] **F-S3-10 · Job/Department duplicate validation · S**
  - **Fix:** Add duplicate-code field-error variants to both Add/Edit form mockups using the wireframe copy.
  - **Acceptance:** Job duplicate says `This Job Code is already in use. Enter a unique code.`; Department duplicate says `This Department Code is already in use. Enter a unique code.`; error is field-associated and entered values remain.

## Cosmetic

None prioritized separately; avoid cosmetic polish until the Major policy decisions are resolved.

## Tester handoff gate

This list does not claim that the app is ready or that tests will pass. After the developer implementation exists, verify each design decision against the build, then run the requested role, accessibility, responsive, data-validation, and task walkthrough checks.
