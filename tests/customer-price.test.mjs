import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { formatAuditStamp, loadStampActorNames } from "../lib/audit/stamps.ts";

function form(productCode, effectiveDate, unitPrice) {
  const data = new FormData();
  data.set("productCode", productCode);
  data.set("effectiveDate", effectiveDate);
  data.set("unitPrice", unitPrice);
  return data;
}

function loadPriceForm() {
  const source = fs.readFileSync(new URL("../lib/customers/price-form.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const exports = {};
  vm.runInNewContext(js, { exports });
  return exports;
}

function loadCustomerList() {
  const source = fs.readFileSync(new URL("../lib/customers/list.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (name === "./baseline.js") return { BASELINE_CUSTOMER_IDS: [] };
      if (name === "../audit/stamps.ts") return { formatAuditStamp, loadStampActorNames };
      throw new Error(`Unexpected dependency: ${name}`);
    },
  });
  return exports;
}

function loadAction(allowed) {
  const calls = [];
  const priceForm = loadPriceForm();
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
    "@/lib/customers/price-form": priceForm,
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
  return {
    addCustomerProductPrice: exports.addCustomerProductPrice,
    editCustomerProductPrice: exports.editCustomerProductPrice,
    deleteCustomerProductPrice: exports.deleteCustomerProductPrice,
    calls,
  };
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

test("Customer Edit Price is refused server-side without CUSTOMER_PRICE_EDIT", async () => {
  const { editCustomerProductPrice, calls } = loadAction(false);
  const result = await editCustomerProductPrice("C-001", "P-001", "2026-11-28", form("P-001", "2026-11-29", "125.50"));

  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.deepEqual(calls[0], { userId: "actor-id", moduleKey: "customers", action: "price_edit" });
  assert.equal(calls.some((call) => call.name), false);
});

test("authorized Customer Edit Price sends the original key, validated values, and actor to the RPC", async () => {
  const { editCustomerProductPrice, calls } = loadAction(true);
  const result = await editCustomerProductPrice("C-001", "P-001", "2026-11-28", form("p-001", "2026-11-29", "125.50"));
  const rpc = calls.find((call) => call.name);

  assert.equal(result.status, "success");
  assert.equal(rpc.name, "edit_customer_product_price");
  assert.equal(rpc.args.p_actor_id, "actor-id");
  assert.equal(rpc.args.p_cust_no, "C-001");
  assert.equal(rpc.args.p_prod_code, "P-001");
  assert.equal(rpc.args.p_original_eff_date, "2026-11-28");
  assert.equal(rpc.args.p_eff_date, "2026-11-29");
  assert.equal(rpc.args.p_unit_price, 125.5);
  assert.deepEqual(calls.at(-1), { revalidate: "/customers" });
});

test("Customer Edit Price rejects zero prices before reaching the RPC", async () => {
  for (const price of ["0", "0.00"]) {
    const { editCustomerProductPrice, calls } = loadAction(true);
    const result = await editCustomerProductPrice(
      "C-001",
      "P-001",
      "2026-11-28",
      form("P-001", "2026-11-29", price),
    );

    assert.equal(result.status, "error");
    assert.match(result.message, /greater than 0/i);
    assert.equal(calls.some((call) => call.name), false);
  }
});

test("Customer Edit Price rejects a changed Product and invalid original date before RPC", async () => {
  for (const [productCode, originalDate] of [
    ["P-002", "2026-11-28"],
    ["P-001", "2026-02-30"],
  ]) {
    const { editCustomerProductPrice, calls } = loadAction(true);
    const result = await editCustomerProductPrice("C-001", "P-001", originalDate, form(productCode, "2026-11-29", "10"));
    assert.equal(result.status, "error");
    assert.equal(calls.some((call) => call.name), false);
  }
});

test("Customer Delete Price is refused server-side without CUSTOMER_PRICE_DELETE", async () => {
  const { deleteCustomerProductPrice, calls } = loadAction(false);
  const result = await deleteCustomerProductPrice("C-001", "P-001", "2026-11-29");

  assert.equal(result.status, "error");
  assert.match(result.message, /permission/);
  assert.deepEqual(calls[0], { userId: "actor-id", moduleKey: "customers", action: "price_delete" });
  assert.equal(calls.some((call) => call.name), false);
});

test("authorized Customer Delete Price sends the validated pair and actor to the RPC", async () => {
  const { deleteCustomerProductPrice, calls } = loadAction(true);
  const result = await deleteCustomerProductPrice("C-001", "p-001", "2026-11-29");
  const rpc = calls.find((call) => call.name);

  assert.equal(result.status, "success");
  assert.equal(rpc.name, "delete_customer_product_price");
  assert.equal(rpc.args.p_actor_id, "actor-id");
  assert.equal(rpc.args.p_cust_no, "C-001");
  assert.equal(rpc.args.p_prod_code, "P-001");
  assert.equal(rpc.args.p_eff_date, "2026-11-29");
  assert.deepEqual(calls.at(-1), { revalidate: "/customers" });
});

test("Customer Delete Price rejects malformed customer, product, or effective date before RPC", async () => {
  for (const [customerNumber, productCode, effectiveDate] of [
    ["", "P-001", "2026-11-29"],
    ["C-001", "invalid", "2026-11-29"],
    ["C-001", "P-001", "2026-02-30"],
  ]) {
    const { deleteCustomerProductPrice, calls } = loadAction(true);
    const result = await deleteCustomerProductPrice(customerNumber, productCode, effectiveDate);
    assert.equal(result.status, "error");
    assert.equal(calls.some((call) => call.name), false);
  }
});

test("Customer current prices use the latest active effective date not in the future", () => {
  const { getCurrentCustomerProductPrices } = loadCustomerList();
  const prices = getCurrentCustomerProductPrices([
    { cust_no: "C-001", prod_code: "P-001", eff_date: "2026-01-01", unit_price: "10.00", status: "Active" },
    { cust_no: "C-001", prod_code: "P-001", eff_date: "2026-11-01", unit_price: "15.00", status: "Active" },
    { cust_no: "C-001", prod_code: "P-001", eff_date: "2026-11-15", unit_price: "0.00", status: "Active" },
    { cust_no: "C-001", prod_code: "P-001", eff_date: "2026-12-01", unit_price: "20.00", status: "Active" },
    { cust_no: "C-001", prod_code: "P-002", eff_date: "2026-10-01", unit_price: "25.00", status: "Inactive" },
    { cust_no: "C-002", prod_code: "P-001", eff_date: "2026-11-01", unit_price: "30.00", status: "Active" },
  ], ["C-001"], "2026-11-30");

  assert.deepEqual(
    JSON.parse(JSON.stringify([...prices])),
    [["C-001", [{ prod_code: "P-001", effectiveDate: "2026-11-01", unitPrice: 15 }]]],
  );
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

test("Customer Add and Edit Price forms set one cent as their minimum", () => {
  for (const path of [
    "../components/CustomerProductPriceForm.tsx",
    "../components/CustomerProductPriceEditForm.tsx",
  ]) {
    const source = fs.readFileSync(new URL(path, import.meta.url), "utf8");
    assert.match(source, /min="0\.01"/);
  }
});

test("customer price actions map to their separate exact rights", () => {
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
    exports.canAccessModule({
      role: "user",
      rightCodes: ["CUSTOMER_PRICE_ADD"],
      moduleCodes: ["CUSTOMER"],
    }, "customers", "price_add"),
    true,
  );
  assert.equal(
    exports.canAccessModule({
      role: "user",
      rightCodes: ["CUSTOMER_ADD"],
      moduleCodes: ["CUSTOMER"],
    }, "customers", "price_add"),
    false,
  );
  assert.equal(
    exports.canAccessModule({
      role: "user",
      rightCodes: ["CUSTOMER_PRICE_EDIT"],
      moduleCodes: ["CUSTOMER"],
    }, "customers", "price_delete"),
    false,
  );
  assert.equal(
    exports.canAccessModule({
      role: "user",
      rightCodes: ["CUSTOMER_PRICE_DELETE"],
      moduleCodes: ["CUSTOMER"],
    }, "customers", "price_delete"),
    true,
  );
});
