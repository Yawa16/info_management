import assert from "node:assert/strict";
import test from "node:test";
import { balanceOptions, customerAggregateTotals } from "../lib/sales/balances.ts";

test("balance status filters expose inactive rows only to managers", () => {
  assert.equal(balanceOptions(false, { status: "All" }).status, "Active");
  assert.equal(balanceOptions(false, { status: "Inactive" }).status, "Active");
  assert.equal(balanceOptions(true, { status: "Inactive" }).status, "Inactive");
  assert.equal(balanceOptions(true, { status: "All" }).status, "All");
});

test("customer balances include inactive transaction aggregates only for managers", () => {
  const customer = {
    active_total: "150.00",
    active_paid_amount: "50.00",
    active_balance: "100.00",
    inactive_total: "30.00",
    inactive_paid_amount: "5.00",
    inactive_balance: "25.00",
  };
  assert.deepEqual(customerAggregateTotals(customer, false), {
    total: 150,
    paid: 50,
    balance: 100,
  });
  assert.deepEqual(customerAggregateTotals(customer, true), {
    total: 180,
    paid: 55,
    balance: 125,
  });
});

test("unknown transaction pricing remains unavailable in customer aggregates", () => {
  const customer = {
    active_total: null,
    active_paid_amount: "0",
    active_balance: null,
    inactive_total: "0",
    inactive_paid_amount: "0",
    inactive_balance: "0",
  };
  assert.deepEqual(customerAggregateTotals(customer, false), {
    total: null,
    paid: 0,
    balance: null,
  });
});
