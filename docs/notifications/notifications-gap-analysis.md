# Notification and Account Recovery — Gap Analysis

**Scope:** Sprint 4 notifications, account recovery, and session security

**Evidence baseline:** `lib/actions/auth.ts`, `components/AuthForm.tsx`, `app/(protected)/users/page.tsx`, `supabase/migrations/20261028170000_create_profiles_table.sql`, `supabase/migrations/20261101100000_add_login_access_flags.sql`, existing Sprint 2/3/4 design files.

## 1. Requirement gap matrix

| Requirement | Exists in reference or built app | Evidence | Priority | Notes |
|---|---|---|---|---|
| 1. Registration confirmation email | No | Registration is server-side in `lib/actions/auth.ts`; no post-registration email template or notification call is visible. | Must | Implement received message after a successful registration request. |
| 2. Account approved activation email | Partly | `app/set-password/page.tsx` and `mustChangePassword` exist in account access logic, but no approval-send/activation-link design or implementation is confirmed. | Must | Approval state exists; activation delivery is missing. |
| 3. Rejected or blocked notice | Partly | Built login distinguishes Pending and Blocked in `lib/actions/auth.ts`, and Admin/User approval exists in `/users`; no rejection/blocked email is confirmed. | Must | Add email and avoid sensitive administrator reasons. |
| 4. Password reset/change/security alerts | Partly | Reset request and update routes exist; reset response is privacy-safe. Password change and unusual-sign-in emails are not confirmed. | Must | Add reset/change/unusual-sign-in channels and active-session control. |
| 5. Pending-approval admin notice/dashboard | Partly | `/users` loads pending users and offers approval in `app/(protected)/users/page.tsx`; no email notification or duplicate-handled state is confirmed. | Must | In-app dashboard exists only partially; email and already-handled state are missing. |
| 6. Activity and audit notifications | No | No notification center or audit route is present in the checked app. | Should | Add role-gated in-app events and audit links. |
| 7. Transaction notifications | No | No Sales or Payment implementation is confirmed in `app/` or `components/`. | Should | Design now; delivery requires transaction modules. |
| 8. Session protection | Partly | Approved-user session checks exist. Timeout, session list, last login, and cross-device logout are not confirmed. | Must | Requires session/device storage or provider support. |
| 9. Accessibility/recovery | Partly | Reset request and invalid-link notice exist. Visible resend, cooldown, link-expired UI, repeated-failure support, and attempts limit are not confirmed. | Must | Extend recovery screens and server throttling. |
| 10. Notification settings | No | No notification preference model or settings page is confirmed. | Should | Separate mandatory security/approval mail from optional notifications. |

## 2. Existing behavior and evidence

- Registration collects name, email, and password in `components/AuthForm.tsx` and `lib/actions/auth.ts`.
- Registration action validates 8-128-character passwords and can return field errors.
- Login checks `pending`, `blocked`, `unavailable`, and approved access in `lib/actions/auth.ts`.
- Password reset uses a privacy-safe success message:
  > If an account exists for that email, a password reset link will be sent.
- `/users` is server-protected and only approved Admin/Superadmin roles may list pending users.
- Pending profiles can be approved through `ApproveUserForm`.
- Set-password flow exists for users with `mustChangePassword`.
- No notification table, notification center, email provider integration, session registry, or audit module was found.

## 3. Notification catalog

| Event | Receiver | Channel | Mandatory/optional | Trigger | Link expiry | Must not contain |
|---|---|---|---|---|---|---|
| Registration received | Applicant | Email | Mandatory | Registration request succeeds | N/A | Password, admin reason, account access status not confirmed |
| Account approved | Applicant | Email | Mandatory | Approved status committed | Activation: 24 hours (assumption) | Temporary password, full token, salary/payroll data |
| Registration rejected | Applicant | Email | Mandatory | Registration request rejected | N/A | Sensitive administrator notes or internal identity data |
| Account blocked | User | Email | Mandatory | Account status changed to blocked | N/A | Detailed administrator reason; disclose only that access is blocked |
| Password reset | Applicant | Email | Mandatory | User requests reset | 30 minutes (assumption) | Password, full token, registration status |
| Password changed | User | Email | Mandatory | Password successfully changed | N/A | Old/new password |
| Email changed | User, new email | Email | Mandatory | Email address changed and verified | Verification: 24 hours (assumption) | Password or full session token |
| Unusual sign-in | User | Email | Mandatory | Risk or unknown device/session rule | N/A | Full location precision, IP address, password |
| New registration request | Admin/Superadmin | Email | Mandatory | New pending request created | Approval action: no expiry (assumption) | Password or other sensitive applicant data |
| Registration already handled | Other admins | Email, in-app | Mandatory routine | Parallel admin opens handled request | N/A | Replace or expose previous administrator comment |
| Account blocked/restored | Admin/Superadmin | In-app, optional email | Optional | Status mutation succeeds | N/A | Full audit payload or sensitive notes |
| Record restored | Admin/Superadmin | In-app, optional email | Optional | Restore succeeds | N/A | Confidential record fields |
| Price/salary changed | Authorized Admin/Superadmin | In-app, optional email | Optional | Authorized mutation succeeds | N/A | Salary if the receiver lacks salary-view right |
| Report exported | Requesting authorized role | In-app, optional email | Optional | Export/print completes | N/A | Report data in notification preview |
| Permission changed | Admin/Superadmin and affected user if required | In-app, optional email | Optional | Rights mapping changes | N/A | Sensitive policy notes |
| Payment recorded | Authorized transaction viewer | In-app, optional email | Optional | Active payment is saved | N/A | Customer financial detail when unauthorized |
| Sale balance paid | Authorized customer/sales viewer | In-app, optional email | Optional | Active balance becomes zero | N/A | Full transaction if viewer lacks access |
| Sale inactive/restored | Authorized role | In-app, optional email | Optional | Sale status changes | N/A | Customer sensitive fields |
| Overdue reminder | Authorized finance/admin role | Email, in-app | Optional | Aging rule/overdue threshold passes | N/A | Full customer statement in email if policy forbids |

## 4. Privacy and volume rules

- Public registration and reset messages must not confirm whether an email exists.
- Email copy must use only non-sensitive identifiers and no password/token text.
- Mandatory security, approval, reset, and account-status messages cannot be disabled.
- Routine notifications should be grouped or digested.
- Do not notify the person who performed an action unless confirmation or security acknowledgement is required.
- Duplicate approval emails must use a deduplicated registration-request event and an already-handled state.

## 5. Assumptions

- Activation links expire in 24 hours.
- Password reset links expire in 30 minutes.
- Resend cooldown starts at 45 seconds.
- Attempt limits and support thresholds require product confirmation.
- Device, browser, location, session registry, notification storage, and email delivery are assumptions, not confirmed dependencies.
- Due-date/overdue rules are deferred to the Sales/Payment design.

## 6. Open questions

1. Which email provider and sender domain will be used?
2. How long should activation/reset links live?
3. How are rejection reasons stored without exposing sensitive details?
4. Can a rejected pending request restore/reapply?
5. Is one approval email per request or one digest per admin?
6. Which events use email versus in-app only?
7. How is an unusual sign-in detected and located?
8. What overdue threshold and reminder cadence apply?
9. How long are notification and audit events retained?
