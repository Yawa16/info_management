import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import { getCurrentProductPrices, loadProducts, productListOptions } from "../lib/products/list.ts";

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

function mockClient(requests) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        if (request.pathname.endsWith("/pricehist")) {
          return new Response(JSON.stringify([]), { status: 200, headers: { "content-type": "application/json" } });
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
  assert.equal(productRequests[0].request.searchParams.get("status"), "eq.Active");
  assert.equal(productRequests[0].request.searchParams.get("select"), "prod_code,description,unit");
  assert.ok(requests.some(({ request }) => request.pathname.endsWith("/pricehist")));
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
  assert.ok(requests.some(({ request }) => request.pathname.endsWith("/pricehist")));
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
