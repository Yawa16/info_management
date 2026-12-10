import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { validateSaleDetailForm } from "../lib/sales/details.ts";

function form(transNo = "T-00000001", productCode = "P-00000001", quantity = "2.50") {
  const data = new FormData();
  data.set("transNo", transNo);
  data.set("productCode", productCode);
  data.set("quantity", quantity);
  return data;
}

test("sale detail validation rejects invalid keys and quantities", () => {
  assert.deepEqual(validateSaleDetailForm(form("bad")), { error: "Choose a valid sale transaction." });
  assert.deepEqual(validateSaleDetailForm(form("T-00000001", "../bad")), { error: "Choose a valid product." });
  assert.deepEqual(validateSaleDetailForm(form("T-00000001", "P-00000001", "0")), {
    error: "Enter a positive quantity with up to two decimal places.",
  });
  assert.deepEqual(validateSaleDetailForm(form()), {
    values: { transNo: "T-00000001", productCode: "P-00000001", quantity: 2.5 },
  });
});

function actionHarness(rightAction, allowed, rpcError = null) {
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
    "@/lib/sales/details": { validateSaleDetailForm },
    "@/lib/auth/rights-check": { isManagerRole: (role) => role === "admin" || role === "superadmin" },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({
        rpc: async (name, args) => {
          calls.push({ name, args });
          return { data: null, error: rpcError };
        },
      }),
    },
  };
  const source = fs.readFileSync(new URL("../lib/actions/sale-details.ts", import.meta.url), "utf8");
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
  return { exports, calls };
}

test("Add, Edit, and Delete each check their independent right", async () => {
  const add = actionHarness("sale_detail_add", false);
  assert.equal((await add.exports.addSaleDetail(form())).status, "error");
  assert.deepEqual(add.calls[0], { id: "actor-id", module: "sales", action: "sale_detail_add" });

  const edit = actionHarness("sale_detail_edit", false);
  assert.equal((await edit.exports.editSaleDetail("T-00000001", "P-00000001", form())).status, "error");
  assert.deepEqual(edit.calls[0], { id: "actor-id", module: "sales", action: "sale_detail_edit" });

  const remove = actionHarness("sale_detail_delete", false);
  assert.equal((await remove.exports.deleteSaleDetail("T-00000001", "P-00000001")).status, "error");
  assert.deepEqual(remove.calls[0], { id: "actor-id", module: "sales", action: "sale_detail_delete" });
});

test("authorized add and edit RPC calls contain only validated server inputs", async () => {
  const add = actionHarness("sale_detail_add", true);
  assert.deepEqual({ ...(await add.exports.addSaleDetail(form(" T-00000001 ", " P-00000001 ", " 2.50 "))) }, { status: "success" });
  const addRpc = add.calls.find((call) => call.name);
  assert.equal(addRpc.name, "add_sale_detail");
  assert.deepEqual({ ...addRpc.args }, {
    p_actor_id: "actor-id",
    p_trans_no: "T-00000001",
    p_prod_code: "P-00000001",
    p_quantity: 2.5,
  });

  const edit = actionHarness("sale_detail_edit", true);
  assert.deepEqual({ ...(await edit.exports.editSaleDetail("T-00000001", "P-00000001", form("T-00000001", "P-00000002", "3"))) }, { status: "success" });
  const editRpc = edit.calls.find((call) => call.name);
  assert.equal(editRpc.name, "edit_sale_detail");
  assert.deepEqual({ ...editRpc.args }, {
    p_actor_id: "actor-id",
    p_trans_no: "T-00000001",
    p_original_prod_code: "P-00000001",
    p_prod_code: "P-00000002",
    p_quantity: 3,
  });
});

test("RPC failures and invalid delete keys never report success", async () => {
  const add = actionHarness("sale_detail_add", true, { code: "P0001", message: "No active product price exists on the sale date." });
  const result = await add.exports.addSaleDetail(form());
  assert.equal(result.status, "error");
  assert.match(result.message, /sale date/i);

  const remove = actionHarness("sale_detail_delete", true);
  assert.equal((await remove.exports.deleteSaleDetail("bad", "P-00000001")).status, "error");
  assert.equal(remove.calls.some((call) => call.name), false);
});

test("manager-only detail restore calls the restore RPC only with valid keys", async () => {
  const restore = actionHarness("sale_detail_delete", true);
  assert.deepEqual({ ...(await restore.exports.restoreSaleDetail("T-00000001", "P-00000001")) }, { status: "success" });
  const rpc = restore.calls.find((call) => call.name);
  assert.equal(rpc.name, "restore_sale_detail");
  assert.deepEqual({ ...rpc.args }, {
    p_actor_id: "actor-id",
    p_trans_no: "T-00000001",
    p_prod_code: "P-00000001",
  });

  assert.equal((await restore.exports.restoreSaleDetail("bad", "P-00000001")).status, "error");
  assert.equal(restore.calls.some((call) => call.name === "restore_sale_detail" && call.args.p_trans_no === "bad"), false);
});
