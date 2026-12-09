# Notification Email Template Behavior

## Admin approval and rejection links

The Approve and Reject links in `09-admin-new-registration.*` are review-page links only.

- The link must require authentication and authorization for Admin or Superadmin.
- The link must open a confirmation/review page.
- The page must show the applicant and request state.
- The approval or rejection action must require an explicit CSRF-protected POST.
- The action must never be performed by a GET request.
- Email scanners and link previews may fetch the review URL safely because no state change occurs.
- If another administrator already handled the request, show the already-handled state and do not send a duplicate approval email.

## Resend behavior

The password reset and account activation resend flows use this assumption until confirmed:

- 45-second cooldown after a resend
- maximum 3 resend attempts in 15 minutes
- privacy-safe success copy such as `If an account exists for that email, a message was sent`
- cooldown timer shown in the UI
- repeated-limit state directs the user to support
- invalid, expired, and already-used links show separate non-destructive states
- resend must not reveal whether an email is registered
- resend limits and cooldown state must be enforced by the server, not only by the UI
