import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { getCurrentProductPrices } from "../lib/products/list.ts";

const source = fs.readFileSync(new URL("../lib/reports/master.ts", import.meta.url), "utf8");
const compiled = ts.transpileModule(source, {
  compilerOptions: { module: ts.ModuleKind.CommonJS },
}).outputText;
const exports = {};
vm.runInNewContext(compiled, {
  exports,
  require: (name) => {
    if (name === "../products/list") return { getCurrentProductPrices };
    throw new Error(`Unexpected dependency: ${name}`);
  },
  console,
});
const { loadEmployeeReport, loadProductMasterList, reportStatusOptions } = exports;

class Query {
  constructor(table, calls, responses) {
    this.table = table;
    this.calls = calls;
    this.responses = responses;
  }

  select(...args) { this.calls.push({ table: this.table, method: "select", args }); return this; }
  eq(...args) { this.calls.push({ table: this.table, method: "eq", args }); return this; }
  is(...args) { this.calls.push({ table: this.table, method: "is", args }); return this; }
  or(...args) { this.calls.push({ table: this.table, method: "or", args }); return this; }
  in(...args) { this.calls.push({ table: this.table, method: "in", args }); return this; }
  lte(...args) { this.calls.push({ table: this.table, method: "lte", args }); return this; }
  order(...args) { this.calls.push({ table: this.table, method: "order", args }); return this; }
  range(...args) { this.calls.push({ table: this.table, method: "range", args }); return this; }
  overrideTypes() {
    const data = this.responses[this.table]?.shift() ?? [];
    return Promise.resolve({ data, error: null });
  }
}

function clientWith(responses) {
  const calls = [];
  return {
    calls,
    client: { from: (table) => new Query(table, calls, responses) },
  };
}

test("report status filters keep ordinary users on active records", () => {
  assert.equal(reportStatusOptions(false, { status: "All" }).status, "Active");
  assert.equal(reportStatusOptions(true, { status: "Inactive" }).status, "Inactive");
  assert.equal(reportStatusOptions(true, { status: "All" }).status, "All");
});

test("Product Master List queries active-only prices effective by the report date", async () => {
  const { client, calls } = clientWith({
    product: [[{ prod_code: "P-001", description: "Widget", unit: "EA" }]],
    pricehist: [[]],
  });
  await loadProductMasterList(client, false, "All", "2026-12-10");

  const productSelect = calls.find((call) => call.table === "product" && call.method === "select");
  assert.equal(productSelect.args[0].includes("status"), false);
  assert.equal(productSelect.args[0].includes("stamp"), false);
  assert.ok(calls.some((call) => call.table === "product" && call.method === "eq" && call.args[0] === "status" && call.args[1] === "Active"));
  assert.ok(calls.some((call) => call.table === "pricehist" && call.method === "eq" && call.args[0] === "status" && call.args[1] === "Active"));
  assert.ok(calls.some((call) => call.table === "pricehist" && call.method === "lte" && call.args[0] === "eff_date" && call.args[1] === "2026-12-10"));
});

test("latest applicable price ignores future and inactive history", () => {
  const prices = getCurrentProductPrices([
    { prod_code: "P-001", eff_date: "2026-01-01", unit_price: 10, status: "Active" },
    { prod_code: "P-001", eff_date: "2026-06-01", unit_price: 12, status: "Active" },
    { prod_code: "P-001", eff_date: "2026-12-11", unit_price: 99, status: "Active" },
    { prod_code: "P-001", eff_date: "2026-12-01", unit_price: 50, status: "Inactive" },
  ], ["P-001"], "2026-12-10");
  assert.deepEqual(prices["P-001"], { effectiveDate: "2026-06-01", unitPrice: 12 });
});

test("Active Employees separately filters separation date and record status", async () => {
  const { client, calls } = clientWith({ employee_management: [[]] });
  await loadEmployeeReport(client, false, "All", false, "2026-12-10");

  assert.ok(calls.some((call) => call.method === "eq" && call.args[0] === "status" && call.args[1] === "Active"));
  assert.ok(calls.some((call) => call.method === "or" && call.args[0] === "sep_date.is.null,sep_date.gte.2026-12-10"));
  const select = calls.find((call) => call.method === "select");
  assert.equal(select.args[0].includes("status"), false);
  assert.equal(select.args[0].includes("stamp"), false);
});

test("All Employees includes separated employees while manager metadata follows record-status filter", async () => {
  const { client, calls } = clientWith({ employee_management: [[]] });
  await loadEmployeeReport(client, true, "All", true);

  assert.ok(!calls.some((call) => call.method === "is" && call.args[0] === "sep_date"));
  assert.ok(!calls.some((call) => call.method === "eq" && call.args[0] === "status"));
  const select = calls.find((call) => call.method === "select");
  assert.ok(select.args[0].includes("status"));
  assert.ok(select.args[0].includes("stamp"));
});
