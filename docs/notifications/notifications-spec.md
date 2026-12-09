# Notification and Account Security — Developer Specification

**Scope:** Registration, approval, recovery, notifications, sessions, and audit-adjacent activity

**Design:** [notifications-designs.html](./notifications-designs.html)

**Gap analysis:** [notifications-gap-analysis.md](./notifications-gap-analysis.md)

**Email templates:** [email-templates/](./email-templates/)

## 1. Requirements and assumptions

### Assumptions

- Activation links expire after 24 hours.
- Password reset links expire after 30 minutes.
- Resend cooldown is 45 seconds.
- Maximum resend attempts is 3 in 15 minutes.
- After the limit is reached, show support/contact help and do not reveal whether the email exists.
- Device, browser, approximate location, and session tracking require a provider or data model not confirmed in the reference.
- Notification storage and unread counts require a database table or event stream.
- Email delivery provider, sender domain, and unsubscribe infrastructure are not confirmed.
- Routine-digest frequency is 24 hours.
- Overdue and aging rules require Sales/Payment confirmation.
- The app is not to store raw tokens or passwords in notification/audit text.

### Security rules

- Public registration/reset messages must not confirm account existence.
- Every activation/reset email uses a single-use, expiring token.
- Use a server-generated random token stored only as a hash where possible.
- Email links must use HTTPS and the configured site URL.
- Rejected/blocked reasons must be omitted from email copy.
- Salary, refund, balance, and internal administrator details must follow existing view rights.
- Mandatory messages cannot be disabled.

## 2. Notification delivery contract

Suggested framework-neutral event shape:

```ts
type NotificationEvent = {
  id: string;
  eventType:
    | "registration_received"
    | "account_approved"
    | "registration_rejected"
    | "account_blocked"
    | "password_reset"
    | "password_changed"
    | "email_changed"
    | "unusual_sign_in"
    | "new_registration"
    | "payment_recorded"
    | "sale_restored"
    | "permission_changed";
  recipients: string[];
  channel: "email" | "in_app" | "both";
  mandatory: boolean;
  title: string;
  body: string;
  link?: string;
  recordType?: string;
  recordId?: string;
  createdAt: string;
  readAt?: string | null;
};
```

Rules:
- Do not notify the actor for routine events unless security or confirmation requires it.
- Deduplicate approval requests by request ID and recipient.
- Mark an approval action before sending the already-handled state to other admins.
- Store route/record metadata separately from visible text.
- Filter in-app recipient data by server authorization.

## 3. Email templates

HTML email width: 600px.

Every HTML email must include:
- clear subject and one headline
- one primary button
- copy-paste fallback link
- explicit expiry for links
- what to do if the recipient did not request it
- support contact
- real text, not text inside an image
- 44px minimum button height
- normal text contrast of at least 4.5:1
- plain-text fallback

Files:
- `01-registration-received`
- `02-account-approved`
- `03-registration-rejected`
- `04-account-blocked`
- `05-password-reset`
- `06-password-changed`
- `07-email-changed`
- `08-unusual-sign-in`
- `09-admin-new-registration`
- `10-admin-already-handled`
- `11-payment-recorded`

Template requirements:
- `09-admin-new-registration` must label Approve/Reject actions as review
  actions, use `{{approve_review_url}}` and `{{reject_review_url}}`, and link
  only to the authenticated review page.
- Email templates must not include GET action URLs or state-changing tokens.
- The fallback link must lead to the same review page contract and must not
  bypass authentication or confirmation.

## 4. Microcopy table

| Context | Subject/headline | Body | Button | Error/toast |
|---|---|---|---|---|
| Registration received | `Registration received` | `We received your registration request for {{email}}.` | `View registration status` | `We couldn’t send the confirmation email.` |
| Approval pending | `Waiting for approval` | `An Admin or Superadmin must approve the account before you can sign in.` | `Check registration status` | `Your account is waiting for approval.` |
| Approved | `Your account is approved` | `Set your password to activate and sign in.` | `Set password` | `Account activated successfully.` |
| Rejected | `Registration not approved` | `The registration request was not approved.` | `Contact support` | `This request was already handled.` |
| Blocked | `Account access blocked` | `Your account access is currently blocked.` | `Contact support` | `Contact an administrator for help.` |
| Password reset | `Reset your password` | `This link expires in 30 minutes.` | `Reset password` | `If an account exists, a reset link was sent.` |
| Reset email checked | `Check your email` | `If an account exists for that email, a reset link was sent.` | `Email not arrived?` | `Too many resend attempts. Contact support.` |
| Password changed | `Password changed` | `The password was changed on {{changed_at}}.` | `Review security` | `Password changed successfully.` |
| Email changed | `Email address changed` | `The sign-in email changed on {{changed_at}}.` | `Review security` | `Email address updated. Verify the new email.` |
| Unusual sign-in | `New sign-in detected` | `A sign-in was detected on {{device}} at {{approximate_location}}.` | `Review sign-in` | `We could not confirm this sign-in.` |
| New request, admin | `New registration request` | Includes name, email, and requested date. | `Review and approve` / `Review and reject` | `Request approved.` / `Request rejected.` |
| Already handled | `This request was already handled` | `Another administrator already completed this action.` | `View pending requests` | `No duplicate action is needed.` |
| Session warning | `You will be signed out in 60 seconds` | `Choose Stay signed in to continue where you were.` | `Stay signed in` / `Sign out now` | `Session extended.` / `Signed out.` |
| Session expired | `Your session expired` | `Sign in again to return to the page you were viewing.` | `Sign in` | `We couldn’t restore the previous page.` |
| Notification settings | `Notification settings` | Separate optional and mandatory groups. | `Save changes` | `Notification preferences updated.` |
| Mandatory notice | `Mandatory notification` | `This notification cannot be turned off.` | `Learn why` | N/A |

Tone:
- calm
- clear
- specific
- no blame
- no uncertainty if the server does not know

## 5. Resend and recovery rules

Flow:
1. Show privacy-safe success.
2. Start 45-second cooldown.
3. Disable Resend during cooldown.
4. Show remaining time.
5. Allow at most 3 resend attempts per 15 minutes.
6. At limit, hide Repeat Resend and show Contact Support.
7. Re-enable only after server-side window expires or support resolves the issue.

Link states:
- valid
- expired
- already used
- invalid
- blocked account

Expired:
- do not expose whether the target account exists in the public UI
- show `Request a new link`
- preserve support contact

## 6. Notification center

Filters:
- All
- Unread
- Security
- Approvals
- Transactions

Behavior:
- mark one read on open
- mark all read by filter scope or entire account, explicitly label scope
- unread count in bell
- unread rows use text, not red/saturated background only
- Load more or pagination
- full page and dropdown use the same event components
- routine events may be grouped/digested
- open link can navigate directly to a record or audit event

## 7. Pending approvals

Server checks:
- only Admin/Superadmin
- request must be pending
- approve and reject actions are atomic
- second action receives already-handled response
- actor cannot approve their own request if a rule prohibits it

### Email link and state-change contract

The Approve/Reject links in `email-templates/09-admin-new-registration.*`
must use `{{approve_review_url}}` and `{{reject_review_url}}` to open an
authenticated, authorized review page. They are not action URLs.

- A GET request, including an email scanner or link preview, must never change
  the request state or send an approval/rejection email.
- The review page shows the applicant identity, current request status, and
  the selected decision before asking for confirmation.
- The state change requires a separate, explicit CSRF-protected POST. Do not
  put a CSRF token or a state-changing token in the email URL.
- Before applying the decision, the server rechecks authorization and that the
  request is still pending; apply the change atomically and make retries safe.
- If another administrator has already handled the request, show the
  already-handled state and do not send a duplicate approval or rejection
  email.
- Send the corresponding user email only after the state change succeeds.
- Rejection email copy must remain generic and must not disclose internal
  administrator reasons.

Confirmation states:
- Approval title: `Approve {{applicant_name}}?`; show the applicant email and
  state that approval sends one activation email.
- Rejection title: `Reject {{applicant_name}}?`; show the applicant email and
  state that the user receives a generic notice without an internal reason.
- In both dialogs, no change occurs before the explicit final action.
- `Cancel` receives initial focus; Escape cancels; focus stays within the
  dialog and returns to the triggering control when it closes.
- Already-handled requests show a non-actionable status and a link back to the
  pending-requests list.

## 8. Account security

Session record fields:

```ts
type ActiveSession = {
  id: string;
  deviceLabel: string;
  browser: string;
  operatingSystem: string;
  approximateLocation?: string;
  lastActiveAt: string;
  isCurrent: boolean;
};
```

Actions:
- sign out this device
- sign out all other devices

Sign-out confirmation:
- title: `Sign out all other devices?`
- body names the number and device/browser labels of sessions that will end;
  for example: `You will remain signed in on this device. Safari on iPhone
  will be signed out.`
- destructive button identifies the affected count, such as
  `Sign out 1 other device`
- `Cancel` receives initial focus; Escape cancels; focus stays within the
  dialog and returns to the triggering control when it closes
- no session is revoked until the user activates the explicit destructive
  action
- show success toast and refresh session list

Last login:
- date/time
- device
- browser
- approximate location
- no exact address or public IP

## 9. Session timeout

Assumption:
- warning begins 60 seconds before automatic logout
- warning refreshes once per session only, unless policy says otherwise

Actions:
- `Stay signed in`
- `Sign out now`

On successful extension:
- dismiss modal
- announce `Session extended`
- reset warning timer

On logout:
- return to sign in
- show `Your session expired`
- preserve intended route if safe
- do not restore admin-only routes after auth denial

## 10. Notification settings

Mandatory:
- security
- approval/account status
- password reset
- account status

Mandatory UI:
- lock icon
- short reason
- not visually disabled or mistaken for an action

Optional:
- routine activity
- transaction notifications
- overdue reminders
- report exports
- daily digest

Permissions:
- hide optional categories the user cannot receive
- show state text, not color only
- save against server authorization

## 11. Role visibility

| Area | Superadmin | Admin | User |
|---|---|---|---|
| Own notification center | Yes | Yes | Yes |
| Mandatory security notifications | Yes | Yes | Yes |
| Pending approvals | Yes | Yes | No |
| Approve/reject | If approval right | If approval right | No |
| Active sessions | Own account | Own account | Own account |
| Sign out other devices | Own account | Own account | Own account |
| Audit/activity notifications | If audit/view right | If audit/view right | No by default |
| Salary/price notifications | If salary/right | If salary/right | No |
| Balance/transaction notifications | If module right | If module right | If module right |
| Notification settings | Own settings | Own settings | Own settings |

## 12. Accessibility

Email:
- real text
- alt text for informational images
- no text inside images
- 44px button height
- 4.5:1 normal text contrast

Application:
- notification bell has accessible name and unread count
- list items use readable headings and links
- mark read controls are labelled
- filter tablist uses `tablist`, `tab`, and associated panel
- modal focus trap, Escape, and opener focus return
- Cancel is initial focus for destructive sign-out confirmation
- toast live region is polite
- error text is linked to fields with `aria-describedby`
- status text and icon accompany all state colors
- 560px layouts avoid horizontal page overflow
- 40-44px controls

## 13. Reuse and new components

Reuse:
- existing AuthLayout and AuthForm patterns
- design-system buttons, inputs, status badges, tabs, tables
- confirmation modal
- toast/alert
- empty/loading/error states
- soft-delete and audit stamp patterns

New:
- notification bell badge
- notification dropdown
- notification list item
- filter chip/tab strip
- pending approval card
- active session row
- session timeout modal
- mandatory notification lock row
- notification preference toggle
- resend cooldown control
- security event row

## 14. Open questions for the professor/developer

1. Which email provider and sender domain are approved?
2. Are activation and reset expiry times 24 hours and 30 minutes?
3. What is the resend attempt limit and support threshold?
4. Where and how are sessions and device metadata stored?
5. How is unusual sign-in detected and what location precision is permitted?
6. Should approval notifications go to all admins or only assigned approvers?
7. How are duplicate approval emails prevented and retried safely?
8. Which routine events are email, in-app, or grouped digest?
9. What overdue threshold and cadence apply?
10. Can regular Users receive transaction notifications?
11. How long are notification, security event, and audit records retained?
12. Should report export notifications include completion and failure states?
13. Are inactive or restored records permitted to generate notifications for regular users?

## 15. Out of scope

- SMS and push notifications
- third-party social sign-in notification customization
- refund or credit implementation
- real-time WebSocket delivery implementation
- geolocation beyond approximate location
- marketing and newsletter preferences
- permanent deletion of security/audit events
- antivirus/device-trust scoring

## 16. Summary

This specification defines account emails, in-app notifications, pending approvals, activation/recovery, session security, notification settings, privacy, roles, states, and developer contracts.

No application code or earlier design files are changed. Implementation must confirm provider, expiry, resend, session, and audit dependencies before production use.
