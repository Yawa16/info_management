# Sprint 3 Task 5 - UI/UX Design Readiness Review

**Ticket:** S3-UIX-05
**Review date:** 5 Dec 2026
**Review type:** Pre-implementation design/readiness review; **not** a code review or hands-on usability test.

## Executive summary

The Sprint 3 design set establishes a coherent HR direction and covers most requested flows at wireframe or mockup level. However, the available repository contains no built Sprint 3 HR routes/components in `app/` or `components/`: `origin/main`, `origin/develop`, all fetched branches, and the open pull requests were checked. Current Sprint 3 PRs #146–#149 contain design deliverables only.

Therefore:

- No application behavior, role permissions, data validation, screen-reader behavior, or tester task completion can be confirmed.
- “What works well” below refers to design artifacts, not tested application behavior.
- Do not use this report as tester sign-off or claim that no changes are needed before testing.
- The findings are design/package gaps and decisions that should be resolved before build or carried into a later implementation review.

## Scope and evidence

### Design artifacts reviewed

- [Task 1 wireframes](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task1/docs/sprint3/task-1-department-job-wireframes.md)
- [Task 2 wireframes](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task2/docs/sprint3/task-2-employee-profile-wireframes.md)
- [Task 3 Job Timeline spec](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task3/docs/sprint3/task-3-job-timeline-spec.md)
- [Task 4 hi-fi mockups](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html)
- [Task 4 developer handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md)
- [Sprint 2 usability review](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task5/docs/sprint2/task-5-usability-review.md)
- [Sprint 2 states specification](https://github.com/Yawa16/info_management/blob/S2-UI-UX-Task4/docs/sprint2/task-4-states-spec.md)
- Canonical [Hope ERP design system](https://github.com/Yawa16/info_management/blob/main/docs/hope-erp-design-system.md)

The professor reference file was unavailable in the checked repository tree. The Sprint 2 states specification was located on the Sprint 2 Task 4 branch rather than `main`.

### Not tested

This review did **not**:

- Run the application or test any built HR screen; no HR implementation source was found.
- Sign in as Superadmin, Admin, or a limited-permission User.
- Execute the requested employee/job/department tasks, including changes, inactivation, restoration, and role-denial attempts.
- Exercise keyboard, focus, live-region, screen-reader, 1280px/900px/560px application behavior, API authorization, date validation, duplicate-code validation, salary formatting, long names, or long histories in a running app.
- Confirm that browser screenshots match the mockups; the Task 4 HTML is a static design prototype, not the application.

## What works well (design artifacts only)

1. The HR navigation separates the global Human Resources sidebar item from Employees / Jobs / Departments tabs.
2. The employee profile-first approach reduces the width burden of the Employee table and preserves profile access by name.
3. The designs explicitly distinguish **Separated** employment state from soft-delete **Inactive** state.
4. Employee date-order validation has specific, actionable copy and field associations in the Task 4 mockup.
5. The Job Timeline has a text Current badge, chronological order, change descriptions, duration guidance, and gap/overlap warnings.
6. Task 4 provides distinct examples for first-use empty, no-history, no-search-results, loading, error, success, and in-use warning states.
7. The handoff flags Birth Date and Salary as sensitive and requires server-side authorization rather than relying on hiding fields in the UI.
8. The integrated Task 4 handoff uses the canonical Hope ERP token set and explicitly records the conflict with Task 3’s blue palette.

These are positive design decisions only; none establishes that the implemented UI behaves the same way.

## Design review findings

Severity is assessed against design completeness and implementation risk. No Critical app defect is claimed because no app was available to inspect.

| ID | Screen | Role | What happens (evidence) | Heuristic or rule | Severity | Recommended fix | Effort |
|---|---|---|---|---|---|---|---|
| F-S3-01 | Employee profile / Job History / Job Timeline | All roles | Birth Date and Salary visibility remain assumptions. Task 2 flags both as sensitive; Task 4’s role table still marks access as an assumption and says policy is unresolved ([Task 2](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task2/docs/sprint3/task-2-employee-profile-wireframes.md#L50), [Task 4 handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md#L188-L193)). | Error prevention; data minimization; authorization | Major | Approve a role/right matrix for Birth Date, salary values/deltas, separated records, and history. Specify server/API filtering before implementation. | M |
| F-S3-02 | Jobs / Departments in-use inactive flow | Admin/Superadmin | Task 4 presents “Mark inactive anyway” when records are in use, while its handoff says that override behavior is unconfirmed ([mockup](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L275-L283), [handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md#L226-L232)). The allowed outcome is therefore not settled. | User control and freedom; error prevention | Major | Decide whether use blocks inactivation or permits an override. Specify exact impact, permission, and safe default; show only the approved option. | M |
| F-S3-03 | Job History / Job Timeline | All roles; editors | The Job Timeline spec identifies gap/overlap warnings but leaves current-assignment rules, end-date inclusivity, and save-blocking policy open ([Task 3 open questions](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task3/docs/sprint3/task-3-job-timeline-spec.md#L255-L262)); Task 4 also defers date integrity to server/business rules ([handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md#L97-L103)). | Match to real-world dates; error prevention | Major | Define effective-date uniqueness, overlap/gap behavior, inclusive end-date rule, future entries, and authoritative Current calculation. Add examples for accepted and rejected cases. | M |
| F-S3-04 | Jobs / Departments lists at 560px | All roles | The Task 4 dedicated mobile section covers the Employee list, Profile, and one modal, but does not show mobile Jobs/Departments lists ([mockup](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L286-L289)). Those tables remain wide and only have the generic table-scroll treatment. | Aesthetic/minimalist design; responsive usability | Major | Add labeled Job and Department card or compact-list states at 560px, including status/actions for Admin and action-omission behavior for view-only User. | M |
| F-S3-05 | HR tab switcher at 560px | All roles | Desktop tabs have `role="tab"` and `aria-selected`; in the mobile preview, a `role="tablist"` contains buttons without tab roles or selected state ([desktop](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L200), [mobile](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L287)). This is a verified markup issue in the static design prototype, not app evidence. | Accessibility; consistency and standards | Major | Give mobile tabs the same `tab` role, selected state, roving tabindex, panel relationship, and arrow/Home/End behavior as desktop. | S |
| F-S3-06 | Table and timeline row actions | All roles with actions | The Task 4 mockup gives `.row-action` a 36px minimum height ([CSS](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L106)); the handoff specifies 40px minimum interactive targets ([handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md#L276-L282)). The mockup therefore falls short of its own touch-target requirement. | WCAG target size guidance; internal design-system target | Minor | Raise row actions to at least 40px where interactive, including narrow layouts; wrap actions rather than shrinking targets. | S |
| F-S3-07 | Employee list - User with no row rights | Regular User | The Task 4 User table keeps an Actions heading and renders `—` for a row without an action, while Task 2’s no-edit/no-action variant says to omit the Actions column ([Task 4](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L238), [Task 2](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task2/docs/sprint3/task-2-employee-profile-wireframes.md#L39-L47)). | Consistency and standards; recognition | Minor | Define the column policy: hide Actions when no rows have actions, or consistently show a labeled placeholder for every row and update the Task 2 spec. | S |
| F-S3-08 | Job History list and form | Regular User with view-only / edit rights | The high-fi Job History dialog shows Status and Stamp columns and an Add form, but no User-specific history view is shown ([Task 4 mockup](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L261-L264)). Task 4’s permission matrix allows history access by matching view right, so the User presentation needs an explicit design ([handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md#L188-L193)). | Consistency; recognition rather than recall | Minor | Add a User view with Status/Stamp/inactive data omitted and only matching permitted actions; clarify whether Salary is hidden or shown by a separate right. | S |
| F-S3-09 | Jobs / Departments Inactive and Restore | Admin/Superadmin | Task 1 includes annotated Inactive rows and Restore, and the Task 4 handoff specifies Restore, but Task 4’s high-fi list section only depicts active rows; there is no high-fi Inactive tab/table/Restore example ([Task 1](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task1/docs/sprint3/task-1-department-job-wireframes.md#L109-L123), [Task 4 handoff](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-developer-handoff.md#L60-L61)). | User control and freedom; consistency | Minor | Add an Inactive/All list example with text status, deleted stamp, restore confirmation/result, and role/right visibility. | S |
| F-S3-10 | Job / Department Add/Edit forms | Admin and Users with Add/Edit rights | Task 1 specifies duplicate-code errors, while Task 4 shows code-format hints and date validation but no duplicate-code error state ([Task 1 Job](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task1/docs/sprint3/task-1-department-job-wireframes.md#L60-L67), [Task 1 Department](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task1/docs/sprint3/task-1-department-job-wireframes.md#L95-L102), [Task 4 forms](https://github.com/Yawa16/info_management/blob/S3-UI-UX-Task4/docs/sprint3/task-4-hifi-mockups.html#L224-L229)). | Error prevention; help users diagnose and recover | Minor | Include field-level duplicate-code examples using the agreed copy, preserve values, associate the error, and note the server check. | S |

## Nielsen heuristic review (design-only)

| Heuristic | Design review result |
|---|---|
| 1. Visibility of system status | **Good direction:** Task 4 includes loading, error, and success examples. Runtime timing, focus, and announcement behavior remain unverified. |
| 2. Match between system and the real world | **Mostly clear:** separated vs inactive is distinguished. In-use override and assignment date semantics remain unresolved (**F-S3-02**, **F-S3-03**). |
| 3. User control and freedom | Cancel, Mark inactive, Restore, and in-use warning are present in design. Restore presentation and whether to allow in-use override need fuller decisions (**F-S3-02**, **F-S3-09**). |
| 4. Consistency and standards | Sprint 2 shell, filters, tables, dialogs, and badges are reused in the handoff. Mobile tab semantics and the Employee Actions-column variant disagree with the desktop/wireframe contract (**F-S3-05**, **F-S3-07**). |
| 5. Error prevention | Employee date-order validation is explicit. Job History date ranges and sensitive-field access still need authoritative rules (**F-S3-01**, **F-S3-03**). |
| 6. Recognition rather than recall | Employee names link to profiles; code formats are hinted. Duplicate-code errors and User Job History presentation are not fully represented (**F-S3-08**, **F-S3-10**). |
| 7. Flexibility and efficiency of use | Search, filters, profile links, and Job History access are designed. No performance or actual task efficiency can be assessed without a build. |
| 8. Aesthetic and minimalist design | Profile-first employee layout reduces table width. Jobs/Departments lack a 560px-specific treatment (**F-S3-04**). |
| 9. Help users recognize, diagnose, and recover from errors | Inline date errors and Retry/error states appear in design. Duplicate-code state and in-use policy need clarification (**F-S3-02**, **F-S3-10**). |
| 10. Help and documentation | Task 4 handoff is substantial and documents assumptions. The missing reference/state source paths and open policy items are recorded; no in-app help was assessable. |

## Screen scorecard

“Design coverage” reflects available wireframes/mockups only. “Build/test status” is **Not assessable** for all screens because HR implementation code was not available.

| Screen | Design coverage | Main design concern | Build/test status |
|---|---|---|---|
| HR tab switcher | Covered desktop and shown mobile | Mobile tab semantics incomplete in HTML prototype (**F-S3-05**) | Not assessable |
| Jobs | Admin/User and Add/Edit covered | No mobile-specific list; duplicate state and Inactive/Restore hi-fi examples missing (**F-S3-04**, **F-S3-09**, **F-S3-10**) | Not assessable |
| Departments | Admin/User and Add/Edit covered | Same gaps as Jobs (**F-S3-04**, **F-S3-09**, **F-S3-10**) | Not assessable |
| Employees list | Admin/User, separated state, mobile cards covered | Actions-column variant inconsistent; sensitive data policy unresolved (**F-S3-01**, **F-S3-07**) | Not assessable |
| Add/Edit Employee | Fields and date-order error examples covered | No runtime/date-picker validation; data access policy open (**F-S3-01**) | Not assessable |
| Employee profile | Admin/User and mobile covered | Birth Date/Salary access needs approval (**F-S3-01**) | Not assessable |
| Job Timeline | Current/newest-first and entry examples covered | Current/effective-date/overlap rules unresolved (**F-S3-03**); actions undersized (**F-S3-06**) | Not assessable |
| Job History list and Add/Edit | Admin list/form shown | User presentation and effective-date rules incomplete (**F-S3-03**, **F-S3-08**) | Not assessable |
| Empty/error/confirm/success/loading states | Main requested states shown | No Inactive list/Restore hi-fi example; in-use override is unresolved (**F-S3-02**, **F-S3-09**) | Not assessable |
| Mobile (560px) | Employee list, profile, one form shown | No dedicated Jobs/Departments layouts; mobile tab semantics and target size need revision (**F-S3-04**–**F-S3-06**) | Not assessable |

## Prioritized top 10

1. **F-S3-01 — Approve Birth Date and Salary permissions.**
2. **F-S3-02 — Decide whether in-use Jobs/Departments may be inactivated.**
3. **F-S3-03 — Define Job History effective-date and Current-assignment rules.**
4. **F-S3-04 — Design labeled mobile Jobs/Departments lists.**
5. **F-S3-05 — Correct mobile tablist semantics in the prototype/spec.**
6. **F-S3-06 — Raise row action targets to at least 40px.**
7. **F-S3-07 — Resolve User Actions-column behavior.**
8. **F-S3-08 — Add User-specific Job History list/form view.**
9. **F-S3-09 — Add high-fi Inactive/Restore list state.**
10. **F-S3-10 — Add duplicate Job/Department code error states.**

## Carried over from Sprint 2

The statuses below compare design artifacts only. **None means verified fixed in application code.**

| Sprint 2 finding/pattern | Sprint 3 design comparison | Design status | Implementation status |
|---|---|---|---|
| Soft-delete wording and confirmation (S2 F-02) | Task 4 shows “Mark inactive” and an in-use warning; Jobs/Departments normal confirmation and override policy need resolution. | Partially addressed; **F-S3-02** | Not assessable |
| Load failure recovery (S2 F-03) | Task 4 includes an error state with Retry; handoff asks for a recovery path. | Addressed in design | Not assessable |
| Field-associated validation (S2 F-04) | Employee date errors use `aria-invalid` and `aria-describedby`; duplicate code state is missing in hi-fi (**F-S3-10**). | Partially addressed | Not assessable |
| Distinct empty/no-result/inactive states (S2 F-05) | Employee first-use, no-history, and no-search examples are distinct; HR empty-Inactive state is not shown. | Partially addressed | Not assessable |
| Success feedback (S2 F-06) | A polite live-region success toast is in the mockup. Pause/dismiss behavior is only a note. | Addressed in design | Not assessable |
| Mobile field labels and layout (S2 F-07) | Employee mobile cards have labels; Jobs/Departments 560px lists are absent (**F-S3-04**). | Partially addressed | Not assessable |
| Mobile navigation (S2 F-08) | Menu control is shown and handoff specifies a drawer; actual initial/collapsed behavior cannot be assessed. | Addressed in design spec | Not assessable |
| Table-header contrast (S2 F-09) | Canonical design-system table text token is used in the Task 4 palette. The static design was not remeasured across every pair. | Design-system aligned; not independently certified | Not assessable |
| 40px action targets (S2 F-10) | Task 4 `.row-action` is 36px high despite the 40px handoff target (**F-S3-06**). | Reappears in design | Not assessable |
| Restore confirmation (S2 F-13) | Task 1 has a restore confirmation, but Task 4 hi-fi does not show the inactive list/restore view (**F-S3-09**). | Partially addressed | Not assessable |
| No-rights action column (S2 F-14) | User Employee view retains Actions and shows a dash for a row without action, contrary to Task 2 no-actions variant (**F-S3-07**). | Reappears in design | Not assessable |
| Currency and numeric formatting (S2 F-16) | Task 4 shows `PHP`, two decimals, and right-aligned amounts in Job History. Currency/cadence are still illustrative. | Addressed in design; data contract open | Not assessable |
| Modal initial focus (S2 F-17) | Task 4 handoff specifies focus-in, containment, Escape when safe, and focus return. Static mockup cannot verify it. | Addressed in design spec | Not assessable |
| Palette/typeface discrepancy (S2 F-18) | Task 4 selects the canonical Hope ERP design-system tokens over Task 3 blue tokens, while documenting the conflict. | Decision recorded; owner approval outstanding | Not assessable |
| Price History, product search, no-price copy, customer-specific pricing | These are product/customer-specific and not applicable to HR; do not transfer as HR findings. | N/A | N/A |

## Overall impression

The design foundation is strong enough to guide implementation, but it is **not ready for tester sign-off**. Resolve the sensitive-data permissions, in-use deactivation policy, and Job History date rules first; then close the mobile, tab semantics, and restore-state gaps. Once the developer build is available, repeat this review against the running app and test roles rather than assuming the mockups equal implementation.
