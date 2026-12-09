# Sprint 4 — Task 5 Usability Review

**Ticket:** S4-UIX-05

**Review method:** Code review with a prior browser review of public/auth routes

**Review date:** 2026-12-08

**Follow-up evidence date:** 2026-12-09

> This report does not claim hands-on testing of modules absent from the repository or protected screens that require authenticated Supabase sessions.

## 1. Executive summary

The checked application is stable as a build, but the implementation is incomplete relative to the Task 5 scope. The public and auth screens exist, while Customers, Products, HR, Sales, Payments, Reports, and Audit do not exist as routes or components in the checked source.

The browser-review evidence already confirmed eight auth findings. No new issue is reported for unbuilt modules unless the absence itself prevents a required release task.

### Top five issues

1. Major ERP modules named in Sprint 4 are absent from the built app.
2. Register requires a password before approval.
3. Auth validation and keyboard focus do not match the approved interaction pattern.
4. Auth text, placeholder, and field boundaries have contrast issues.
5. The protected app has no visible ERP sidebar or module navigation in the checked routes.

### Overall finding table

| ID | Module / Screen | Role | What happens (evidence) | Heuristic or rule | Severity | Recommended fix | Effort |
|---|---|---|---|---|---|---|---|
| UX-001 | Register | Unauthenticated | `components/AuthForm.tsx` collects Password and sets `minLength=8` before account approval. | Consistency and standards; error prevention | Major | Collect name/email only; move password setup after approval. | M |
| UX-002 | Login/Register/Reset | Unauthenticated | Auth CSS uses Arial and 11-12px copy instead of the Inter-first 12-14px system. Evidence: `app/globals.css` lines 184-220. | 2. Match between system and real world; readability | Minor | Add approved Inter stack and token-based typography. | S |
| UX-003 | Register | Unauthenticated | Empty First name, Last name, and email do not show field-linked blur validation. Browser review previously confirmed. | 5. Error prevention; WCAG 3.3.1/3.3.2 | Major | Add on-blur errors, linked descriptions, and submit-summary focus. | M |
| UX-004 | Login/Register/Reset | Unauthenticated | Placeholder text and field boundaries are below approved contrast targets. Evidence: `app/globals.css` lines 184-186. | WCAG 1.4.3/1.4.11 | Major | Replace with approved text and 3:1 boundary tokens. | S |
| UX-005 | Login/Register/Reset | Unauthenticated | Focus uses low-contrast border/shadow rather than a 2px focus outline. | WCAG 2.4.7; visibility of system status | Major | Add `:focus-visible` outline using `--color-focus`, 2px width and offset. | S |
| UX-006 | Auth mobile links | Unauthenticated | Forgot password, register/sign-in links, and checkbox target are under 44px in prior browser evidence. | WCAG 2.5.8; mobile usability | Minor | Increase link/checkbox hit areas to at least 44px. | S |
| UX-007 | Login | Unauthenticated | Reload gives no initial Email focus and Tab order starts at the browser/brand area instead of the approved sequence. | WCAG 2.4.3; 3. User control and freedom | Minor | Set initial Email/First-name focus and a deliberate Tab sequence. | S |
| UX-008 | Auth copy | Unauthenticated | Auth headings and labels differ from prior approved wording. | 4. Consistency and standards | Cosmetic | Align copy after approval of exact product wording. | S |
| UX-009 | Whole ERP scope | All roles | Customers, Products, HR, Sales, Payments, Reports, and Audit routes/components are absent. | 1. Visibility of system status; task completion | Critical | Implement against Task 1-4 specifications or formally remove the scope for this release. | L |
| UX-010 | Protected dashboard/sidebar | Admin/Superadmin/User | `/dashboard` is only a welcome and sign-out page; no ERP sidebar or module navigation is present. | 6. Recognition rather than recall; navigation | Major | Add the approved ERP shell, role-gated navigation, and active state. | L |

## 2. Nielsen heuristic findings

| Heuristic | Confirmed finding |
|---|---|
| 1. Visibility of system status | Protected dashboard provides no module navigation or operational status. |
| 2. Match between system and real world | Register still asks for a password before approval. |
| 3. User control and freedom | Initial keyboard focus and Tab order do not match expected entry. |
| 4. Consistency and standards | Auth typography, focus, buttons, and wording differ from design system. |
| 5. Error prevention | Register does not validate empty fields on blur; missing blur/submission treatment can submit an incomplete request. |
| 6. Recognition rather than recall | No ERP module navigation or active sidebar is available. |
| 7. Flexibility and efficiency | No data-table, filter, report, or bulk-action controls exist in the checked build. |
| 8. Aesthetic and minimalist design | Public landing has a bespoke marketing style, not the ERP shell. It is intentionally landing content but not a module consistency sample. |
| 9. Error recovery | Protected load and auth error copy are available in source, but most module states are not implemented. |
| 10. Help and documentation | Reset and registration copy provides some next steps, but the built app does not expose module guidance or open-question assumptions. |

## 3. Accessibility check

### Confirmed

- `Password` Show/Hide has `aria-label` and `aria-invalid`/`aria-describedby` patterns exist for registration.
- Auth status regions use `role="alert"` or `role="status"`.
- Mobile public/auth layouts hide decorative sidebar and remove horizontal overflow in the prior browser review.
- `prefers-reduced-motion` is implemented in `app/globals.css`.

### Partly confirmed or open

- Focus ring: not aligned with the design system.
- Contrast: existing auth colors need automated verification.
- Modal focus: no relevant modal implementation in checked source.
- Tables: no built ERP tables except static landing preview.
- Tab semantics: no built ERP tablist implementation.
- Screen-reader table/timeline reading: not testable.
- Print contrast: no built reports or print CSS.
- Icon accessible names: password button is labeled; other icon-only controls are not observable.

## 4. Role and permission walkthroughs

No real role credentials or authenticated role sessions were available. The source confirms:

| Role | Confirmed behavior |
|---|---|
| Superadmin | `/users` permits only approved Superadmin/Admin accounts in server access check. |
| Admin | `/users` permits approved Admin/Superadmin access. |
| Regular User | `/users` redirects to `/dashboard`; no ERP modules are implemented. |

### Evidence and follow-up status (2026-12-09)

- `npm run typecheck`, `npm run lint`, and `npm run build` were rerun on the PR branch; all passed.
- The production build route list contains `/`, `/dashboard`, `/login`, `/register`, `/reset-password`, `/reset-password/update`, `/set-password`, `/sign-in`, and `/users`, plus the auth callback and health API routes. It contains no Customer, Product, HR, Sales, Payment, Report, or Audit routes.
- Source inspection of `app/(protected)/layout.tsx`, `app/(protected)/users/page.tsx`, `lib/auth/access.ts`, and `lib/actions/users.ts` supports the role behavior shown above. This does not establish that the screens or actions work in authenticated sessions.
- The Superadmin/Admin/User end-to-end walkthroughs, live Supabase mutations, and protected-screen responsive/accessibility checks remain **not tested** because no role test accounts or authenticated sessions were available.
- Product-owner/Scrum-Master agreement on whether missing modules are in or out of this release is **pending**. No release-scope decision is assumed; release readiness remains **Not ready** until scope and role evidence are confirmed.

Not confirmed:
- salary visibility
- Customer/Product rights
- sales/payment mutation rights
- balances
- report tabs
- audit access

## 5. Responsive review

Confirmed through prior browser review:
- Public landing, login, register, and reset at 1440, 768, and 375px had no horizontal page overflow.
- Protected screens were not opened.

Not tested:
- 1280, 900, 560 for built ERP modules because modules are absent.
- wide table overflow and hidden actions
- 560px sale/payment/audit cards

## 6. Task walkthrough status

| Walkthrough | Status |
|---|---|
| Sign in | Partly reviewed; successful authenticated session not available |
| Find customer | Not tested; module absent |
| Create sale with two lines | Not tested; module absent |
| Record payment | Not tested; module absent |
| Check customer balance | Not tested; module absent |
| Run Top Customers / Save PDF | Not tested; module absent |
| Find who edited record | Not tested; audit absent |
| Deactivate and restore record | Not tested; module absent |

## 7. Sprint 2/Sprint 3 carry-over

| Earlier finding | Status | Evidence |
|---|---|---|
| Register should collect name/email and defer password | Still open | `components/AuthForm.tsx` |
| Registration validation should link field errors and focus summary | Still open | `components/AuthForm.tsx` |
| Auth and app typography should use Inter | Still open | `app/globals.css` |
| Auth and app contrast should meet WCAG text/boundary ratios | Still open | `app/globals.css` |
| Focus should use design-system outline | Still open | `app/globals.css` |
| Mobile auth links need 44px targets | Still open | prior browser review |
| Login initial focus/Tab sequence | Still open | prior browser review |
| Destructive actions should use confirmation modal | Not observable | no Customer/Sale/Payment delete UI |
| Save as PDF should use browser print helper | Not observable | no reports module |
| Modal close/focus trap/focus return | Not observable | no relevant modal implementation |
| Search should retain focus | Not observable | no built search/list module |
| Tabs should use tab semantics | Not observable | no built ERP tablist |
| Status should use text and icon | Not observable | no built ERP status module |

## 8. What works well

1. TypeScript and Next.js build validation pass.
2. Public routes render without horizontal overflow in the previously reviewed sizes.
3. Auth uses server actions and persistent field labels.
4. Password Show/Hide has a useful accessible name.
5. Register state uses live/alert status messaging.
6. Protected `/users` route redirects regular users to `/dashboard`.
7. Reduced-motion preferences are respected.
8. Existing Sprint 2-4 documents provide clear developer acceptance criteria.

## 9. Scorecard

| Module | Readiness |
|---|---|
| Landing | Ready |
| Auth | Ready with fixes |
| Dashboard | Not ready; minimal placeholder |
| Sidebar/Navigation | Not ready; absent |
| User Management | Partly implemented; role check exists, full list/dialogs not observed |
| Customers | Not implemented |
| Products / Price History | Not implemented |
| Human Resources | Not implemented |
| Sales / line items | Not implemented |
| Payments / balances | Not implemented |
| Reports | Not implemented |
| Audit | Not implemented |

## 10. Prioritized top 10

1. Implement or scope-confirm the missing Sprint 2-4 ERP modules.
2. Correct Register to name/email-only access request.
3. Add field-linked Register validation.
4. Add design-system contrast and focus treatments.
5. Add mobile 44px targets.
6. Fix Login initial focus and Tab order.
7. Add protected ERP sidebar and role navigation.
8. Standardize terminology for Save, Delete/Inactive, and Restore.
9. Implement report print/PDF behavior when reports are built.
10. Implement audit read-only access and add structured event capture.

## 11. Release readiness

**Not ready** for the documented ERP scope.

Reasons:
- most release modules are absent
- protected ERP shell is absent
- register and auth findings remain open
- role and end-to-end task walkthrough evidence is incomplete
- release scope for missing modules is awaiting product-owner/Scrum-Master confirmation

## 12. Not tested

- Superadmin, Admin, and regular-user authenticated tasks
- Customer, Product, HR, Sales, Payment, Report, and Audit screens
- modal focus and confirmation behavior
- wide tables and 1280/900/560 ERP layouts
- print and real PDF behavior
- screen-reader reading
- real Supabase mutations
