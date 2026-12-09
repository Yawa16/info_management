import assert from "node:assert/strict";
import test from "node:test";
import {
  loadSalesReportData,
  parseSalesReportFilters,
  rankTopCustomers,
  rankTopProducts,
  rankTopSales,
} from "../lib/reports/sales.ts";

class Query {
  constructor(table, calls, responses) {
    this.table = table;
    this.calls = calls;
    this.responses = responses;
  }

  select(...args) { this.calls.push({ table: this.table, method: "select", args }); return this; }
  eq(...args) { this.calls.push({ table: this.table, method: "eq", args }); return this; }
  gte(...args) { this.calls.push({ table: this.table, method: "gte", args }); return this; }
  lte(...args) { this.calls.push({ table: this.table, method: "lte", args }); return this; }
  in(...args) { this.calls.push({ table: this.table, method: "in", args }); return this; }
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

const params = { startDate: "2026-01-01", endDate: "2026-12-10", topN: "10" };

test("date range and Top N inputs are validated on the server", () => {
  assert.equal(parseSalesReportFilters(false, params, "2026-12-10").filters.topN, 10);
  assert.match(parseSalesReportFilters(false, { ...params, startDate: "2026-02-30" }, "2026-12-10").error, /start date/);
  assert.match(parseSalesReportFilters(false, { ...params, startDate: "2026-12-10", endDate: "2026-01-01" }, "2026-12-10").error, /on or before/);
  assert.match(parseSalesReportFilters(false, { ...params, topN: "0" }, "2026-12-10").error, /Top N/);
  assert.match(parseSalesReportFilters(false, { ...params, topN: "101" }, "2026-12-10").error, /Top N/);
});

test("report defaults are date-bounded and ordinary users cannot request inactive rows", () => {
  const parsed = parseSalesReportFilters(false, { status: "All" }, "2026-12-10");
  assert.equal(parsed.filters.startDate, "2026-01-01");
  assert.equal(parsed.filters.endDate, "2026-12-10");
  assert.equal(parsed.filters.status, "Active");
});

test("sales loader limits users to active sales and detail lines without metadata", async () => {
  const { client, calls } = clientWith({
    sales_management: [[{
      trans_no: "T-00000001",
      sales_date: "2026-06-01",
      cust_no: "C-001",
      customer_name: "Customer",
      emp_no: "E-001",
      employee_name: "Employee",
    }]],
    sales_detail_management: [[{
      trans_no: "T-00000001",
      prod_code: "P-001",
      product_description: "Product",
      quantity: 2,
      line_total: 25.5,
    }]],
  });
  const filters = parseSalesReportFilters(false, params, "2026-12-10").filters;
  const data = await loadSalesReportData(client, false, filters);

  const saleSelect = calls.find((call) => call.table === "sales_management" && call.method === "select");
  const lineSelect = calls.find((call) => call.table === "sales_detail_management" && call.method === "select");
  assert.equal(saleSelect.args[0].includes("status"), false);
  assert.equal(saleSelect.args[0].includes("stamp"), false);
  assert.equal(lineSelect.args[0].includes("status"), false);
  assert.ok(calls.some((call) => call.table === "sales_management" && call.method === "eq" && call.args[0] === "status" && call.args[1] === "Active"));
  assert.ok(calls.some((call) => call.table === "sales_management" && call.method === "gte" && call.args[0] === "sales_date" && call.args[1] === filters.startDate));
  assert.ok(calls.some((call) => call.table === "sales_management" && call.method === "lte" && call.args[0] === "sales_date" && call.args[1] === filters.endDate));
  assert.ok(calls.some((call) => call.table === "sales_detail_management" && call.method === "eq" && call.args[0] === "status" && call.args[1] === "Active"));
  assert.equal(data.lines.length, 1);
});

test("sales loader keeps manager status and stamp visibility with the selected sale status", async () => {
  const { client, calls } = clientWith({
    sales_management: [[]],
  });
  const filters = {
    startDate: "2026-01-01",
    endDate: "2026-12-10",
    topN: 5,
    status: "Inactive",
  };
  await loadSalesReportData(client, true, filters);
  const select = calls.find((call) => call.table === "sales_management" && call.method === "select");
  assert.ok(select.args[0].includes("status"));
  assert.ok(select.args[0].includes("stamp"));
  assert.ok(calls.some((call) => call.method === "eq" && call.args[0] === "status" && call.args[1] === "Inactive"));
});

test("top customer, product, and sale rankings use active line totals", () => {
  const data = {
    sales: [
      { trans_no: "T-00000001", sales_date: "2026-06-01", cust_no: "C-001", customer_name: "Alpha", emp_no: "E-001", employee_name: "A" },
      { trans_no: "T-00000002", sales_date: "2026-06-02", cust_no: "C-002", customer_name: "Beta", emp_no: "E-002", employee_name: "B" },
    ],
    lines: [
      { trans_no: "T-00000001", prod_code: "P-001", product_description: "Pen", quantity: 2, line_total: 10.1 },
      { trans_no: "T-00000001", prod_code: "P-002", product_description: "Book", quantity: 1, line_total: 20.2 },
      { trans_no: "T-00000002", prod_code: "P-001", product_description: "Pen", quantity: 3, line_total: 30.4 },
      { trans_no: "T-00000002", prod_code: "P-003", product_description: "No price", quantity: 1, line_total: null },
    ],
  };

  assert.deepEqual(rankTopCustomers(data, 1), [{ cust_no: "C-002", customer_name: "Beta", sales_amount: 30.4 }]);
  assert.deepEqual(rankTopProducts(data, 1), [{
    prod_code: "P-001",
    product_description: "Pen",
    quantity_sold: 5,
    sales_amount: 40.5,
  }]);
  assert.equal(rankTopSales(data, 2)[0].trans_no, "T-00000002");
  assert.equal(rankTopSales(data, 2)[0].sales_amount, 30.4);
  assert.equal(rankTopSales(data, 2)[1].sales_amount, 30.3);
});
