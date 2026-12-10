# UI-UX-Task1 | S2-UIX-01 | Customer screen wireframes

Low-fidelity grayscale wireframes for review. These are documentation only;
they do not specify implementation code or brand styling.

> **Reference note:** `docs/reference/professor-index.html` was not present in
> the checked-out Task1 branch or repository when this was prepared. This
> draft follows the requirements and facts supplied in the ticket and uses
> adjacent Hope ERP UI/UX documentation where helpful. Confirm the open
> questions below against the professor reference before implementation.

## Source-of-truth relationship

[PR #106](https://github.com/Yawa16/info_management/pull/106) is the
canonical PR for the baseline S2-UIX-01 customer wireframe in
`docs/sprint-2-customer-wireframes.md`. This document is a detailed companion
for Task 1, not a competing baseline. The baseline document governs core fields,
permissions, and behavior; any differences here remain provisional until
approved. This Markdown file is the source for its visual HTML companion.

The following are working assumptions, not approved implementation decisions:
Customer No. is generated on Add; Customer Name and Payment Terms are
required; Restore uses the Delete Customer permission; and a restore writes
an EDITED stamp. Confirm each with the product owner/professor before
implementation.

## Screen 1 — Admin / Superadmin customer list

```text
+----------------------+---------------------------------------------------------------+
| HOPE [1]             | Customers [2] [Admin]                                          |
| Dashboard            | Manage customer records and payment terms.                    |
| Customers            | [Active 4] [Inactive 1] [All 5] [3] [Search customers...] [4]|
|                      | [+ Add Customer] [5]                                           |
| Products             |                                                               |
| Users                | Cust No [6] | Customer Name | Address | Pay Terms | Status | Stamp | Actions |
| Settings             | C-001       | Acme Corporation | — | Net 30 | Active [7] | CREATED · user1 · ... | Edit / Delete [8] |
|                      | C-002       | Globex Industries | — | Net 45 | Active | EDITED · user1 · ... | Edit / Delete |
|                      | C-003       | Initech LLC | — | COD | Active | CREATED · user2 · ... | Edit / Delete |
|                      | C-005       | Stark Enterprises | — | Net 15 | Active | CREATED · user1 · ... | Edit / Delete |
+----------------------+---------------------------------------------------------------+
```

Default view is **Active**. Admin and Superadmin see all seven columns,
status tabs with totals, and authorized row actions. The table shows four
active example customers; the separate Inactive view is Screen 5. Sample
addresses were not supplied, so the list shows `—`.

**Annotations**

1. Fixed left sidebar; Customers is selected.
2. Page title and current role badge.
3. Admin/Superadmin-only status tabs. Counts are totals, not search counts.
4. Search matches Customer No., Customer Name, Address, and Payment Terms.
5. Add Customer appears only with `customers.add`.
6. Seven columns: Customer No., Customer Name, Address, Payment Terms,
   Status, Stamp, Actions.
7. Status and latest audit stamp are read-only; inactive status is also
   indicated with text, not color alone.
8. Active rows show Edit and Delete only when each corresponding permission
   is granted.

## Screen 2 — Regular user list, permission variants

```text
USER WITH EDIT + DELETE RIGHTS                    USER WITHOUT EDIT/DELETE RIGHTS
Customers [User 1]                                Customers [User 1]
[Search customers...] [2]                         [Search customers...] [2]
Customer No. [3] | Customer Name | Address | Payment Terms | Actions
C-001 [3]        | Acme Corp.    | —       | Net 30        | [Edit] [Delete] [4]
C-002             | Globex Ind.   | —       | Net 45        | [Edit] [Delete]
Customer No. [3] | Customer Name | Address | Payment Terms | Actions
C-001             | Acme Corp.    | —       | Net 30        | — [5]
```

Both variants contain only Active rows and omit filter tabs, Status, and Stamp.
The first variant assumes `customers.edit` and `customers.delete`; the second
has neither, so the Actions cell displays `—`. Add Customer is independently
shown only when `customers.add` is granted.

**Annotations**

1. User role label; role alone does not grant any permission.
2. Search covers only visible, permitted Active customer records.
3. Four user columns: Customer No., Customer Name, Address, Payment Terms,
   plus Actions when applicable.
4. Edit/Delete controls are independently permission-gated; no unavailable
   button is rendered.
5. Show `—` when no row action is available.

## Screen 3 — Add Customer modal

```text
+---------------------------------------------+
| Add Customer [1]                    [Close] |
| Enter the customer's details.               |
| Customer Name * [2]                          |
| [Enter customer name______________________]  |
| Address [3]                                  |
| [Street address, unit, city, etc._________]  |
| Payment Terms * [4]                          |
| [Select payment terms                    v]  |
| Customer No. is assigned after saving [5].  |
|                      [Cancel] [Save] [6]     |
+---------------------------------------------+
```

**Annotations**

1. Modal title and Close control; close follows the unsaved-changes guard.
2. Customer Name is required and focused when the modal opens.
3. Address is optional.
4. Payment Terms is a required select.
5. Customer No. is system-generated; Status and Stamp are not form fields.
6. Cancel and Save remain available at the bottom of the modal.

## Screen 4 — Edit Customer modal

```text
+---------------------------------------------+
| Edit Customer [1]                    [Close 5] |
| Update the customer's details.               |
| Customer No. [2]                              |
| [C-001                                     ] |
| Customer Name * [3]                           |
| [Acme Corporation________________________]  |
| Address                                      |
| [Current address, if any_________________]  |
| Payment Terms *                              |
| [Net 30                                   v] |
|                      [Cancel] [Save] [4]     |
+---------------------------------------------+
```

**Annotations**

1. Edit title distinguishes the same form from Add.
2. Customer No. is prefilled and read-only.
3. Name, optional address, and payment terms are prefilled from the record.
4. Save updates the existing customer; Status and Stamp remain read-only list
   metadata.
5. Cancel/Close returns focus to the Edit action that opened the modal.

## Screen 5 — Admin / Superadmin Inactive tab

```text
Customers [Admin]
[Active 4] [Inactive 1*] [1] [All 5] [Search customers...] [Add Customer]
Customer No. | Customer Name | Address | Payment Terms | Status   | Stamp                     | Actions
C-004         | Umbrella Corp | —       | Prepaid       | Inactive [2] | DELETED · user1 · 2026-10-13 1:01 PM [3] | [Restore] [4]
```

**Annotations**

1. Inactive is the selected filter; counts stay at full status totals.
2. Inactive is visible as text and may also use a neutral shaded row.
3. The DELETED stamp identifies the latest soft-delete event.
4. Restore is the only row action shown for an inactive record and requires
   the applicable delete/restore permission.

## Screen 6 — Responsive customer list

The tablet wireframe targets approximately **900px**. The mobile wireframe
targets approximately **560px**. The professor reference's exact breakpoint
rules could not be verified because that file was unavailable.

```text
TABLET — 900px (ADMIN; table can scroll horizontally)
+------------------------------------------------------+
| [Menu] [2] Customers [Admin]             [+ Add]     |
| [Active 4] [Inactive 1] [All 5] [5]                   |
| [Search customers______________________________]      |
| Cust No [1] | Customer Name | Address | Pay Terms | ...  |
| C-001   | Acme Corp.    | —       | Net 30    | ...  |
| ...                                                    |
+------------------------------------------------------+

MOBILE — 560px (ADMIN; labeled cards)
+-----------------------------------------------+
| [Menu] [4] Customers [Admin]                 |
| [Active 4] [Inactive 1] [All 5] [3]          |
| [Search customers________________________]   |
| [+ Add Customer] [5]                         |
| +-------------------------------------------+ |
| | C-001 · Acme Corporation          [Active]| |
| | Address       —                           | |
| | Payment Terms Net 30                      | |
| | Stamp CREATED · user1 · 2026-10-13 ...    | |
| | [Edit] [Delete]                           | |
| +-------------------------------------------+ |
+-----------------------------------------------+
```

**Annotations**

1. At 900px, keep the seven-column semantic table and allow horizontal
   scrolling rather than compressing or dropping columns.
2. The menu control opens the responsive sidebar navigation.
3. At 560px, use labeled cards so each customer field remains readable.
4. Admin status and stamp remain visible on mobile; row actions stay visible
   and wrap if needed.
5. Tabs, search, Add, and row actions retain the same permission rules as
   Screen 1.

## User flow

```text
[Open Customers] -> [Search/filter] -> [Select customer] -> [Edit] -> [Save]
                           |                                  |
                           | no match                         +-> [Active list]
                           v
                    [Add Customer] -> [Save] -> [Active list]

[Active row] -> [Delete] -> [Confirm mark inactive] -> [Inactive tab]
                                                        |
                                                        v
                                              [Restore] -> [Active list]
```

Delete is a soft-delete action: it marks the customer Inactive and never
permanently erases the record.

## Field notes

| Field | Add / Edit | Placeholder or example | Length suggestion | Validation and message |
|---|---|---|---:|---|
| Customer No. | Generated on Add; read-only on Edit | `C-001` on Edit | N/A | Not editable or required from the user. |
| Customer Name | Required text input | `Enter customer name` / `Acme Corporation` | 100 characters | Trim whitespace. Required: `Enter a customer name.` Over limit: `Customer name must be 100 characters or fewer.` |
| Address | Optional text input | `Street address, unit, city, etc.` | 255 characters | Optional. Over limit: `Address must be 255 characters or fewer.` |
| Payment Terms | Required select | `Select payment terms` | N/A | Options: Net 15, Net 30, Net 45, COD, Prepaid. Required: `Select payment terms.` |
| Status / Stamp | List-only, Admin/Superadmin | Read-only text | N/A | Never editable in Add/Edit. |

Name/address limits are design suggestions only; confirm database/API limits.
Show inline errors beside the field, associate them accessibly, and retain
entered values after validation or server errors.

## Role visibility matrix

| Element / action | Superadmin | Admin | User |
|---|---|---|---|
| Customers page and permitted active records | Yes | Yes | Yes |
| Active / Inactive / All tabs | Yes | Yes | No |
| Status and Stamp columns | Yes | Yes | No |
| Inactive records / Restore | Yes, if authorized | Yes, if authorized | No |
| Add Customer | `customers.add` | `customers.add` | `customers.add` |
| Edit active customer | `customers.edit` | `customers.edit` | `customers.edit` |
| Delete active customer | `customers.delete` | `customers.delete` | `customers.delete` |
| Search | Visible records | Visible records | Permitted Active records only |

Roles do not implicitly grant customer permissions. Hide actions the viewer
cannot perform. Restore's exact permission mapping should be confirmed.
Admin and Superadmin intentionally share the same screen structure and
visibility rules; individual actions still depend on granted rights.

## Table and responsive behavior

- Provisional default sort: Customer No. ascending; confirm against the
  professor reference.
- Search is case-insensitive and covers Customer No., Customer Name, Address,
  and Payment Terms; it does not search Status or Stamp.
- At about 900px, retain the semantic table and horizontally scroll when
  needed. At about 560px, use labeled customer cards.
- Do not hide required data or rely on hover to reveal actions.
- Sample list rows use Acme Corporation, Globex Industries, Initech LLC,
  Umbrella Corp, and Stark Enterprises. Sample addresses are unavailable and
  shown as `—`.

## Keyboard and accessibility

- Tab order follows the visible page controls, then row actions in row order;
  omit controls hidden by role or permissions.
- When a modal opens, move focus to Customer Name and keep Tab/Shift+Tab
  within it.
- Escape closes a modal unless saving or an unsaved-changes confirmation
  must be handled.
- On close, return focus to the control that opened the modal.
- Use visible labels, semantic table headers, and text status labels. Associate
  field errors with inputs; do not rely on color alone.

## Open questions for developer / professor

1. Can the professor-index HTML be provided or restored at
   `docs/reference/professor-index.html` so exact `renderCustomers`,
   `customerModal`, sidebar, CSS tokens, and responsive breakpoints can be
   checked?
2. Are the proposed 100-character Customer Name and 255-character Address
   limits consistent with the schema and API?
3. What is the approved default sort, and are table rows paginated?
4. At 560px, should customer rows become cards or remain a horizontally
   scrollable table?
5. Does Restore require `customers.delete`, or is there a separate
   `customers.restore` permission? What stamp is written on restore?
6. Are payment-term choices exactly Net 15, Net 30, Net 45, COD, and Prepaid?
