# Sprint 4 — Task 5 Consistency Audit

**Ticket:** S4-UIX-05

**Review type:** Code and route review, plus previously completed public/auth browser review

**Scope:** Whole application and design artifacts available in this checkout

**Follow-up validation:** 2026-12-09

> This is not a hands-on test of authenticated modules. The app was typechecked, linted, built, and public/auth routes were previously reviewed at 1440, 768, and 375px. Customers, Products, Employees, Jobs, Departments, Sales, Payments, Reports, Audit, and many Human Resources views are not implemented in the checked source.

## 1. Review method

Evidence sources:
- `app/`
- `components/`
- `app/globals.css`
- `package.json`
- available design documents in `docs/`
- existing Task 5 review and fix list
- existing public/auth browser findings

Validation:
- `npm run typecheck`: passed
- `npm run lint`: passed
- `npm run build`: passed

No module implementation was changed.

### Follow-up evidence recorded 2026-12-09

The three checks above were rerun from the PR branch during this follow-up and all passed. The production build reported these application routes: `/`, `/dashboard`, `/login`, `/register`, `/reset-password`, `/reset-password/update`, `/set-password`, `/sign-in`, and `/users`, plus the auth callback and health API routes. It reported no Customer, Product, HR, Sales, Payment, Report, or Audit routes.

Source inspection of `app/(protected)/users/page.tsx`, `app/(protected)/layout.tsx`, `lib/auth/access.ts`, and `lib/actions/users.ts` confirms that the protected layout requires an approved profile; `/users` and its server actions restrict account approval/creation to approved, unblocked Admin/Superadmin profiles; and `/users` redirects other roles to `/dashboard`. This is source-level evidence only, not an authenticated walkthrough.

No Superadmin, Admin, or regular User test credentials/session were available for this follow-up. No role walkthrough, Supabase mutation, or hands-on protected-screen result is claimed here. The release-scope decision for missing modules is still pending product-owner/Scrum-Master confirmation; until then the report remains preliminary and release readiness remains **Not ready**.

## 2. Consistency matrix

Status meanings:
- **Consistent**: same approved pattern is visible in the implementation or design.
- **Minor difference**: mostly consistent but one measurable difference exists.
- **Inconsistent**: materially different or confirmed to conflict.
- **Not observable**: module or state is absent or inaccessible in this checkout.

| Module / Screen | Page header | Toolbar | Search | Tabs/counts | Table style | Code first / order | Row actions | Badges | Status/Stamp | Add/edit modal | Button style | Validation | Confirm modal | Empty state | Success toast | Loading | Date format | Money format |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Landing | Consistent | Minor difference | N/A | N/A | N/A | N/A | N/A | Consistent | N/A | N/A | Minor difference | N/A | N/A | N/A | N/A | N/A | N/A | N/A |
| Login | Consistent | Consistent | N/A | N/A | N/A | N/A | N/A | N/A | N/A | N/A | Minor difference | Inconsistent | N/A | N/A | Minor difference | Inconsistent | N/A | N/A |
| Register | Consistent | Consistent | N/A | N/A | N/A | N/A | N/A | N/A | N/A | N/A | Minor difference | Inconsistent | N/A | N/A | N/A | Minor difference | N/A | N/A |
| Reset Password | Consistent | Consistent | N/A | N/A | N/A | N/A | N/A | N/A | N/A | N/A | Minor difference | Minor difference | N/A | N/A | Minor difference | Minor difference | N/A | N/A |
| Dashboard | Inconsistent | Inconsistent | N/A | N/A | N/A | N/A | N/A | N/A | N/A | N/A | Minor difference | N/A | N/A | Minor difference | N/A | N/A | N/A | N/A |
| Sidebar / Navigation | Inconsistent | Inconsistent | N/A | N/A | N/A | N/A | N/A | N/A | N/A | N/A | Minor difference | N/A | N/A | N/A | N/A | N/A | N/A | N/A |
| User Management | Minor difference | Minor difference | Not observable | Not observable | Minor difference | Not observable | Minor difference | N/A | N/A | N/A | Minor difference | Minor difference | Not observable | Minor difference | Not observable | Not observable | Not observable | N/A |
| Customers | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable |
| Products / Price History | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable |
| Employees / Jobs / Departments | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable |
| Profile / Job Timeline | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable |
| Sales / line items | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable |
| Payments / balances | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable |
| Reports / Print | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | N/A | N/A |
| Audit viewer | Not observable | Not observable | Not observable | Not observable | Not observable | Not observable | N/A | Not observable | Not observable | N/A | Not observable | N/A | N/A | Not observable | Not observable | Not observable | Not observable | N/A |

### Matrix notes

- The landing page is a separate marketing experience, not the protected ERP dashboard. It uses no ERP sidebar or module table.
- The dashboard is a minimal confirmation page, not the approved Task 3 application dashboard.
- The built `/users` page contains server-rendered pending approvals and the Create User form. The full table/dialog patterns described in the Sprint 2/3 designs are not in the checked source.
- No Customer, Product, HR, Sales, Payment, Report, or Audit routes exist in `app/`.

## 3. Token and CSS findings

### 3.1 Design-system conflict

The live CSS uses:
- `--ink: #202c29`
- `--muted: #697571`
- `--green: #397e68`
- `--green-dark: #245b4b`
- `--paper: #faf9f5`
- `--line: #e9e9e2`

The earlier design system adds:
- `--color-border: #8d9188`
- `--color-text-primary: #202c29`
- `--color-text-secondary: #58635d`
- `--color-page: #faf9f5`
- `--color-surface: #fffefa`
- smaller, consistent spacing and radii

The system and Sprint 4 high-fidelity blue tokens conflict:
- Sprint 4 handoff proposes primary `#1e40af`
- live app uses evergreen `#397e68` / `#263d35`

This is a release decision, not a silent implementation rule.

### 3.2 Hard-coded values and one-off styles

Confirmed hard-coded or one-off values include:
- border radius `5px` on many `.button` and auth controls
- body font-size `12px` and labels `11px` in auth components
- input border `#e2e6df`
- register error `#a33b35`
- auth card headings `33px` and `30px` on mobile
- auth field height `45px`
- many inline styles in `/users`, for example `paddingBlock: "4rem"` and `borderBottom: "1px solid #e2e6df"`
- `.auth-submit` uses `#263d35` instead of the design-system primary token
- landing-page-only values such as `#4b8b71`, `#d29c61`, `#ededf6`, and `#d0887d`

The hard-coded landing-page and auth colors appear intentional for the marketing style, but they are not named design-system tokens. A developer should inventory them before global reuse.

## 4. Wording audit

| Concept | Observed wording | Recommendation |
|---|---|---|
| Sign in | `Log in`, `Sign in`, `Sign In` vary | Standardize on `Sign in` |
| Register | `Register`, `Get started` vary | Use `Register` for the form action and `Get started` only as marketing copy |
| Password reset | `Reset password`, `Send Reset Link`, `Back to Sign In` vary | Define title/action labels consistently |
| Account approval | `approve`, `approved`, `pending` consistent conceptually but not uniform UI copy | Use `Pending approval`, `Approved`, and `Request access` consistently |
| Soft delete | No built UI observed | Choose one verb: `Mark inactive` or `Delete`; do not mix `Remove`, `Delete`, and `Inactive` for the same action |
| Save | Auth actions use action-specific verbs; no ERP forms observed | Keep `Save` for edits and explicit action names for create |
| Inactive | No ERP module currently visible | Use `Inactive`, not `Deleted`, for status and `Restore` for recovery |

The prior auth review already confirmed:
- Register asks for a password before approval in `components/AuthForm.tsx`
- Register blur/submission validation is incomplete
- auth focus and low-contrast text/boundaries need correction

## 5. Navigation audit

Confirmed:
- Public landing header has Home/Modules/About-style navigation
- `/sign-in` redirects to `/login`
- protected dashboard and `/users` use route protection
- `/users` redirects regular users to `/dashboard`

Not observable:
- ERP sidebar
- sidebar order
- breadcrumbs
- module active states
- dashboard-to-module navigation
- return-to-previous behavior

The only authenticated navigation visible in source is a direct link from Dashboard to `/users` for approval management. It does not identify role or provide a sidebar.

## 6. What works well

1. `npm run typecheck`, `npm run lint`, and `npm run build` all pass.
2. Public routes use semantic page landmarks and visible page headings.
3. Auth inputs have persistent visible labels and many inputs are associated with `label` elements.
4. Password Show/Hide provides an explicit `aria-label`.
5. Auth register and login server states use `role="alert"` or `role="status"` in meaningful cases.
6. Protected routes use server-side approved-user and role checks.
7. The app has `prefers-reduced-motion` handling.
8. Existing documentation is specific about roles, soft delete, and component behavior.

## 7. Release decisions

**Release readiness:** Not ready for the whole ERP release.

Reasons:
- only landing/auth/user-approval surfaces are implemented in the checked app
- the Customer-to-Audit module scope is not present
- registration flow conflicts with approved Task 2 behavior
- keyboard/focus/contrast issues remain open in auth
- role, responsive, and hands-on evidence is incomplete
