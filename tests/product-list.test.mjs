import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import {
  formatProductCode,
  formatProductPrice,
  getCurrentProductPrices,
  getProductPriceHistory,
  getProductPricesByStatus,
  loadProducts,
  productListOptions,
} from "../lib/products/list.ts";

test("current price uses the latest active effective date without future or deleted rows", () => {
  const prices = getCurrentProductPrices(
    [
      { prod_code: "P-001", eff_date: "2026-01-01", unit_price: 10 },
      { prod_code: "P-001", eff_date: "2026-03-01", unit_price: 15 },
      { prod_code: "P-001", eff_date: "2026-04-01", unit_price: 0 },
      { prod_code: "P-001", eff_date: "2027-01-01", unit_price: 99 },
      { prod_code: "P-001", eff_date: "2026-02-01", unit_price: 12, status: "Inactive" },
      { prod_code: "P-002", eff_date: "2026-05-01", unit_price: 20 },
      { prod_code: "P-003", eff_date: "2026-06-01", unit_price: 0 },
    ],
    ["P-001", "P-002", "P-003"],
    "2026-11-29",
  );

  assert.deepEqual(prices, {
    "P-001": { effectiveDate: "2026-03-01", unitPrice: 15 },
    "P-002": { effectiveDate: "2026-05-01", unitPrice: 20 },
  });
});

test("zero and deleted prices are not considered current", () => {
  const prices = getCurrentProductPrices(
    [
      { prod_code: "P-001", eff_date: "2026-03-01", unit_price: 15 },
      { prod_code: "P-001", eff_date: "2026-04-01", unit_price: 0 },
      { prod_code: "P-002", eff_date: "2026-05-01", unit_price: 20, is_deleted: true },
    ],
    ["P-001", "P-002"],
    "2026-11-29",
  );

  assert.deepEqual(prices, {
    "P-001": { effectiveDate: "2026-03-01", unitPrice: 15 },
  });
});

test("the October 10 price is current on October 11, while October 30 stays scheduled", () => {
  const rows = [
    { prod_code: "P-001", eff_date: "2026-10-05", unit_price: 3 },
    { prod_code: "P-001", eff_date: "2026-10-08", unit_price: 5 },
    { prod_code: "P-001", eff_date: "2026-10-10", unit_price: 9 },
    { prod_code: "P-001", eff_date: "2026-10-30", unit_price: 50 },
  ];

  assert.deepEqual(
    getCurrentProductPrices(rows, ["P-001"], "2026-10-11"),
    { "P-001": { effectiveDate: "2026-10-10", unitPrice: 9 } },
  );
  assert.deepEqual(
    getProductPriceHistory(rows, ["P-001"])["P-001"].map((price) => price.effectiveDate),
    ["2026-10-30", "2026-10-10", "2026-10-08", "2026-10-05"],
  );
});

test("price history retains status and resolves stamp actors for filters", () => {
  const prices = getProductPriceHistory(
    [
      {
        prod_code: "P-001",
        eff_date: "2026-10-10",
        unit_price: 9,
        status: "Active",
        stamp: "EDITED editor@example.com 2026-10-10 9:00 AM",
      },
      {
        prod_code: "P-001",
        eff_date: "2026-10-05",
        unit_price: 3,
        status: "Inactive",
        is_deleted: true,
        stamp: "DELETED editor@example.com 2026-10-10 9:01 AM",
      },
    ],
    ["P-001"],
    new Map([["editor@example.com", "Sarah"]]),
  )["P-001"];

  assert.equal(prices[0].stamp, "EDITED Sarah 2026-10-10 9:00 AM");
  assert.equal(prices[1].status, "Inactive");
  assert.deepEqual(getProductPricesByStatus(prices, "Active"), [prices[0]]);
  assert.deepEqual(getProductPricesByStatus(prices, "Inactive"), [prices[1]]);
  assert.deepEqual(getProductPricesByStatus(prices, "All"), prices);
});

test("product codes are formatted for display without changing legacy codes", () => {
  assert.equal(formatProductCode("P001"), "P-001");
  assert.equal(formatProductCode("P-001"), "P-001");
  assert.equal(formatProductCode(" P-0001 "), "P-001");
  assert.equal(formatProductCode("P-1"), "P-001");
  assert.equal(formatProductCode("P-1200"), "P-1200");
  assert.equal(formatProductCode("AD0001"), "AD0001");
  assert.equal(formatProductPrice(6), "$6.00");
  assert.equal(formatProductPrice(1234.5), "$1,234.50");
});

function mockClient(requests) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        if (request.pathname.endsWith("/pricehist")) {
          return new Response(JSON.stringify([
            { prodcode: "P-001", effdate: "2026-11-20", unitprice: 48.5 },
            { prodcode: "P-001", effdate: "2026-11-10", unitprice: 45 },
          ]), { status: 200, headers: { "content-type": "application/json" } });
        }
        const status = request.searchParams.get("status");
        const count = status === "eq.Inactive" ? 1 : status === "eq.Active" ? 4 : 5;
        const headers = { "content-range": `0-${count - 1}/${count}`, "content-type": "application/json" };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response(JSON.stringify([]), { status: 200, headers });
      },
    },
  });
}

test("regular users only query active products and never select status or stamp", async () => {
  const requests = [];
  const options = productListOptions(false, { status: "All" });
  const result = await loadProducts(mockClient(requests), false, { ...options, status: "All" });

  const productRequests = requests.filter(({ request }) => request.pathname.endsWith("/product"));
  assert.equal(productRequests.length, 1);
  const productRequest = productRequests[0];
  assert.equal(productRequest.request.searchParams.get("status"), "eq.Active");
  assert.equal(productRequest.request.searchParams.get("select"), "prod_code,description,unit");
  assert.equal(requests.some(({ request }) => request.pathname.endsWith("/pricehist")), false);
  assert.equal(result.counts, null);
});

test("managers get status tabs with counts, metadata, and the Inactive filter", async () => {
  const requests = [];
  const options = productListOptions(true, { status: "Inactive", q: "glove", page: "2" });
  const result = await loadProducts(mockClient(requests), true, options);

  assert.deepEqual(result.counts, { Active: 4, Inactive: 1, All: 5 });
  const productRequests = requests.filter(({ request }) => request.pathname.endsWith("/product"));
  const rows = productRequests.find(({ method }) => method === "GET").request;
  assert.equal(rows.searchParams.get("status"), "eq.Inactive");
  assert.match(rows.searchParams.get("select"), /status,stamp/);
  assert.equal(rows.searchParams.get("offset"), "50");
  assert.equal(rows.searchParams.get("or"), '(prod_code.ilike."%glove%",description.ilike."%glove%",unit.ilike."%glove%")');
  for (const { request } of productRequests) {
    assert.equal(request.searchParams.get("or"), '(prod_code.ilike."%glove%",description.ilike."%glove%",unit.ilike."%glove%")');
  }
  assert.equal(requests.some(({ request }) => request.pathname.endsWith("/pricehist")), false);
});

test("non-managers cannot choose a status and search syntax is escaped", async () => {
  assert.equal(productListOptions(false, { status: "Inactive" }).status, "Active");
  const requests = [];
  await loadProducts(mockClient(requests), true, productListOptions(true, { q: 'a",status.eq.Inactive%_\\' }));
  const productRequest = requests.find(({ request }) => request.pathname.endsWith("/product"));
  const filter = productRequest.request.searchParams.get("or");
  assert.ok(filter.includes('a\\",status.eq.Inactive\\%\\_\\\\'));
  assert.equal(productRequest.request.searchParams.get("status"), "eq.Active");
});
test("the latest effective active price is attached to each product", async () => {
  const requests = [];
  const futureDate = new Date(Date.now() + 86400000).toISOString().slice(0, 10);
  const client = createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        if (request.pathname.endsWith("/profiles")) {
          return new Response(JSON.stringify([
            { id: "actor-id", first_name: "Yawa", email: "profile@example.com" },
          ]), { status: 200, headers: { "content-type": "application/json" } });
        }
        if (request.pathname.endsWith("/product")) {
          return new Response(JSON.stringify([
            { prod_code: "P-001", description: "Gloves", unit: "pair", status: "Active", stamp: "CREATED profile@example.com 2026-11-20 1:00 PM" },
          ]), { status: 200, headers: { "content-range": "0-0/1", "content-type": "application/json" } });
        }
        if (request.pathname.endsWith("/pricehist")) {
          return new Response(JSON.stringify([
            { prodcode: "P-001", effdate: "2026-11-20", unitprice: 48.5, status: "Active", is_deleted: false, stamp: "EDITED profile@example.com 2026-11-20 1:00 PM" },
            { prodcode: "P-001", effdate: "2026-11-10", unitprice: 45, status: "Inactive", is_deleted: true, stamp: "DELETED profile@example.com 2026-11-21 1:00 PM" },
            { prodcode: "P-001", effdate: futureDate, unitprice: 99, status: "Active", is_deleted: false, stamp: "CREATED profile@example.com 2026-11-22 1:00 PM" },
          ]), { status: 200, headers: { "content-type": "application/json" } });
        }
        return new Response(null, { status: 200, headers: { "content-range": "0-0/1" } });
      },
    },
  });

  const result = await loadProducts(client, true, productListOptions(true, {}));

  assert.equal(result.products[0].current_price, 48.5);
  assert.equal(result.products[0].stamp, "CREATED Yawa 2026-11-20 1:00 PM");
  assert.equal(result.priceHistory["P-001"].length, 3);
  assert.deepEqual(result.priceHistory["P-001"].map((price) => price.status), [
    "Active",
    "Active",
    "Inactive",
  ]);
  assert.equal(result.priceHistory["P-001"][0].stamp, "CREATED Yawa 2026-11-22 1:00 PM");
  const priceRequest = requests.find(({ request }) => request.pathname.endsWith("/pricehist")).request;
  assert.equal(priceRequest.searchParams.get("select"), "prodcode,effdate,unitprice,status,stamp,is_deleted");
  assert.equal(priceRequest.searchParams.get("is_deleted"), null);
  assert.equal(priceRequest.searchParams.get("effdate"), null);
});
