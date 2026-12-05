import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

const source = fs.readFileSync(new URL("../lib/auth/rights-check.ts", import.meta.url), "utf8");
const js = ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText;
const exports = {};
vm.runInNewContext(js, {
  exports,
  require: (name) => {
    if (name === "./modules") {
      return {
        getModule: (key) => key === "products"
          ? { key: "products", rightPrefix: "PRODUCT", rightsModule: "PRODUCT" }
          : undefined,
      };
    }
    throw new Error(`Unexpected dependency: ${name}`);
  },
  console,
});
const { canAccessModule, loadAccessSnapshot } = exports;

test("permission snapshots ignore inactive rights", async () => {
  const queries = [];
  const rights = [
    { rights: { code: "PRODUCT_PRICE_ADD", status: "Active", mod: { code: "PRODUCT" } } },
    { rights: { code: "PRODUCT_PRICE_EDIT", status: "Inactive", mod: { code: "PRODUCT" } } },
  ];
  const client = {
    from(table) {
      const query = {
        select(selection) {
          queries.push({ table, selection });
          return query;
        },
        eq(column, value) {
          queries.push({ table, column, value });
          if (table === "profiles" || (table === "user_rights" && column === "user_id")) return query;
          return Promise.resolve({ data: rights, error: null });
        },
        maybeSingle: async () => ({
          data: { role: "user", approval_status: "active", is_blocked: false },
          error: null,
        }),
      };
      return query;
    },
  };

  const snapshot = await loadAccessSnapshot(client, "user-id");

  assert.deepEqual([...snapshot.rightCodes], ["PRODUCT_PRICE_ADD"]);
  assert.equal(canAccessModule(snapshot, "products", "price_add"), true);
  assert.equal(canAccessModule(snapshot, "products", "price_edit"), false);
  assert.ok(queries.some(({ table, column, value }) =>
    table === "user_rights" && column === "rights.status" && value === "Active"));
});
