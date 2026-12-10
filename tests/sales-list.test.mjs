import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import { loadSales, salesListOptions } from "../lib/sales/list.ts";

function mockClient(requests) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        const status = request.searchParams.get("status");
        const count = status === "eq.Inactive" ? 1 : status === "eq.Active" ? 2 : 3;
        const headers = {
          "content-range": `0-${count - 1}/${count}`,
          "content-type": "application/json",
        };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response("[]", { status: 200, headers });
      },
    },
  });
}

test("regular users are always restricted to active sales without metadata", async () => {
  const requests = [];
  const options = salesListOptions(false, { status: "All" });
  const result = await loadSales(mockClient(requests), false, { ...options, status: "All" });

  assert.equal(requests.length, 1);
  assert.equal(requests[0].request.pathname, "/rest/v1/sales_management");
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
  assert.equal(
    requests[0].request.searchParams.get("select"),
    "trans_no,sales_date,cust_no,customer_name,emp_no,employee_name,sale_total",
  );
  assert.equal(result.counts, null);
});

test("managers can filter inactive and all sales and see status and stamp", async () => {
  const requests = [];
  const options = salesListOptions(true, { status: "Inactive", q: "T-001", page: "2" });
  const result = await loadSales(mockClient(requests), true, options);

  assert.deepEqual(result.counts, { Active: 2, Inactive: 1, All: 3 });
  const rows = requests.find(({ method }) => method === "GET").request;
  assert.equal(rows.searchParams.get("status"), "eq.Inactive");
  assert.match(rows.searchParams.get("select"), /status,stamp/);
  assert.equal(rows.searchParams.get("offset"), "50");
  assert.equal(rows.searchParams.get("order"), "sales_date.desc,trans_no.desc");
  for (const { request } of requests) {
    assert.equal(
      request.searchParams.get("or"),
      '(trans_no.ilike."%T-001%",sales_date.ilike."%T-001%",customer_name.ilike."%T-001%",employee_name.ilike."%T-001%")',
    );
  }
});

test("status, page, and user search filters are constrained", async () => {
  assert.equal(salesListOptions(false, { status: "Inactive" }).status, "Active");
  const requests = [];
  await loadSales(
    mockClient(requests),
    false,
    salesListOptions(false, { q: 'a",status.eq.Inactive%_\\' }),
  );
  const filter = requests[0].request.searchParams.get("or");
  assert.ok(filter.includes('a\\",status.eq.Inactive\\%\\_\\\\'));
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
  assert.equal(salesListOptions(true, { page: "0" }).page, 1);
  assert.equal(salesListOptions(true, { page: "100001" }).page, 1);
});
