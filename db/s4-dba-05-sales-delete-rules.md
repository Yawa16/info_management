# S4-DBA-05: Sales delete and restore rules

## Intended behavior

Sales deletion is a soft delete of the sale header only. The sale row stays in
`public.sales` and changes to `Inactive` (or `is_deleted = true` on the legacy
schema). Active SalesDetail lines and Payments must first be soft-deleted;
the database rejects deleting a sale while active children remain. These
child rows are not physically deleted and their transaction keys remain
linked. Restoring the header does not reactivate children. Restore the sale
first, then separately restore only the detail lines and payments intended to
be active; previously inactive rows remain inactive.

The validated SalesDetail-to-Sales and Payment-to-Sales foreign keys use
`NO ACTION`/`RESTRICT`, never `CASCADE`. Database triggers enforce the
child-first delete and parent-first restore order, block physical `DELETE` and
`TRUNCATE` on Sales, SalesDetail, and Payment, and keep RLS enabled on all
three tables.

`public.change_sale_status(actor_id, trans_no, operation)` is the server-only
soft-delete/restore operation. Active users with `SALES_SALE_DELETE` and
managers may delete; only active admins and Superadmins may restore. The RPC
updates only the Sales header and sets the trusted audit actor. Clients cannot
execute the RPC directly or directly delete the history tables.

## Verification

Apply the migration only to the approved Development database. The verifier
uses a sale that already has active detail and payment rows, exercises delete,
restore, unauthorized operations, and blocked physical deletes, and rolls the
entire transaction back:

```powershell
npm run db:verify-s4-dba-05
npm run db:test-s4-dba-05-guard
```

The verifier requires an active manager and an active user without the
`SALES_SALE_DELETE` right in Development data. It does not create permanent
fixtures or alter Production.
