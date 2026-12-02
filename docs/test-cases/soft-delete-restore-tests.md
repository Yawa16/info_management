# Soft Delete and Restore Test Cases

## Scope and evidence

These cases are based on the Customer and Product soft-delete behavior in the Sprint 2 implementation reviewed at PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`. The clean `main` branch used as the PR base does not yet contain that implementation. The cases below are therefore not executed against the base branch or a live database. The test scripts introduced with the reviewed implementation are not part of `main`; no automated tests are added to this branch.

The PR #131 mocked Product delete and restore suites passed (4/4 each). Those tests do not exercise the database migration or prove the active-child constraint. The complete `node --test` run had 44 passing and 7 failing tests; the failures are in customer action tests whose mock dependency map does not provide `@/lib/customers/price-form`. Manual and database cases remain **Not yet executed**.

## Test cases

| ID | Description | Preconditions | Steps | Expected Result | Actual Result | Status |
|---|---|---|---|---|---|---|
| S2-TST-03-01 | Soft-delete a customer without physically removing it | Customer exists and has no active sales; authorized user and migrated test database available | Record the customer's ID; invoke the normal delete action; query the row by ID in the test database | Row remains stored and is marked deleted/inactive according to the deployed schema; no hard delete occurs | Not yet executed | Not yet executed |
| S2-TST-03-02 | Hide deleted customers from normal lists | A customer has been soft-deleted | Open the default Customer list and search for the deleted customer's unique name/number | Deleted customer is absent from the normal list and search results | Not yet executed | Not yet executed |
| S2-TST-03-03 | Show deleted customers in the supported inactive filter | A customer has been soft-deleted; user can access status filters | Select the Inactive filter on the Customer list | Deleted/inactive customer appears in the inactive results, not as active | Not yet executed | Not yet executed |
| S2-TST-03-04 | Restore a deleted customer | A customer is deleted and the user has restore permission | Use the Customer restore action; reload the normal list | Customer is marked active and appears in the normal list again | Not yet executed | Not yet executed |
| S2-TST-03-05 | Block customer deletion with an active child sale | Customer has at least one active sales record; test fixtures and database migrations are applied | Attempt to delete the customer; inspect the response and both records | Delete is rejected with a clear error; customer remains active and the sale remains unchanged | Not yet executed | Not yet executed |
| S2-TST-03-06 | Permit customer deletion when its sales are inactive/deleted | Customer's related sales are all inactive/deleted according to the deployed rule | Attempt to delete the customer; query the customer and sales afterward | Delete is allowed; customer is soft-deleted and inactive sales remain intact | Not yet executed | Not yet executed |
| S2-TST-03-07 | Soft-delete a product without physically removing it | Product exists and has no active sales details; authorized user and migrated test database available | Record product ID; invoke product delete; query product by ID | Product row remains and is marked deleted; existing price-history rows are not cascaded away | Not yet executed | Not yet executed |
| S2-TST-03-08 | Hide deleted products from normal lists | A product has been soft-deleted | Open the default Product list and search for its unique name/code | Deleted product is absent from normal list and search results | Not yet executed | Not yet executed |
| S2-TST-03-09 | Restore a deleted product | Product is deleted; user has manager-level restore permission | Invoke restore; reload Product list and open the product | Product becomes active and is visible in the normal list | Not yet executed | Not yet executed |
| S2-TST-03-10 | Deny product restore to a user without manager permission | Product is deleted; signed-in user lacks manager-level restore permission | Attempt the restore action through the supported UI/API path | Request is denied; product remains deleted and the caller receives an authorization error | Not yet executed | Not yet executed |
| S2-TST-03-11 | Block product deletion with active sales-detail children | Product is referenced by at least one active sales detail; test migrations are applied | Attempt to delete the product; inspect response and query product/detail rows | Delete is rejected; product and active sales detail remain unchanged | Not yet executed | Not yet executed |
| S2-TST-03-12 | Permit product deletion after all sales details are inactive/removed | Product has no active sales-detail children | Attempt product deletion; query product and related records | Delete is allowed and soft-deletes the product; unrelated historical data is retained | Not yet executed | Not yet executed |
| S2-TST-03-13 | Preserve price history across product deletion and restoration | Product has one or more price-history rows and no active sales details | Record price-history rows; delete and restore product; query history before and after | The same history rows remain associated with the product; restoring does not create or alter price records | Not yet executed | Not yet executed |
| S2-TST-03-14 | Reject repeated or stale delete/restore requests safely | Product or customer has already completed the requested state transition | Repeat the same delete or restore request, including a request using stale UI state | No duplicate data changes occur; response accurately reports current state or a clear validation error | Not yet executed | Not yet executed |

## Execution record

- Source reviewed: PR #131 commit `7ef06dba51707c93554829b08d93858906e906c5`.
- Mocked Product delete tests: **4/4 passed**.
- Mocked Product restore tests: **4/4 passed**.
- Full source test run: **44 passed, 7 failed**; customer action test mocks are missing `@/lib/customers/price-form`.
- Database-backed active-child, persistence, list-visibility, and restore cases: **Not yet executed**. No configured test database or browser test account was available.
