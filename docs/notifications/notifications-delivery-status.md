# Notification Delivery Status

**Scope:** Email delivery tracking, retry behavior, and administrator alerts

**Related PRs:** Notification gap analysis, email templates, app designs, and developer specification

## 1. Status lifecycle

Every notification delivery record uses one of these statuses:

| Status | Meaning | User-visible label |
|---|---|---|
| Pending | The email is queued or being sent | Pending |
| Sent | The provider accepted the email | Sent |
| Failed | Temporary delivery or provider failure | Failed |
| Bounced | The recipient provider rejected the email | Bounced |

Status is a delivery record, not the notification's read status. A Sent email can still be unread; a read in-app notification can have no email delivery record.

## 2. Delivery tracking screen

Admin/Superadmin delivery monitoring columns:

- Notification
- Recipient
- Channel
- Status
- Attempts
- Last attempt
- Next retry
- Action

Required actions:
- **Retry** for eligible Failed or Bounced records
- **View notification**
- **View recipient account**, if the viewer has account access

Do not expose:
- provider tokens
- raw recipient secrets
- full email-provider payloads
- internal rejection reasons beyond safe operational copy

## 3. Retry policy

ASSUMPTION:

- Pending: retry after 1 minute
- Failed: retry after 5, 15, and 60 minutes
- Maximum automatic attempts: 3
- Bounced: no automatic retry unless the recipient email is corrected and verified

A manual Retry is available only for:
- Failed
- Bounced after the recipient address is verified or corrected

Mandatory account/security emails should retry longer than optional notifications. The exact retry schedule is an open question.

## 4. Repeated-failure alert

After 3 failed delivery attempts:

1. Change the delivery record to Failed.
2. Stop automatic retries.
3. Mark the notification for administrator review.
4. Send an in-app alert to Admin/Superadmin:
   - `Email delivery failed`
   - recipient/account identity
   - notification type
   - number of attempts
   - safe failure category
   - `View delivery`
5. Do not send the failed recipient's password, token, or protected notification content.

The repeated-failure alert is mandatory for Admin/Superadmin. It must not be disabled by notification preferences.

## 5. State designs

### Pending

- Status label: `Pending`
- Icon: clock
- Copy: `The notification is waiting to be delivered.`
- Action: none, or `View notification`

### Sent

- Status label: `Sent`
- Icon: check
- Copy: `The email provider accepted the message.`
- Action: `View notification`

### Failed

- Status label: `Failed`
- Icon: warning
- Copy: `Delivery failed. Automatic retry is available.`
- Action: `Retry` only when attempts remain or the policy allows

### Bounced

- Status label: `Bounced`
- Icon: warning
- Copy: `The recipient email address was rejected. Verify or update the address.`
- Action: `Update recipient` or `View account`

### Repeated failure

- Status label: `Attention required`
- Copy: `This email failed 3 times. Review the delivery before retrying.`
- Action: `View delivery`

## 6. Admin repeated-failure confirmation

Manual Retry may require confirmation:

Title:

`Retry this email delivery?`

Body:

`Retry {{notification_type}} for {{recipient}}? Review the recipient address before resending.`

Buttons:

- Cancel
- Retry delivery

Do not offer unlimited retries.

## 7. Microcopy

| Context | Text |
|---|---|
| Pending | `Delivery is pending.` |
| Sent | `Email sent successfully.` |
| Failed | `Email delivery failed. We will retry according to policy.` |
| Bounced | `The recipient email address bounced. Verify or update it.` |
| Retry started | `Delivery retry started.` |
| Retry limit | `Automatic retries are complete. Review this delivery.` |
| Admin alert | `Email delivery failed after 3 attempts.` |
| Retry success | `The delivery retry is pending.` |

## 8. Accessibility

- Status uses icon plus visible text.
- Status and retry actions are keyboard accessible.
- Retry progress is announced in a polite live region.
- Confirmation modal traps focus and returns focus to the retry button.
- Bounced/failed copy is associated with the delivery row or detail panel.
- No status relies on red/green alone.

## 9. Role visibility

| Role | Delivery status |
|---|---|
| Superadmin | View/retry delivery if delivery-right granted |
| Admin | View/retry delivery if delivery-right granted |
| User | No delivery administration access |

The affected user can receive delivery failure information only if it does not expose administrative details.

## 10. Data fields

Suggested fields:

```ts
type NotificationDelivery = {
  id: string;
  notificationId: string;
  recipientEmail: string;
  channel: "email";
  status: "pending" | "sent" | "failed" | "bounced";
  attemptCount: number;
  lastAttemptAt?: string;
  nextRetryAt?: string;
  lastProviderErrorCategory?: "temporary" | "bounced" | "configuration";
  createdAt: string;
};
```

Do not store raw provider secrets or full provider request payloads in client-visible data.

## 11. Acceptance checks

- Sent, Failed, Bounced, and Pending states are visible with text and icons.
- Failed automatically retries according to policy.
- Bounced does not retry automatically.
- 3 failed attempts creates an Admin/Superadmin in-app alert.
- Repeated-failure alert is mandatory and not preference-controlled.
- Retry cannot be unlimited.
- Recipient address can be verified or updated before retry.
- Retry modal uses safe initial focus and returns focus after close.
- Regular User cannot view provider delivery administration.

## 12. Open questions

1. Which email provider exposes delivery/bounce webhooks?
2. Exact retry intervals and maximum attempts
3. Whether users with delivery rights can see recipient email addresses
4. Whether Bounced status requires account email verification or an updated address
5. Whether repeated-failure alerts also send email
6. Retention period for delivery history
