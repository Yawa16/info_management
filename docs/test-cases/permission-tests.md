# Customer and Product Permission Test Cases

## Scope and evidence

These cases are based on the Customer and Product permission implementation reviewed at PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`. The PR base, `main`, does not yet include these Sprint 2 modules, so the cases have not been executed against the base branch. All cases below are **Not yet executed**.

The implementation defines individual rights for Customer and Product add, edit, delete, and price add/edit/delete actions. Regular Users require the matching right; Admin and Superadmin roles bypass individual rights checks. Customer and Product pages require at least one right in that module. The current-price fields are displayed to any user who can access the module; there is no separate `price_view` right in the reviewed implementation. Denied pages redirect to `/no-access`; denied server actions return an error result and should not write data.

## Permission matrix

| Module/action | Regular User right code | Expected UI for User without right | Expected server-side result without right | Admin/Superadmin |
|---|---|---|---|---|
| Customer module view | Any `CUSTOMER_*` right | `/customers` is unavailable; navigation omits the module | Page guard redirects to `/no-access` | Allowed |
| Customer Add | `CUSTOMER_ADD` | Add Customer form/button hidden | Error: no permission to save customer; no insert | Allowed |
| Customer Edit | `CUSTOMER_EDIT` | Edit control hidden | Error: no permission to save customer; no update | Allowed |
| Customer Delete | `CUSTOMER_DELETE` | Delete control hidden | Error: no permission to delete customer; no status change | Allowed, subject to active-sales constraint |
| Customer Price Add | `CUSTOMER_PRICE_ADD` | Add-price control hidden | Error: no permission to add customer prices; no price row written | Allowed |
| Customer Price Edit | `CUSTOMER_PRICE_EDIT` | Edit-price control hidden | Error: no permission to edit customer prices; no price row changed | Allowed |
| Customer Price Delete | `CUSTOMER_PRICE_DELETE` | Delete-price control hidden | Error: no permission to delete customer prices; no price row changed | Allowed |
| Product module view | Any `PRODUCT_*` right | `/products` is unavailable; navigation omits the module | Page guard redirects to `/no-access` | Allowed |
| Product Add | `PRODUCT_ADD` | Add Product form/button hidden | Error: no permission to add products; no insert | Allowed |
| Product Edit | `PRODUCT_EDIT` | Edit control hidden | Error: no permission to edit products; no update | Allowed |
| Product Delete | `PRODUCT_DELETE` | Delete control hidden | Error: no permission to delete products; no status change | Allowed, subject to active-sales constraint |
| Product Price Add | `PRODUCT_PRICE_ADD` | Add-price control hidden | Error: no permission to add prices; no price row written | Allowed |
| Product Price Edit | `PRODUCT_PRICE_EDIT` | Edit-price control hidden | Error: no permission to edit prices; no price row changed | Allowed |
| Product Price Delete | `PRODUCT_PRICE_DELETE` | Delete-price control hidden | Error: no permission to delete prices; no price row changed | Allowed |
| Customer price view | Any `CUSTOMER_*` right permitting module entry | Current customer product prices remain visible; no separate price-view control exists | Read only; verify a user lacking price mutation rights cannot write prices | Allowed |
| Product price view | Any `PRODUCT_*` right permitting module entry | Current product price remains visible; no separate price-view control exists | Read only; verify a user lacking price mutation rights cannot write prices | Allowed |
| Customer restore | Admin or Superadmin role | Restore control hidden | Error: only Admin/Superadmin can restore | Allowed |
| Product restore | Admin or Superadmin role | Restore control hidden | Error: only Admin/Superadmin can restore | Allowed |

## Test cases

| ID | Description | Preconditions | Steps | Expected Result | Actual Result | Status |
|---|---|---|---|---|---|---|
| S2-TST-04-01 | Customer module access with a Customer right | Active, approved regular User has any one Customer right | Sign in as User and open `/customers` | Page loads; only actions represented by assigned rights are available | Not yet executed | Not yet executed |
| S2-TST-04-02 | Deny Customer module access without Customer rights | Active, approved regular User has no Customer rights | Open `/customers` directly and inspect navigation | Redirect to `/no-access`; Customer module is not offered in navigation | Not yet executed | Not yet executed |
| S2-TST-04-03 | Customer Add allowed and denied | Two regular Users: one with `CUSTOMER_ADD`, one without; no other rights that mask the result | Check Add Customer control for both; submit valid form as each; inspect returned action result and database | Right holder can add; unprivileged user sees no control and direct action returns a permission error without inserting a row | Not yet executed | Not yet executed |
| S2-TST-04-04 | Customer Edit allowed and denied | Existing active customer; two regular Users differing only by `CUSTOMER_EDIT` | Check Edit control; submit a valid edit as each; compare action result and stored customer | Right holder can edit; unprivileged user has no control and receives a permission error; data remains unchanged for denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-05 | Customer Delete allowed and denied | Existing customer without active sales; two regular Users differing only by `CUSTOMER_DELETE` | Check Delete control; attempt delete as each; inspect action result and customer status | Right holder can soft-delete; unprivileged user has no control and receives a permission error; customer remains active after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-06 | Customer price add allowed and denied | Active customer and product; two regular Users differing only by `CUSTOMER_PRICE_ADD` | Check Add Price control; submit valid price as each; inspect result and history | Right holder can add; unprivileged user has no control and receives a permission error; no price is added by denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-07 | Customer price edit allowed and denied | Existing customer-product price; two regular Users differing only by `CUSTOMER_PRICE_EDIT` | Check Edit Price control; submit valid edit as each; inspect result and history | Right holder can edit; unprivileged user has no control and receives a permission error; price remains unchanged after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-08 | Customer price delete allowed and denied | Existing customer-product price; two regular Users differing only by `CUSTOMER_PRICE_DELETE` | Check Delete Price control; attempt delete as each; inspect result and history | Right holder can delete; unprivileged user has no control and receives a permission error; price remains unchanged after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-09 | Product module access with a Product right | Active, approved regular User has any one Product right | Sign in as User and open `/products` | Page loads; only actions represented by assigned rights are available | Not yet executed | Not yet executed |
| S2-TST-04-10 | Deny Product module access without Product rights | Active, approved regular User has no Product rights | Open `/products` directly and inspect navigation | Redirect to `/no-access`; Product module is not offered in navigation | Not yet executed | Not yet executed |
| S2-TST-04-11 | Product Add allowed and denied | Two regular Users: one with `PRODUCT_ADD`, one without | Check Add Product control; submit valid form as each; inspect result and database | Right holder can add; unprivileged user sees no control and direct action returns a permission error without inserting a row | Not yet executed | Not yet executed |
| S2-TST-04-12 | Product Edit allowed and denied | Existing active product; two regular Users differing only by `PRODUCT_EDIT` | Check Edit control; submit a valid edit as each; inspect result and stored product | Right holder can edit; unprivileged user has no control and receives a permission error; product remains unchanged after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-13 | Product Delete allowed and denied | Existing product without active sales; two regular Users differing only by `PRODUCT_DELETE` | Check Delete control; attempt delete as each; inspect result and product status | Right holder can soft-delete; unprivileged user has no control and receives a permission error; product remains active after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-14 | Product price add allowed and denied | Active product; two regular Users differing only by `PRODUCT_PRICE_ADD` | Check Add Price control; submit valid price as each; inspect result and history | Right holder can add; unprivileged user has no control and receives a permission error; no price is added by denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-15 | Product price edit allowed and denied | Product has a current price; two regular Users differing only by `PRODUCT_PRICE_EDIT` | Check Edit Price control; submit valid edit as each; inspect result and history | Right holder can edit; unprivileged user has no control and receives a permission error; price remains unchanged after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-16 | Product price delete allowed and denied | Product has a current price; two regular Users differing only by `PRODUCT_PRICE_DELETE` | Check Delete Price control; attempt delete as each; inspect result and history | Right holder can delete; unprivileged user has no control and receives a permission error; price remains unchanged after denied attempt | Not yet executed | Not yet executed |
| S2-TST-04-17 | Customer prices are readable without price-mutation rights | Regular User has a Customer right but none of the three Customer price mutation rights; at least one current customer price exists | Open `/customers` and inspect the Current Prices column and available controls | Current price is visible; Add/Edit/Delete price controls are absent | Not yet executed | Not yet executed |
| S2-TST-04-18 | Product current price is readable without price-mutation rights | Regular User has a Product right but none of the three Product price mutation rights; product has a current price | Open `/products` and inspect Current Price and available controls | Current price is visible; Add/Edit/Delete price controls are absent | Not yet executed | Not yet executed |
| S2-TST-04-19 | Admin and Superadmin bypass individual action rights | Active Admin and Superadmin accounts; test customer/product records available | With each role, open both modules and exercise Add/Edit/Delete and price actions without assigning individual rights | All listed action controls are available and actions succeed, subject to validation and active-child constraints | Not yet executed | Not yet executed |
| S2-TST-04-20 | Restore is restricted to Admin and Superadmin | Inactive Customer and Product; regular User and manager accounts available | As regular User, inspect inactive records and attempt restore directly; repeat as Admin/Superadmin | Regular User cannot restore (no control and permission error); Admin/Superadmin can restore | Not yet executed | Not yet executed |
| S2-TST-04-21 | Revoked right is enforced on the next action | Regular User initially has an action right and can load its control; manager revokes that right | Reload the page, then also attempt the server action directly using stale UI state | Control disappears after reload; direct action is denied and does not change data | Not yet executed | Not yet executed |

## Execution record

- Source reviewed: PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`.
- Rights and role behavior were inspected in the authorization helpers, Customer/Product pages, server actions, and migration-defined right codes.
- Automated permission tests were not run as part of this document task. The page and action cases require active test accounts and an authorized database environment; all are **Not yet executed**.
