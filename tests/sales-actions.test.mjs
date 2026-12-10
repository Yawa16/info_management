import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { validateSaleForm } from "../lib/sales/form.ts";

function form(saleDate = "2026-12-10", customerNumber = "C-001", employeeNumber = "E-001") {
  const data = new FormData();
  data.set("saleDate", saleDate);
  data.set("customerNumber", customerNumber);
  data.set("employeeNumber", employeeNumber);
  return data;
}

function actionHarness(allowed, { rpcError = null, transactionNumber = "T-00000001" } = {}) {
  const calls = [];
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" }, role: "admin" }) },
    "@/lib/auth/permissions": {
      hasRight: async (id, module, action) => {
        calls.push({ id, module, action });
        return allowed;
      },
    },
    "@/lib/sales/form": { validateSaleForm },
    "@/lib/auth/rights-check": { isManagerRole: (role) => role === "admin" || role === "superadmin" },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({
        rpc: async (name, args) => {
          calls.push({ name, args });
          return { data: transactionNumber, error: rpcError };
        },
      }),
    },
  };
  const source = fs.readFileSync(new URL("../lib/actions/sales.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (!(name in dependencies)) throw new Error(`Unexpected dependency: ${name}`);
      return dependencies[name];
    },
    console,
  });
  return { createSale: exports.createSale, changeSaleStatus: exports.changeSaleStatus, calls };
}

test("Sale Add right is checked before validating or submitting the request", async () => {
  const harness = actionHarness(false);
  const result = await harness.createSale(form("invalid", "", ""));

  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.deepEqual(harness.calls[0], { id: "actor-id", module: "sales", action: "sale_add" });
  assert.equal(harness.calls.some((call) => call.name), false);
});

test("sale validation requires a real date and valid customer and employee keys", () => {
  assert.deepEqual(validateSaleForm(form("2026-02-30")), { error: "Enter a valid sale date." });
  assert.deepEqual(validateSaleForm(form("2026-12-10", "../bad")), { error: "Choose a valid customer." });
  assert.deepEqual(validateSaleForm(form("2026-12-10", "C-001", " ")), { error: "Choose a valid employee." });
  assert.deepEqual(validateSaleForm(form()), {
    values: {
      saleDate: "2026-12-10",
      customerNumber: "C-001",
      employeeNumber: "E-001",
    },
  });
});

test("authorized sale creation calls the guarded RPC with validated fields", async () => {
  const harness = actionHarness(true);
  const result = await harness.createSale(form(" 2026-12-10 ", " C-001 ", " E-001 "));

  assert.deepEqual({ ...result }, { status: "success", transactionNumber: "T-00000001" });
  const rpc = harness.calls.find((call) => call.name);
  assert.equal(rpc.name, "create_sale_header");
  assert.deepEqual({ ...rpc.args }, {
    p_actor_id: "actor-id",
    p_sales_date: "2026-12-10",
    p_cust_no: "C-001",
    p_emp_no: "E-001",
  });
  assert.deepEqual(harness.calls.at(-1), { revalidate: "/sales" });
});

test("invalid forms and RPC failures never report sale creation success", async () => {
  const invalid = actionHarness(true);
  assert.equal((await invalid.createSale(form("not-a-date"))).status, "error");
  assert.equal(invalid.calls.some((call) => call.name), false);

  const failed = actionHarness(true, {
    rpcError: { code: "23503", message: "Customer not found or inactive." },
  });
  const result = await failed.createSale(form());
  assert.equal(result.status, "error");
  assert.match(result.message, /no longer active/);
  assert.equal(failed.calls.some((call) => call.revalidate), false);
});

test("sale delete and restore call independent server-guarded RPC operations", async () => {
  const remove = actionHarness(true);
  assert.deepEqual({ ...(await remove.changeSaleStatus("T-00000001", "delete")) }, { status: "success" });
  const deleteRpc = remove.calls.find((call) => call.name);
  assert.equal(deleteRpc.name, "change_sale_status");
  assert.deepEqual({ ...deleteRpc.args }, {
    p_actor_id: "actor-id",
    p_trans_no: "T-00000001",
    p_operation: "delete",
  });

  const restore = actionHarness(true);
  assert.deepEqual({ ...(await restore.changeSaleStatus("T-00000001", "restore")) }, { status: "success" });
  const restoreRpc = restore.calls.find((call) => call.name);
  assert.equal(restoreRpc.args.p_operation, "restore");
});
