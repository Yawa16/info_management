import assert from "node:assert/strict";
import test from "node:test";
import { auditListOptions, isValidAuditDate } from "../lib/audit/list.ts";

test("audit filters constrain action, page, and text inputs", () => {
  assert.deepEqual(auditListOptions({
    q: "  customer  ",
    table: " customer ",
    action: "EDITED",
    actor: " superadmin ",
    from: "2026-12-01",
    to: "2026-12-10",
    page: "2",
  }), {
    search: "customer",
    tableName: "customer",
    action: "EDITED",
    actor: "superadmin",
    from: "2026-12-01",
    to: "2026-12-10",
    page: 2,
    limit: 50,
  });

  const invalid = auditListOptions({ action: "DROP", page: "-1" });
  assert.equal(invalid.action, "");
  assert.equal(invalid.page, 1);
});

test("audit date validation rejects malformed and impossible dates", () => {
  assert.equal(isValidAuditDate(""), true);
  assert.equal(isValidAuditDate("2026-12-10"), true);
  assert.equal(isValidAuditDate("2026-02-30"), false);
  assert.equal(isValidAuditDate("12/10/2026"), false);
});
