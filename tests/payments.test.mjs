import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { paymentOptions, validatePaymentForm } from "../lib/sales/payments.ts";

function form(transNo = "T-00000001", receiptNumber = "OR-0000001", paymentDate = "2026-12-10", amount = "250.00") {
  const data = new FormData();
  data.set("transNo", transNo);
  data.set("receiptNumber", receiptNumber);
  data.set("paymentDate", paymentDate);
  data.set("amount", amount);
  return data;
}

test("payment validation rejects bad transaction, receipt, date, and amount", () => {
  assert.deepEqual(validatePaymentForm(form("bad")), { error: "Choose a valid sale transaction." });
  assert.deepEqual(validatePaymentForm(form("T-00000001", "receipt number")), {
    error: "Enter a valid official receipt number (up to 10 characters).",
  });
  assert.deepEqual(validatePaymentForm(form("T-00000001", "OR-0000001", "2026-02-30")), {
    error: "Enter a valid payment date.",
  });
  assert.deepEqual(validatePaymentForm(form("T-00000001", "OR-0000001", "2026-12-10", "0")), {
    error: "Payment amount must be between 0.01 and 99,999,999.99.",
  });
  assert.deepEqual(validatePaymentForm(form("T-00000001", "OR-0000001", "2026-12-10", "0.001")), {
    error: "Enter a positive amount with up to two decimal places.",
  });
});

test("valid payment form normalizes transaction and validates official receipt fields", () => {
  assert.deepEqual(validatePaymentForm(form(" t-00000001 ", " OR/2026-1 ", "2026-12-10", "0.01")), {
    values: {
      transNo: "T-00000001",
      receiptNumber: "OR/2026-1",
      paymentDate: "2026-12-10",
      amount: 0.01,
    },
  });
});

test("regular users are restricted to active payment history", () => {
  assert.deepEqual(paymentOptions(false, { status: "All" }), { status: "Active" });
  assert.deepEqual(paymentOptions(true, { status: "Inactive" }), { status: "Inactive" });
  assert.deepEqual(paymentOptions(true, { status: "All" }), { status: "All" });
});

function actionHarness(allowed, { rpcError = null } = {}) {
  const calls = [];
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": {
      hasRight: async (id, module, action) => {
        calls.push({ id, module, action });
        return allowed;
      },
    },
    "@/lib/sales/payments": { validatePaymentForm },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({
        rpc: async (name, args) => {
          calls.push({ name, args });
          return { data: null, error: rpcError };
        },
      }),
    },
  };
  const source = fs.readFileSync(new URL("../lib/actions/payments.ts", import.meta.url), "utf8");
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

test("Add Sale right is checked before invoking the payment RPC", async () => {
  const harness = actionHarness(false);
  const result = await harness.exports.recordSalePayment(form());

  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.deepEqual(harness.calls[0], { id: "actor-id", module: "sales", action: "sale_add" });
  assert.equal(harness.calls.some((call) => call.name), false);
});

test("authorized payment is recorded through the server RPC with validated fields", async () => {
  const harness = actionHarness(true);
  const result = await harness.exports.recordSalePayment(form(" t-00000001 ", " OR-0000001 ", "2026-12-10", "1250.50"));

  assert.deepEqual({ ...result }, { status: "success" });
  const rpc = harness.calls.find((call) => call.name);
  assert.equal(rpc.name, "record_sale_payment");
  assert.deepEqual({ ...rpc.args }, {
    p_actor_id: "actor-id",
    p_trans_no: "T-00000001",
    p_or_no: "OR-0000001",
    p_pay_date: "2026-12-10",
    p_amount: 1250.5,
  });
  assert.deepEqual(harness.calls.slice(-3), [
    { revalidate: "/sales/T-00000001/payments" },
    { revalidate: "/sales/T-00000001" },
    { revalidate: "/sales" },
  ]);
});

test("duplicate receipt and invalid payment RPC responses are surfaced as errors", async () => {
  const harness = actionHarness(true, {
    rpcError: { code: "23505", message: "This official receipt number already exists." },
  });
  const result = await harness.exports.recordSalePayment(form());
  assert.equal(result.status, "error");
  assert.match(result.message, /already been used/);
  assert.equal(harness.calls.some((call) => call.revalidate), false);
});
