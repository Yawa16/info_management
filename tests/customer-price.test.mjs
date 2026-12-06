import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

function form(productCode, effectiveDate, unitPrice) {
  const data = new FormData();
  data.set("productCode", productCode);
  data.set("effectiveDate", effectiveDate);
  data.set("unitPrice", unitPrice);
  return data;
}

function loadAction(allowed) {
  const calls = [];
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": {
      hasRight: async (userId, moduleKey, action) => {
        calls.push({ userId, moduleKey, action });
        return allowed;
      },
    },
    "@/lib/auth/rights-check": { isManagerRole: () => false },
    "@/lib/customers/form": { validateCustomerForm: () => ({}) },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({
        rpc: async (name, args) => {
          calls.push({ name, args });
          return { error: null };
        },
      }),
    },
  };
  const source = fs.readFileSync(new URL("../lib/actions/customers.ts", import.meta.url), "utf8");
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
  return { addCustomerProductPrice: exports.addCustomerProductPrice, calls };
}

test("Customer Add Price is refused server-side without CUSTOMER_PRICE_ADD", async () => {
  const { addCustomerProductPrice, calls } = loadAction(false);
  const result = await addCustomerProductPrice("C-001", form("P-001", "2026-11-29", "125.50"));

  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.deepEqual(calls[0], { userId: "actor-id", moduleKey: "customers", action: "price_add" });
  assert.equal(calls.some((call) => call.name), false);
});

test("authorized Customer Add Price sends the validated pair and actor to the RPC", async () => {
  const { addCustomerProductPrice, calls } = loadAction(true);
  const result = await addCustomerProductPrice("C-001", form("ad0001", "2026-11-29", "125.50"));
  const rpc = calls.find((call) => call.name);

  assert.equal(result.status, "success");
  assert.equal(rpc.name, "add_customer_product_price");
  assert.equal(rpc.args.p_actor_id, "actor-id");
  assert.equal(rpc.args.p_cust_no, "C-001");
  assert.equal(rpc.args.p_prod_code, "AD0001");
  assert.equal(rpc.args.p_eff_date, "2026-11-29");
  assert.equal(rpc.args.p_unit_price, 125.5);
  assert.deepEqual(calls.at(-1), { revalidate: "/customers" });
});

test("invalid Customer, Product, date, and price values never reach the RPC", async () => {
  for (const [customerNumber, values] of [
    ["", form("P-001", "2026-11-29", "10")],
    ["C-001", form("INVALID", "2026-11-29", "10")],
    ["C-001", form("P-001", "2026-02-30", "10")],
    ["C-001", form("P-001", "2026-11-29", "10.123")],
  ]) {
    const { addCustomerProductPrice, calls } = loadAction(true);
    assert.equal((await addCustomerProductPrice(customerNumber, values)).status, "error");
    assert.equal(calls.some((call) => call.name), false);
  }
});

test("zero Customer prices are rejected before reaching the RPC", async () => {
  for (const price of ["0", "0.00"]) {
    const { addCustomerProductPrice, calls } = loadAction(true);
    const result = await addCustomerProductPrice("C-001", form("P-001", "2026-11-29", price));

    assert.equal(result.status, "error");
    assert.match(result.message, /greater than 0/i);
    assert.equal(calls.some((call) => call.name), false);
  }
});

test("Customer Add Price form sets one cent as its minimum", () => {
  const source = fs.readFileSync(new URL("../components/CustomerProductPriceForm.tsx", import.meta.url), "utf8");
  assert.match(source, /min="0\.01"/);
});

test("customer price right is separate from Customer Add", () => {
  const source = fs.readFileSync(new URL("../lib/auth/rights-check.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (name === "./modules") {
        return {
          getModule: (key) => key === "customers"
            ? { key: "customers", rightPrefix: "CUSTOMER", rightsModule: "CUSTOMER" }
            : undefined,
        };
      }
      throw new Error(`Unexpected dependency: ${name}`);
    },
  });

  assert.equal(
    exports.canAccessModule({ role: "user", rightCodes: ["CUSTOMER_PRICE_ADD"], moduleCodes: ["CUSTOMER"] }, "customers", "price_add"),
    true,
  );
  assert.equal(
    exports.canAccessModule({ role: "user", rightCodes: ["CUSTOMER_ADD"], moduleCodes: ["CUSTOMER"] }, "customers", "price_add"),
    false,
  );
});
